---
name: preview-nvim
description: "Open a file in nvim for the user to review and copy text from: a split pane in the current Herdr tab, or a detached Foot window outside Herdr. Use for \"open in nvim\", \"preview in nvim\", /preview-nvim, especially right after drafting a file they will paste elsewhere."
---

# Preview a file in nvim (Herdr pane, or new Foot window)

Opens `nvim <file>` next to the current session without blocking it. Inside Herdr the
preview is a split pane in the calling agent's tab; outside Herdr it is a new detached
Foot window (my terminal emulator; swap in yours). The point isn't editing — it's giving
the user a fast, reliable way to select/yank text out of a file (terminal copy is more
predictable than trying to select text out of a chat window or a browser artifact,
especially for markdown tables).

## Usage

- **With a path:** `/preview-nvim <file>` — open that file directly.
- **With no path:** figure out the target from context (see below) before opening anything.

## Proactive trigger: any draft meant to be pasted externally

If you (Claude) just composed text meant to be pasted somewhere else — an email, a
Slack message, a GitHub issue/PR comment, a support-case reply — and only produced it
inline in the chat response, don't leave it there for the user to grab via terminal
scrollback/screen-dump copy. Claude Code's TUI hard-wraps
rendered assistant text to the pane's column width by writing literal newlines, and
those are indistinguishable from real line breaks once dumped — the user ends up manually
deleting mid-sentence newlines before they can paste. A file written via the `Write`
tool has no such artifact, since it was never terminal-rendered.

Instead: write the draft to a file (scratch dir, or wherever the surrounding work
already uses one, e.g. alongside a `DRAFT.md`) and invoke this skill on it yourself,
rather than waiting for the user to ask. This applies even if they didn't explicitly request
a preview — producing a paste-ready draft *is* the trigger.

## Determine the target file

1. **An explicit path was given** — use it as-is (expand `~` if present).
2. **No path given** — look back through the conversation for the file most recently
   written, edited, or drafted. If a draft was just produced (e.g. `DRAFT.md`, `COPY.md`, a
   `.block.html`), that's almost always the one meant.
3. **If "just the X section" or similar scoping is requested** and the full file contains more
   than that, don't dump the whole file into nvim — write the requested excerpt to a small
   sibling file first (matching whatever project/session-appropriate location the surrounding
   work already uses, e.g. alongside a `DRAFT.md`) and open that instead. Opening the whole file
   when the user asked for one section defeats the purpose — they'd have to scroll and select around
   the parts they don't want.
4. **Still ambiguous** (nothing obvious in context, multiple equally-recent candidates) — ask
   which file, don't guess. Opening the wrong file in a new window is a minor but real waste of
   their attention.

## Launch it

Check for Herdr first. `HERDR_ENV=1` means this agent runs inside a Herdr-managed pane and
the `herdr` CLI targets the current session.

```bash
test "${HERDR_ENV:-}" = 1 && echo herdr || echo foot
```

### Inside Herdr: split pane in the current tab

Split the calling pane, focus the new pane (the user wants to read and yank from it right away),
and run nvim followed by `exit` so the pane closes itself when they quit nvim:

```bash
out=$(herdr pane split --current --direction right --cwd "$PWD" --focus)
pid=$(printf '%s' "$out" | python3 -c 'import sys,json; print(json.load(sys.stdin)["result"]["pane"]["pane_id"])')
herdr pane run "$pid" "nvim -c 'set wrap linebreak' '<absolute-path>'; exit"
```

Rules:

- Always `--current`. Never omit the target — the UI-focused pane may belong to another agent.
- Direction: `right` for a wide calling pane (the normal case). Use `down` when
  `herdr pane layout --pane "$HERDR_PANE_ID"` reports the calling pane narrower than ~120
  columns, so the split doesn't produce two unusable columns.
- Take the pane ID from the JSON response, never guess it.
- The `-c 'set wrap linebreak'` scopes soft-wrapping to just this preview buffer (via
  `-c`, not a change to the user's `init.lua`) so long lines are readable without editing their
  global nvim config. `linebreak` avoids breaking mid-word.
- The `; exit` suffix is what closes the pane after `:q`. Without it the pane drops back to a
  shell that the user has to close by hand.
- Do not zoom the pane. The user zooms panes themselves with their Herdr keybind when they want one
  full-screen.
- Do not fall back to Foot when inside Herdr. A new window on top of the Herdr layout is
  what this branch exists to avoid.

### Outside Herdr: new Foot window

```bash
nohup foot nvim -c 'set wrap linebreak' "<absolute-path>" >/dev/null 2>&1 &
disown
```

Backgrounding with `nohup ... & disown` is required so the command returns immediately
instead of blocking the current tool call on the new window's lifetime. (Adapt this:
replace `foot` with your own terminal, e.g. `kitty`, `alacritty -e`, `wezterm start --`.)

Both paths: always use the absolute path — a relative path breaks if the new pane or
window's working directory doesn't match the calling shell's.

## Confirm

One line: what was opened and where (e.g. "Opened `time-tracking-section.md` in a pane to the
right." or "... in a new Foot window."). No need to explain the launch mechanics unless
something went wrong.

## If it fails

If `herdr pane split` returns a JSON error, or `foot`/`nvim` isn't found, or nothing
appears, don't retry blindly — check `which herdr foot nvim` and the error text, and report
what's missing rather than silently falling back to something
else (like printing the file contents in chat). The user asked for the terminal preview specifically
because it's the reliable copy path; a silent fallback defeats that.
