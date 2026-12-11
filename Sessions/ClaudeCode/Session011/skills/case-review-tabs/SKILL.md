---
name: case-review-tabs
description: 'Tab-per-case support case review. Does the shared Slack research once, writes it to a run directory, then opens each selected case as its own Claude session in a tab of the Herdr "Cases" workspace. Use when the user says "case review in tabs", "open each case in its own tab for review", or "case-review-tabs". Requires Herdr: the desktop app (HC_TERMINAL_ID) or the herdr TUI (HERDR_ENV=1).'
disable-model-invocation: true
model: opus
---

# Case Review (tab-per-case)

Instead of one conversation walking open cases one at a time, this does the **shared**
research once in this session, writes it to a run directory, and hands each case to its
own Claude session in its own Herdr tab. You orchestrate; the per-case sessions do the
per-case research and own their own state writes.

> **Adapt this.** Each tab runs `/case-review-one <case> <run-dir>`, a per-case review
> skill that isn't included here (it is specific to my org's fields and tools). Yours
> needs five steps: (1) read the case note `~/cases/case-<NNNNNNNN>/notes.md` and the
> shared `common.md`; (2) research the case: open tasks and recent comments in Salesforce,
> recent email with the contact, the Slack lines for this case number from `common.md`;
> (3) show a short status card and ask "What's the status here?"; (4) write the answer
> back: note frontmatter (`last-reviewed`, `status`, `waiting-on`, `summary`), a dated
> line in the note, and a CaseComment in Salesforce; (5) stop.

## Preconditions

Two Herdr hosts are supported. The launcher script picks the backend itself:

| Host | Detected by | Tabs made with | Sessions read/prompted with |
|---|---|---|---|
| Herdr desktop app | `HC_TERMINAL_ID` set | `herdr-app do` (space per case) | `hc` |
| herdr multiplexer (TUI) | `HERDR_ENV=1` | `herdr` (workspace `Cases`) | `herdr agent` |

```bash
test -n "${HC_TERMINAL_ID:-}" || test "${HERDR_ENV:-}" = 1
```

If that fails, say you are not inside Herdr and stop. In the app, `HERDR_ENV` is unset,
so never gate on it alone.

## Step 1 — Roster

List the open cases: every `~/cases/case-*/notes.md` whose frontmatter has `open: true`.
Read `case`, `account`, `summary`, `waiting-on` and `last-reviewed` from each.

A note with `status: closed` but `open: true` is stale: set `open: false`, report those
in one line, and drop them from the roster.

Skip any case whose `last-reviewed` is today. Announce open count vs already reviewed
today.

## Step 2 — Survey

**Cases passed as arguments** (e.g. `/case-review-tabs 1234 1240`): that is the
selection. Skip the survey and the "reviewed today" filter, say in one line which
cases you are opening, and go straight to Step 3.

Otherwise, present the remaining cases in account-name order as a numbered list (case number,
account, summary, waiting-on, last-reviewed) and ask:

```
Reply with the numbers to open (e.g. "1 3 5"), "all", or "none".
```

Wait. Parse into a set of case numbers. Ask once if ambiguous. "none" ends the skill.

## Step 3 — Shared research

Create the run directory:

```bash
mkdir -p ~/.cache/case-review/$(date +%F)
```

Spawn **one shared subagent**, the Slack agent, with `model: sonnet`. It stays shared
rather than per-case because team channels span every case, and reading them once and
matching centrally is cheaper than one read per tab. Prompt:

```
Read the last 7 days of these Slack channels with the Slack connector: <your team and
support channels>, plus each customer's own channel where the case note names one.
Do not interact with the user. Match each message thread to one of these cases by case
number, account name or contact name: <case number | account | contact, one per line>.
Return ONLY this block:

SLACK:
- Case <number> | #<channel> | <date> (<who>) | <one-line gist>
(or the literal line "SLACK: none")
UNMATCHED:
- #<channel> | <date> (<who>) | <gist>   (customer-related threads that match no case)
```

Do **not** spawn per-case research subagents. That work belongs to the per-case sessions.

When it returns, write `common.md` in the run directory containing its block verbatim:

```markdown
# Shared case-review research — YYYY-MM-DD

Cases in this run: 1234, 1240, ...

SLACK:
- Case 1240 | #support | 2026-12-05 (teammate) | ...
```

