---
name: session-wrapup
description: "Close out a work session: record decisions, update project and case state, commit this session's own changes (never other sessions'), and save a summary to the agent hub. Use for \"wrap up\" or \"end of session\"."
---

# Session Wrapup

Summarize what was accomplished in this session and update the relevant tracking files.

Works from any directory; all paths are absolute.

## Key Paths

- **Agent hub**: `$AGENT_HUB` (default `~/agent-hub`). Plain files, its own git repo.
- **Skill scripts**: `~/.claude/skills/session-wrapup/bin/` (state scripts) and `~/.claude/skills/session-wrapup/scripts/` (wrapup helpers)
- **Decisions**: `$AGENT_HUB/decisions/` via `bin/decision.py`
- **Harness fixes**: `$AGENT_HUB/harness/fixes.jsonl` via `bin/harness_fix.py`
- **Costs**: `$AGENT_HUB/costs/` via `bin/cost_state.py`
- **Session notes**: `$AGENT_HUB/sessions/{{YYYY}}/{{YYYY-MM}}/{{date}}-{{session-id[:8]}}.md` (one per session; plain files written only by `scripts/save-archive.sh`; `scripts/list_sessions.py` reads their frontmatter)

## Never Write over an existing note

Use the owning script, or Edit for a body entry. Never use Write on an existing note: a parallel session's wrapup can make a file look absent, and Write destroys what is there.

## Account (optional)

If you run two claude.ai accounts (say, work and personal), the work one can set `CLAUDE_CONFIG_DIR` to `~/.claude-team`. Check with `echo "${CLAUDE_CONFIG_DIR:-personal}"`. Both write session notes to the same `$AGENT_HUB/sessions/` folder; `save-archive.sh` stamps an `account:` field on each note, and `list_sessions.py --account team|personal` filters by it.

## Workflow

### 1. Review the session

From the conversation, identify:

- **What was done** -- tasks completed, problems solved
- **Decisions made** -- choices with reasoning worth recording
- **Open items** -- unfinished work and next steps
- **Cases worked on** -- support case numbers referenced or worked (if you track cases)
- **Files changed** -- created, modified, or deleted. Build this from this conversation's own Edit/Write calls and the Bash commands that wrote files, never from `git status`. It is the session's file list, and it bounds everything step 7 commits.
- **Repos touched** -- every git repo the session changed files in (needed for step 8)
- **Projects touched** -- project slugs from step 3 (needed for the session note frontmatter)
- **One-line summary** -- a single sentence for the `summary` field; this is what `scripts/list_sessions.py` shows per row

### 2. Record decisions

Record each decision with lasting impact (architectural, process, strategic) as a decision note:

```bash
python3 ~/.claude/skills/session-wrapup/bin/decision.py new \
  --domain <strategy|marketing|ops|tooling|cases> \
  --title "{{decision}}" --why "{{context}}" \
  [--project <project-slug>] [--related "[[person-or-case]]"] [--supersedes <id-of-reversed-decision>]
```

Skip routine choices. Product and architecture decisions for an app belong in that app's repo as ADRs, so they travel with the code.

### 3. Update project state

