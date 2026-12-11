#!/usr/bin/env python3
"""PreToolUse hook (all tools): keep secrets out of the agent's context.

Blocks, with a reason the agent can see (permissionDecisionReason):
  Read  of a secret file: .env / .env.<x> (not .example/.sample/.template/.dist), secrets.fish,
        *.secrets, .netrc, or a path ending in /env
  Bash  that names an existing secret file (or a glob matching one) as an argument
        a dump of the whole environment: bare env / printenv / set / export -p / declare -p|-x,
        or /proc/*/environ
        printenv of, or echo/printf of $VAR where VAR looks like a credential (KEY, SECRET, TOKEN,
        PASSWORD, PASSWD, CREDENTIAL)
Using a secret (curl -H "Authorization: $TOKEN") is allowed; printing it is not.

Earlier version (block-secrets-read.sh) matched the whole command line, so `grep ... jq '.env.X'`
or `#!/usr/bin/env` were blocked with no reason given. Regression cases: `block-secrets.py --test`.
"""

import glob
import json
import os
import re
import shlex
import sys

SECRET_NAME = re.compile(
    r"^(\.env(\.(?!(example|sample|template|dist)$)[\w.-]+)?|secrets\.fish|.*\.secrets|\.netrc)$")
CRED_VAR = re.compile(r"\$\{?([A-Za-z0-9_]*(KEY|SECRET|TOKEN|PASSWORD|PASSWD|CREDENTIAL)S?)\b\}?", re.I)
SPLIT_PIECES = re.compile(r"[=:,;|&<>()'\"`]")
SEGMENTS = re.compile(r"\|\||&&|[;|&\n]")
HELP = ("Ask the user for env var names if needed. If this looks like a false positive, tell the user "
        "which rule fired (~/.claude/hooks/block-secrets.py) instead of rewording the command "
        "to get around it.")


HEREDOC = re.compile(r"<<-?\s*(['\"]?)(\w+)\1[^\n]*\n(.*?)(\n\s*\2\s*(\n|$)|\Z)", re.S)


def is_secret_path(path: str) -> bool:
    base = os.path.basename(path.rstrip("/"))
    return bool(SECRET_NAME.match(base)) or path.endswith("/env")


def strip_heredocs(cmd: str) -> str:
    # Text fed to a command on stdin is content, not a file argument.
    return HEREDOC.sub(lambda m: m.group(0).split("\n", 1)[0] + "\n", cmd)


def expand(tok: str, cwd: str) -> str:
    tok = os.path.expanduser(tok.replace("$HOME", os.path.expanduser("~")).replace("${HOME}", os.path.expanduser("~")))
    return tok if os.path.isabs(tok) else os.path.join(cwd, tok)


def words(cmd: str) -> list[str]:
    try:
        return shlex.split(cmd, comments=True)
    except ValueError:
        return cmd.split()


def check_bash(cmd: str, cwd: str) -> str | None:
    cmd = strip_heredocs(cmd)
    # 1. secret files named as arguments (must exist, or be a glob that matches one;
    #    executables such as /usr/bin/env are programs, not secret files)
    for w in words(cmd):
        for piece in [w, *SPLIT_PIECES.split(w)]:
            if not piece or not is_secret_path(piece):
                continue
            full = expand(piece, cwd)
            hits = glob.glob(full) if any(c in piece for c in "*?[") else ([full] if os.path.isfile(full) else [])
            hits = [h for h in hits if not os.access(h, os.X_OK)]
            if hits:
                return f"command names a secret file ({piece})"
    # 2. environment dumps and printing credential variables, per command segment
    for seg in SEGMENTS.split(cmd):
        ws = words(seg)
        while ws and (ws[0] in ("sudo", "command", "exec") or re.match(r"^\w+=", ws[0])):
            ws = ws[1:]
        if not ws:
            continue
        prog, args = os.path.basename(ws[0]), ws[1:]
        if prog in ("env", "printenv") and not args:
            return f"bare `{prog}` dumps the whole environment"
        if prog == "set" and not args:
            return "bare `set` dumps the whole environment"
        if prog in ("export", "declare", "typeset") and args and all(a in ("-p", "-x", "-px", "-xp") for a in args):
            return f"`{' '.join(ws)}` dumps the whole environment"
        if prog == "printenv" and any(CRED_VAR.search("$" + a) for a in args):
            return "printenv of a credential-like variable"
        if prog in ("echo", "printf") and CRED_VAR.search(seg):
            return f"prints a credential-like variable (${CRED_VAR.search(seg).group(1)})"
    if re.search(r"/proc/[^\s/]+/environ", cmd):
        return "reads a process environment (/proc/*/environ)"
    return None


