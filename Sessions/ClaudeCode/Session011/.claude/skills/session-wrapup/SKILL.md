---
name: session-wrapup
description: Close out a work session before /clear or before closing the terminal. Record decisions, propose a fix for anything Claude got wrong, commit only this session's own files, and save a dated summary the next session can start from. Use for "wrap up", "end of session", or /session-wrapup.
---

# Session Wrapup

Write down what this session knew, so clearing the context loses nothing. Everything goes into plain Markdown files in the project:

- `notes/decisions/`: one file per lasting decision
- `notes/sessions/`: one summary per session
- `notes/harness-fixes.md`: one line per fix made after Claude got something wrong

Create a folder the first time you need it.

## 1. Review the session

From this conversation, list:

- **Done**: what was finished
- **Decided**: choices with reasons worth keeping
- **Open**: unfinished work and next steps
- **Files changed**: built from this conversation's own Edit and Write calls and any commands that wrote files. Do not build it from `git status`. Other sessions may be working in the same repo, and their files are not yours. This list limits everything step 4 commits.

## 2. Record decisions

For each decision with lasting impact (architecture, process, tooling), write `notes/decisions/YYYY-MM-DD-<short-slug>.md`:

```markdown
# <the decision>

Date: YYYY-MM-DD

**Why:** <the context and the reason, in two or three sentences>

**Instead of:** <the option you didn't take, if there was one>
```

Skip routine choices. Most sessions record zero to two decisions.

## 3. What went wrong?

If the user corrected Claude this session, or Claude retried the same failing command, or a hook blocked it, propose a fix so it can't happen again. Prefer a mechanical fix: a hook, a permission rule, a script check, a test or a lint. Fall back to a written rule (CLAUDE.md, a skill, memory) only when nothing mechanical fits, and say why.

Apply the fix only after the user agrees. Then add one line to `notes/harness-fixes.md`:

```
- YYYY-MM-DD | <what went wrong> | <fix type: hook, rule, check, prose> | <where it lives> | <model in use>
```

Recording the model tells you later which fixes a newer model might not need.

Most sessions produce nothing here. Skip it silently.

## 4. Commit only this session's files

- Stage only the paths on the step 1 list, one by one, by name. Never stage everything or a whole folder.
- Before staging a file, check its diff. If it holds changes this session didn't make, leave it out and report it as mixed.
- Write the commit message about the change, not the session: `fix(apex-tests): stop seeding duplicate accounts`, not `session work, Dec 7`.
- Anything else still uncommitted is **drift** from another session. Report it as a count, and don't commit it, stage it, or ask about it.

If nothing on the list changed in the repo, don't commit. That's normal.

## 5. Save the summary

Write `notes/sessions/YYYY-MM-DD-<short-slug>.md`. If the file already exists, append under a `---` line. Never overwrite it, because a session running in parallel may have written there.

```markdown
# <one sentence: what this session did>

## Done
- ...

## Decisions
- (links to notes/decisions/ files, or "None")

## Open
- ...

## Drift
- (other sessions' uncommitted files, as a count; leave this out if there are none)

## Files changed
- ...
```

Keep it factual, in bullets, and don't inflate what was done. Show the summary to the user, then tell them it's safe to `/clear`.

The next session starts by reading the newest file in `notes/sessions/`, not by scrolling back through the old chat.