If you track projects (I keep a `PROJECT.md` with frontmatter in each project folder, owned by a script of my own that isn't included here), match the session work to the best-fit project(s) and update each one actually touched: a one-line summary, a last-reviewed date, and a status if it finished or was parked.

If the session produced progress or a blocker worth keeping, append a dated entry to the project note's body with the Edit tool. If the session maps to no active project, skip this step.

### 4. Update case notes

If you track support cases (I keep one folder per case with a `notes.md`, updated by another script of my own that isn't included here), for each case worked:

- Update the frontmatter fields that changed (summary, last reviewed, status, waiting on).
- Append a dated entry documenting what was done, at the end of the note with the Edit tool (never Write-overwrite).
- Check off completed `- [ ]` items (`- [x]` with `✅ {{date}}`) by a targeted Edit of that line only.

If no note exists, skip it. Creating case notes is another skill's job, not wrapup's.

### 5. Update context files if needed

Only for durable changes, never session detail: a new team member, a priority shift, a new tool or workflow adopted, a goal change. Update the context files your CLAUDE.md points at.

### 6. Harness fixes, skills and memory

- **Agent went wrong this session** (the user corrected it, it retried the same failing command, a hook blocked it, it shipped something a check would have caught): propose a fix so it can't recur. Prefer a mechanical fix: a hook, hookify rule, script guard, check or lint. Fall back to prose (CLAUDE.md, skill, memory) only when nothing mechanical fits, and say why. Apply on the user's go-ahead, then log it:
  ```bash
  python3 ~/.claude/skills/session-wrapup/bin/harness_fix.py add --failure '<what went wrong>' \
    --fix-type <hook|hookify|script-guard|check|lint|config|prose|removal> --location '<file or rule>' \
    --scope <global|repo-name|...> --encodes '<what the model fails to do on its own>' --model <this session's model id>
  ```
  A fix made during the session (not just proposed) is logged the same way.
- **Skill misfired or needed correction this session**: propose the `SKILL.md` patch now while context is fresh (lines to change and the new text); apply it on the user's go-ahead.
- **Memory**: write or update a memory file for a durable feedback correction, reference pointer, or preference not already captured elsewhere. A correction that a user-level skill should follow from any directory belongs in that skill, not only in memory.

Most sessions produce nothing here. Skip silently.

### 7. Commit framework changes

Framework repos (the ones that hold your Claude setup, e.g. `~/.dotfiles` with `~/.claude/skills/` linked into it) are committed directly on their default branch.

**Scope is this session only.** Several sessions often run in parallel, so these repos usually hold other sessions' uncommitted work. Commit only paths on the step 1 file list, staged by name (`git add <path>`); never `git add -A`, `git add .`, or a directory. `git status` is not the commit list: a dirty path this session did not touch is not this session's to commit, and not something to ask about. No session changes in a repo means no commit there, which is normal.

Before staging a file on the list, glance at `git diff <path>`. If it holds hunks this session did not make (another session edited the same file), don't commit it: name it under "Uncommitted drift" as mixed and move on.

**Commit messages name the framework change, not the session.** These logs are a changelog; the session narrative lives in the session note under `$AGENT_HUB/sessions/`. Conventional-commit form:

```
<type>(<scope>): <what changed>

<why it changed, in a sentence or two>
```

`<type>` is `feat` | `fix` | `refactor` | `docs` | `chore`; `<scope>` is the skill or component.

Good: `fix(ops-check): un-pin the demo check from a single package version`
Bad: `chore(wrapup): ops-check run, case 1234 archived, sync recovered`

One commit per coherent change: two unrelated changes in one session are two commits.

**Self-updating skill knowledge commits without asking.** When a dirty file is a skill's own additive reference append with no behavioral change mixed in (e.g. a transcription skill's correction glossary), commit it as its own commit named for the skill (`chore(transcription): correction glossary appends`).

### 8. Drift sweep

Run the bundled check. It lists what is still dirty in the framework repos and looks each path up in the last 10 session notes and the open task files:

```bash
~/.claude/skills/session-wrapup/scripts/drift-check.sh
```

Step 7 already committed this session's files, so anything listed belongs to another session, usually one still running in another tab. It is report-only: never commit it, never stage it, and never ask the user whether to commit it; the owning session commits its own work. Each line is tagged `NEW` or `REPORTED`:

- **NEW**: count it. In the summary, "Uncommitted drift" gets one line per repo (`dotfiles: 5 files from other sessions`), not the path list; the paths go in the saved note only.
- **REPORTED**: the same, and if the line shows no `task:`, file a follow-up task naming the paths, since a path seen across several notes is likely abandoned rather than in progress. Note the task in the summary.

**Other repos the session touched**: run `git status --short` there and report the dirty-file count and branch under Open Items. Report only. Those repos have their own commit conventions and wrapup does not commit them.

### 9. Save and display the session summary

First record the session's cost in the ledger at `$AGENT_HUB/costs/`:

```bash
python3 ~/.claude/skills/session-wrapup/bin/cost_state.py current
```

It prices this session's transcript (subagents included) at API list prices and auto-tags it from the starting directory. If the session worked on a case, issue, project or feature that the directory doesn't show, tag it, with one value per key:

```bash
python3 ~/.claude/skills/session-wrapup/bin/cost_state.py tag "$CLAUDE_CODE_SESSION_ID" case=1234 feature=experience-cloud
```

Put the total in the summary's `## Cost` line. It is an API-equivalent estimate, not a bill.

Build the summary after steps 7 and 8 so it reflects what was committed and what drifted:

```markdown
# Session Summary -- {{date}}

## What We Did

- (completed tasks and accomplishments)

## Decisions Made

- (or "None")

## Open Items / Next Steps

- (unfinished work, follow-ups, dirty non-framework repos)

## Uncommitted drift

- (other sessions' dirty files: per-repo counts, mixed files from step 7, any task filed; omit the section if none)

## Files Changed

- (files with a brief description)

## Cost

- $N.NN API-equivalent (M calls, model); tags: area=..., case=...
```

Be factual and don't inflate accomplishments. Bullets, not paragraphs.

Save it without prompting. Write the summary to a scratch file, then hand it to the bundled script with the frontmatter fields as flags:

```bash
~/.claude/skills/session-wrapup/scripts/save-archive.sh <scratch-file> \
  --summary "one sentence: what this session did" \
  [--projects slug-a,slug-b] [--cases 00001234,00001250] \
  [--repos dotfiles] [--drift <count of lines from step 8>]
```

`--summary` is required; it is the row text in `scripts/list_sessions.py`. `--projects` takes the slugs from step 3, `--cases` the case numbers from step 4, `--repos` the repos committed in step 7, `--drift` the number of NEW/REPORTED lines from step 8 (omit when clean).

The script writes one note per session, named by date plus the first 8 characters of `$CLAUDE_CODE_SESSION_ID` (the Bash tool sets it; it matches the transcript file under `~/.claude/projects/`). It creates the note with frontmatter (`date`, `time`, `session-id`, `account`, `cwd`, `summary`, `projects`, `cases`, `repos`, `drift`) and the summary as the body, and verifies the file ends with the summary. A second wrapup in the same session appends to the same note under a `---` separator. If it exits non-zero, read its message and re-run; don't fall back to Write (it would clobber a parallel session's note).

Then display the summary to the user.

### 10. Print the end-of-session marker

The last thing in the response, verbatim, with nothing below it:

```
================================================================
==================  SESSION WRAPPED  ============================
================================================================
```

It signals that the session is closed and a fresh one can start, so print it even on a light wrapup. Questions and offers go above it.