def decide(data: dict) -> str | None:
    tool, ti = data.get("tool_name", ""), data.get("tool_input") or {}
    if tool == "Read" and ti.get("file_path") and is_secret_path(ti["file_path"]):
        return f"Read of a secret file ({ti['file_path']})"
    if tool == "Bash" and ti.get("command"):
        return check_bash(ti["command"], data.get("cwd") or os.getcwd())
    return None


def run_tests() -> int:
    import tempfile
    d = tempfile.mkdtemp()
    for f in (".env", ".env.local", ".env.example", "app.secrets"):
        open(os.path.join(d, f), "w").close()
    cases = [  # (tool, input, should_block)
        ("Bash", "cat .env", True),
        ("Bash", "grep KEY .env.local", True),
        ("Bash", "source ./.env && run", True),
        ("Bash", "python3 -c \"open('.env').read()\"", True),
        ("Bash", "cat *.secrets", True),
        ("Bash", "env", True),
        ("Bash", "printenv", True),
        ("Bash", "printenv GITHUB_TOKEN", True),
        ("Bash", "echo $GITHUB_TOKEN", True),
        ("Bash", "echo \"key=${OPENAI_API_KEY}\"", True),
        ("Bash", "set", True),
        ("Bash", "export -p", True),
        ("Bash", "cat /proc/self/environ", True),
        ("Read", "/home/me/.netrc", True),
        ("Read", "/srv/app/.env", True),
        ("Read", "/home/me/.config/thing/env", True),
        # false positives seen in real sessions
        ("Bash", "grep -rn X ~/.bashrc; jq -r '.env.CLAUDE_CODE_PLUGIN_DIRS // \"none\"' settings.json", False),
        ("Bash", "cat > spec.json <<'EOF'\n{\"lines\": [\"matches '.env' later in the text\"]}\nEOF", False),
        ("Bash", "head -1 script.py  # #!/usr/bin/env python3", False),
        ("Bash", "/usr/bin/env python3 tool.py", False),
        ("Bash", "env FOO=1 make test", False),
        ("Bash", "echo $HC_API_URL", False),
        ("Bash", "cat .env.example", False),
        ("Bash", "cat .env.missing-file", False),
        ("Bash", "curl -H \"Authorization: Bearer $GITHUB_TOKEN\" https://x", False),
        ("Read", "/srv/app/.env.example", False),
        ("Read", "/home/me/notes/environment.md", False),
    ]
    fails = 0
    for tool, val, want in cases:
        key = "command" if tool == "Bash" else "file_path"
        got = decide({"tool_name": tool, "tool_input": {key: val}, "cwd": d}) is not None
        if got != want:
            fails += 1
            print(f"FAIL {tool}: {val!r} -> {'blocked' if got else 'allowed'}, expected {'blocked' if want else 'allowed'}")
    print(f"{len(cases) - fails}/{len(cases)} cases pass")
    return 1 if fails else 0


def main() -> None:
    if sys.argv[1:] == ["--test"]:
        sys.exit(run_tests())
    try:
        reason = decide(json.load(sys.stdin))
    except Exception:
        sys.exit(0)  # never break tool calls on a parsing problem
    if reason:
        print(json.dumps({
            "hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny",
                                   "permissionDecisionReason": f"protect-secrets: {reason}. {HELP}"},
            "systemMessage": f"[protect-secrets] blocked: {reason}"}))
    sys.exit(0)


if __name__ == "__main__":
    main()
