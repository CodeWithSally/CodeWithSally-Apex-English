---
name: loop-item
description: "Track ad hoc watches (a reply, an email, a file, a process) as notes in ~/agent-hub/loop-items, checked by a recurring /loop running in its own tab. Use for \"watch for a reply on...\" or \"what am I watching for\". Not for one-off /loop."
---

# Loop Item

A **loop-item** is a single thing you're waiting on, stored as an atomic note at
`~/agent-hub/loop-items/YYYY-MM-DD-<slug>.md`, listed with
`loop_item_state.py list`. This skill manages that list (add/list/remove) and defines
the single-pass `tick` that checks it. The recurring run is one long-lived Claude
session, in its own terminal tab, running:

```
/loop 30m /loop-item tick
```

(Adapt this: in my setup a small launcher skill starts that tab in a Herdr "Loops"
workspace at the start of the day, alongside my other loops. Any terminal tab you leave
open works. Change `LOOP_ITEMS_DIR` at the top of the script to keep the notes elsewhere.)

## Shape

- **Session-scoped:** the loop dies with its tab and never runs unattended.
- **Explicitly started** by you (or your launcher); starting it again is also the recovery step when the tab has died.
- **Never silent on change:** a pass, an exhaustion (max-checks reached without passing), or an empty list is always reported. A watch that stops mattering must say so, not vanish.

## The one tool

```
python3 ~/.claude/skills/loop-item/scripts/loop_item_state.py <command>
```

It owns the frontmatter convention AND the pass/fail/exhaustion transitions
(`record-check`) -- don't hand-derive those in a prompt, and don't hand-edit the
markdown. Requires PyYAML (`pip install pyyaml`).

## Frontmatter schema (owned by the script)

| Field | Values | Notes |
|---|---|---|
| `title` | text | required |
| `check` | text | required. Natural language describing **both** what to check and what counts as a pass -- see "Add a loop-item" below |
| `status` | `active` \| `resolved` \| `exhausted` \| `cancelled` \| `paused` | default `active` |
| `max-checks` | integer | optional; omitted = check until told to stop |
| `checks-done` | integer | starts at 0, incremented by `record-check` |
| `on-pass` | text | optional; what to do when it passes. Default if absent: tell the user what happened, mark resolved |
| `on-fail` | text | optional; what to do on a non-passing check. Default if absent: nothing -- just re-check next tick |
| `created` | `YYYY-MM-DD` | set once |
| `last-checked` | ISO datetime | set by `record-check` |
| `resolved-at` | ISO datetime | set when status leaves `active` |

## Workflows

### Add a loop-item

Ask (or infer from context) what to watch and how to know it's done. **The `check`
text must state the pass condition explicitly**, e.g. "Check GitHub issue #123 on
my-org/my-repo for a reply after my comment asking whether the test failure is on their
side; pass = a maintainer has replied" -- not just "check the issue." A vague check
forces the same judgment call every 30 minutes instead of once at add-time.

```
python3 ~/.claude/skills/loop-item/scripts/loop_item_state.py add \
  --title "Issue #123 reply" \
  --check "gh issue view 123 --repo my-org/my-repo --comments; pass = a maintainer has replied after my comment about the failing test" \
  --on-pass "Summarize what the maintainer said"
```

Add `--max-checks N` if this shouldn't watch forever (default: unlimited, i.e. until
resolved, exhausted -- if capped -- or manually removed). Add `--on-fail "..."` only
if a non-passing tick should actually do something (post somewhere, escalate after
N tries); leave it off for the common case of silently trying again.

Report the created slug. The running loop picks it up on its next tick; if no loop tab
is running, say so and give the `/loop 30m /loop-item tick` command.

### List loop-items

```
python3 ~/.claude/skills/loop-item/scripts/loop_item_state.py list          # active only
python3 ~/.claude/skills/loop-item/scripts/loop_item_state.py list-all      # everything
```

Present as a short table (slug, status, progress, title).

### Remove a loop-item

```
python3 ~/.claude/skills/loop-item/scripts/loop_item_state.py remove <slug>
```

Soft-removal (`status: cancelled`) -- the note and its history stay, it just drops
out of the active set and the running loop's checks.

### Tick (fired by `/loop 30m /loop-item tick` -- not normally typed by the user)

1. `python3 ~/.claude/skills/loop-item/scripts/loop_item_state.py list --json` for active
   items. If empty, print one line saying there is nothing to watch and end this tick.
   Never cancel or stop the loop itself: it keeps ticking cheaply (one script call) so a
   newly added item is picked up without a restart. That is deliberate, not a leak.
2. For each active item, dispatch a fresh `general-purpose` subagent with `model: sonnet` (not a fork --
   the check is a stateless read, nothing to inherit) to perform it, one per item, in
   parallel when there's more than one. Prompt it with the item's `title` and `check`
   text verbatim, tell it which tool fits (`Bash`/`gh` for GitHub, Gmail/Outlook MCP
   tools for email, `Bash`/`Read` for local files or processes, `WebFetch` for a URL,
   etc.) -- the same judgment used to run any check manually -- and ask it to return
   ONLY a verdict line (`PASS` or `FAIL`) plus a one-to-two-sentence reason, not raw
   tool output. This keeps the (potentially large) check output -- issue threads,
   email bodies, search results -- out of the main loop's context; only the verdict
   comes back.
3. Record the outcome: `python3 ~/.claude/skills/loop-item/scripts/loop_item_state.py
   record-check <slug> --result pass|fail`. Read its output for the item's
   `on-pass`/`on-fail` text and the resulting status.
4. Apply the outcome:
   - **Pass:** do what `on-pass` says (default if absent: just report what happened).
     Tell the user in chat, and if they might be away, also send a `PushNotification`
     one-liner. The item is now `resolved` -- nothing more to do for it.
   - **Fail, still active:** do what `on-fail` says, if anything. Default: say
     nothing -- this is the expected, silent, "still waiting" case.
   - **Fail, now `exhausted`** (hit `max-checks` without passing): always tell the user,
     even with no `on-fail` set -- this is the one outcome that must never be silent.
     Also run `on-fail` if present.
5. After processing every item, this tick is done. `/loop` fires the next one; nothing
   to reschedule.

### Stopping

Close the loop's tab. Active loop-items themselves are untouched.

## Notes

- Session-only: the loop lives in its tab and dies with it. The notes are
  unaffected; starting the loop again picks them back up.
- Not for one-off ad hoc loops with no persistent record -- that's `/loop`. Reach for
  `loop-item` specifically when the watch should survive being listed, edited, or
  picked back up later, or when more than one thing needs watching at once.