Keep `SLACK: none` as a literal line when empty — the per-case sessions grep for
their own case number and need the block present either way.

## Step 4 — Launch the tabs

```bash
python3 ~/.claude/skills/case-review-tabs/scripts/case_review_tabs.py launch \
  --run-dir ~/.cache/case-review/<date> \
  --cases "1234 1240 1251" \
  --model sonnet --effort high --focus
```

In the Herdr desktop app the script gives each case its own space (folder = the case
dir, named `<case> - <Account Name>`) and starts `claude --model sonnet --effort high` in
a "Review" tab there, prompted with `/case-review-one <case> <run-dir>`. In the herdr
TUI it uses one `Cases` workspace with a tab per case.

Defaults are `sonnet` / `high`: the tab's job is research and reporting. When the user
wants deeper analysis in a tab they switch that session's model themselves (`/model`); do
not change the launch defaults unless they ask. `--focus` switches to the last case at
the end. A tab that already holds a running agent is left alone; pass `--restart-idle`
to reprompt an idle one instead.

A case with no `~/cases/case-XXXXXXXX/` directory gets one created — the bare
directory, so the tab has a home. That is deliberately not a full case project (no
scratch org or data). Mention any directory you created when you relay the launch output.

Sessions start sequentially, roughly 10-20s each. Relay the script's per-case
lines and its final summary.

### The folder-trust dialog

**Desktop app:** the review prompt is passed to `claude` as its positional initial
prompt, so Claude submits it itself after the user answers the trust dialog. Nothing to
resume. Tell the user which case dirs were new (the `case directory created` lines) so
they know which tabs are waiting on them.

**TUI:** a case directory Claude Code has not been run in before opens with "Is this a
project you created or one you trust?", and the session sits there. `agent start`
reports `agent_not_ready`; the script treats that as **pending, not failed** and prints
the `resume` command to run afterwards.

Tell the user which tabs are waiting and let them answer the dialogs. Do not answer a
trust prompt on their behalf. Once they confirm:

```bash
python3 ~/.claude/skills/case-review-tabs/scripts/case_review_tabs.py resume \
  --run-dir <run-dir> --cases "<the pending numbers>"
```

`resume` only prompts cases that are not in `<run-dir>/prompted.json`. Respect that
ledger. Prompting a session that is already reviewing is **not** harmless: `agent prompt`
submits whatever is in the input box along with the text, so it destroys a reply the
user is part-way through typing. `--force` exists for a deliberate re-send and nothing else.

Never guard this by reading the pane instead. Claude Code runs on the terminal's
alternate screen, so `agent read` cannot see a prompt that has scrolled past the
viewport, and a screen-based check will re-prompt live sessions.

## Step 5 — Hand off and monitor

Tell the user the tabs are up and that each case is reviewed by talking to its own tab.
Stay in this session as the monitor.

```bash
python3 ~/.claude/skills/case-review-tabs/scripts/case_review_tabs.py status
```

It prints one line per case: `working` (still researching), `idle`/`done` (card is
up, waiting on the user), or `blocked` (a permission prompt or question — the user needs
to visit that tab). Re-run on request; do not poll in a loop unasked.

To read what a case session concluded without switching tabs:

```bash
hc read <address> --lines 120                                    # desktop app (address from status)
herdr agent read case1234 --source recent-unwrapped --lines 120   # TUI
```

## Step 6 — Wrap-up

When the user says they're done, run `status` once more, then report which cases
finished and which are still idle/blocked. Add the `UNMATCHED` lines from the Slack
agent as "Other Slack activity" — those belong to no case tab, so this session is the
only place they can land.

## Rules

- Survey before any research. The user often has status upfront and will cut the list.
- Only the shared Slack subagent runs here. Per-case research belongs to the tabs.
- `--model sonnet --effort high` is the default for the per-case sessions.
- Never close a case tab you did not create, and never close one whose agent is
  `working` or `blocked`.
- Never re-prompt a case that `prompted.json` already lists, and never answer a
  folder-trust or permission dialog in a case tab for the user.
- Each per-case session owns its own frontmatter, note body, and CaseComment
  writes. Do not make those writes from this session — you would race the tab.
