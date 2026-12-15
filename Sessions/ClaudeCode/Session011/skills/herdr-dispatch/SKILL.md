---
name: herdr-dispatch
description: "Hand a request to a fresh Claude session in a new tab of the current Herdr workspace, as a side quest that doesn't derail this conversation. Use for /herdr-dispatch or an explicit \"dispatch this to a new tab\", not just because work could run in parallel. Requires HERDR_ENV=1."
argument-hint: <request to run in a new tab>
---

# Herdr Dispatch

The request is: **$ARGUMENTS**

Do not work on it here. Your only job is to hand it to a new tab and get out of the
way, so this conversation stays on its own topic.

## Step 1 -- Check

```bash
test "${HERDR_ENV:-}" = 1 && command -v herdr
```

If that fails, say you are not in a Herdr-managed pane and stop.

If the request is empty, ask what to dispatch and stop.

## Step 2 -- Build the prompt

Pass the request through **verbatim**. A request that starts with a slash command
(`/case-review-one 1234`, `/session-wrapup`) stays a slash command; it runs in the new
session.

The new session knows nothing about this conversation. If the request leans on it
("look into that error", "draft a reply to him", "the file we just changed"), append
a short block after the request with only the facts needed to start: names, paths,
case or issue numbers, the error text. Keep it under ~15 lines. Do not append one
when the request stands on its own, and never append one to a slash command.

```
<request verbatim>

---
Context from the tab that dispatched this:
- <fact>
```

## Step 3 -- Launch

Pipe the prompt through a quoted heredoc so nothing in it is shell-expanded:

```bash
python3 ~/.claude/skills/herdr-dispatch/scripts/herdr_dispatch.py launch <<'HERDR_DISPATCH_EOF'
<prompt>
HERDR_DISPATCH_EOF
```

The script creates a tab in this workspace (`$HERDR_WORKSPACE_ID`), rooted in this
session's working directory, labelled with the request's first few words. It starts
`claude` there and sends the prompt. Focus stays in this tab.

Flags, only when the user asks for them:

| Flag | When |
|---|---|
| `--focus` | "and take me there", "switch to it" |
| `--model M` / `--effort E` | the user names a model or effort; otherwise Claude Code's defaults |
| `--cwd DIR` | the user names a different directory, or the request is plainly about another tree (a case dir, an issue worktree) |
| `--label TEXT` | the user names the tab |

Every prompt is saved to `~/.cache/herdr-dispatch/YYYY-MM-DD/` before launch.

## Step 4 -- Report

Relay the script's one line (tab label and ID) and stop. Do not start on the request,
summarize it, or offer follow-ups. The next message picks up whatever this
conversation was doing before.

Exit code 2 means claude started but is waiting on a startup dialog, almost always
the folder-trust prompt on a directory Claude Code has not run in. Tell the user to answer
it in the new tab, then run the `resume` command the script printed.
