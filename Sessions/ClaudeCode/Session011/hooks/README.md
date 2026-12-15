# Hooks: how my tool calls get checked

These are the hooks I talked through in Part 11. They're cleaned copies of the files I actually run: personal paths, names and org details are taken out, and the logic is unchanged.

```
hooks/
  global/          runs in every session (~/.claude/settings.json)
    block-secrets.py      PreToolUse, every tool: keeps secrets out of Claude's context
    policy-guard.py       PreToolUse, Bash + connectors: runs my hookify rules in every session
    sf-org-gate.py        PreToolUse, Bash: Salesforce writes run freely on scratch orgs and ask everywhere else
    log-skill-usage.py    PostToolUse (Skill) + UserPromptSubmit: logs every skill run to SQLite
    settings-hooks.json   the "hooks" block that wires these four up
  hookify-rules/   my 22 hookify rules and how they're made global (see its README)
  project-dev/     an example Salesforce DX project's .claude/ folder
    .claude/settings.json              wires the two project hooks
    .claude/hooks/post-edit-check.sh   PostToolUse: Prettier + ESLint on the file just edited
    .claude/hooks/stop-check.sh        Stop: Code Analyzer on changed Apex, Jest on changed LWCs
    .claude/hooks/apex-security-baseline.json   the accepted findings the Stop hook compares against
```

## The layers

When Claude wants to run a tool, it goes through these checks in order:

1. **Global PreToolUse hooks.** All three run on every matching call, and any one of them can ask or block on its own:
   - `block-secrets` blocks reading `.env`-style files, dumping the whole environment (`env`, `printenv`, `set`) and printing variables named like a credential. Using a secret (`curl -H "Authorization: $TOKEN"`) is still allowed. Printing one isn't.
   - `policy-guard` runs my 21 switched-on hookify rules (no sending email, no posting to Slack or Teams, no rewriting git history, and so on) from `~/.claude/policy`, in every session.
   - `sf-org-gate` lets Salesforce write commands (`sf project deploy`, `sf data ...`, `sf apex run`, package installs) through when the target is a scratch org. For a sandbox, production or an org it can't identify, it returns **ask**. My allow list pre-approves `sf project:*`, and this hook narrows that.
2. **Permission rules** in `settings.json` (`allow` / `ask` / `deny`). A deny rule beats an allow rule.
3. **Auto mode's classifier** reviews whatever is still undecided.

Then, inside a Salesforce project:

4. **After every edit** (`post-edit-check.sh`): Prettier on `.cls`, `.trigger`, `.js` and `.html` files under `force-app`, and `eslint --quiet` on LWC JavaScript. It stays silent when the file passes. If it fails, it exits 2 and Claude fixes the file right away.
5. **When Claude tries to finish its turn** (`stop-check.sh`): `sf code-analyzer` (PMD rules in the Security category, plus severity 1–2) on the Apex files this session changed, and `jest --findRelatedTests` on the LWC bundles it changed. Code Analyzer works as a ratchet. It blocks only when a file has *more* findings of a rule than `apex-security-baseline.json` records, so old findings don't block new work. If something fails, Claude has to fix it before it can stop. Refresh the baseline with `.claude/hooks/stop-check.sh --update-baseline`.

The baseline file here is a placeholder with made-up class names. Generate your own with `--update-baseline`.

## The hook contract

A hook is a command that gets a JSON description of the event on stdin.

- **PreToolUse:** stdin has `tool_name`, `tool_input` and `cwd`. To decide, print JSON on stdout and exit 0:
  ```json
  {"hookSpecificOutput": {"hookEventName": "PreToolUse",
                          "permissionDecision": "deny",
                          "permissionDecisionReason": "why, in words Claude can act on"}}
  ```
  `permissionDecision` is `allow`, `ask` or `deny`. Print nothing to let the normal checks decide. Always give a reason: Claude reads it, and a good one tells Claude what to do instead.
- **PostToolUse / Stop:** exit 0 to stay quiet. Exit 2 with a message on stderr to send that message back to Claude as something to fix. `stop-check.sh` reads `stop_hook_active` so it doesn't block a second time in a row.
- **Fail open on your own bugs.** Every script here catches its own errors and exits 0, so a parsing problem never breaks every tool call.

`block-secrets.py --test` runs its own regression cases.

## Install

Global hooks:

```bash
mkdir -p ~/.claude/hooks
cp global/*.py ~/.claude/hooks/ && chmod +x ~/.claude/hooks/*.py
# merge global/settings-hooks.json into the "hooks" key of ~/.claude/settings.json
```

For the hookify rules, install the hookify plugin, then follow [hookify-rules/README.md](hookify-rules/README.md) (in short: copy the rule files into `~/.claude/policy/.claude/`).

Project hooks: copy `project-dev/.claude/` into your Salesforce DX project root. They need `jq`, the project's npm dev dependencies (`prettier`, `prettier-plugin-apex`, `eslint`, `@salesforce/sfdx-lwc-jest`) and the `sf code-analyzer` plugin. Then run `stop-check.sh --update-baseline` once.

Skill usage: the logger writes to `~/.claude/skill-usage.db` (set `SKILL_USAGE_DB` to put it somewhere else). The skill chart in the deck came from a query like this:

```bash
sqlite3 ~/.claude/skill-usage.db \
  "select skill, count(*) runs from skill_usage group by skill order by runs desc limit 10"
```

## Adapt before you use

- `sf-org-gate.py` reads `~/.sfdx/alias.json` and each org's auth file, but uses only its `isScratch` field. It never prints or passes on credentials.
- The hookify rules name the claude.ai connectors (Gmail, Microsoft 365, Slack, Buffer). Keep the ones that match tools you use.
- `post-edit-check.sh` and `stop-check.sh` keep the session's edit list in `$XDG_RUNTIME_DIR/claude-dev-hooks/` (or `/tmp` if that isn't set).
