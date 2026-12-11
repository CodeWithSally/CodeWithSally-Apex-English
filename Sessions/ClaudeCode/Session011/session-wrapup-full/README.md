# session-wrapup: the full version

This is the `/session-wrapup` skill I run at the end of almost every session, with the scripts it calls. It's cleaned of my own paths and names but otherwise unchanged. If you'd rather start small, the portable version in [`../.claude/skills/session-wrapup/`](../.claude/skills/session-wrapup/) needs no scripts and writes plain Markdown into the project.

Why scripts? Every decision note, session note and cost record is written by a script with fixed flags, so every file has the same frontmatter. That makes them easy to grep and filter later, and Claude never has to work out the file format on the fly.

## Files

| File | What it does | Called in step |
|---|---|---|
| `SKILL.md` | The skill: ten steps from reviewing the session to printing the end marker | (the skill itself) |
| `bin/decision.py` | Creates, updates, supersedes and lists decision notes | 2 · Record decisions |
| `bin/harness_fix.py` | Logs a fix made after Claude got something wrong, the model it was for, and whether to re-test it on newer models (`due --model <new>`) | 6 · Harness fixes |
| `scripts/drift-check.sh` | Lists uncommitted files in your framework repos that belong to other sessions, and whether earlier notes already reported them | 8 · Drift sweep |
| `bin/cost_state.py` | Prices a session's transcript at API list prices, tags it by folder, and reports by case, project, month or model | 9 · Save |
| `bin/prices.example.json` | The per-model price table `cost_state.py` reads. Copy it to `$AGENT_HUB/costs/prices.json` and check the rates against the [pricing page](https://platform.claude.com/docs/en/about-claude/pricing). | 9 · Save |
| `scripts/save-archive.sh` | Writes the session note with frontmatter, never overwriting an existing one | 9 · Save |
| `scripts/list_sessions.py` | Lists session notes, newest first, filtered by project, case, folder or date. This is what a new session reads to pick up where you left off. | (next session) |

Steps 3 and 4 (project state and case notes) call two scripts of my own that track projects and support cases. They're tied to how my business runs, so they're left out. The skill describes what those steps do, so you can plug in your own or delete them.

## What it writes

Everything goes into one folder of plain files, the **agent hub** (`~/agent-hub` by default). Make it a git repo and it's backed up and versioned.

```
~/agent-hub/
├── sessions/YYYY/YYYY-MM/YYYY-MM-DD-<session id>.md   one note per session (save-archive.sh)
├── decisions/YYYY-MM-DD-<slug>.md                      one note per lasting decision (decision.py)
├── tasks/                                              follow-ups; drift-check.sh greps these
├── costs/prices.json + costs/sessions/…/<id>.json      API-equivalent cost per session (cost_state.py)
└── harness/fixes.jsonl                                 one line per harness fix (harness_fix.py)
```

## Set it up

1. Copy this folder to `~/.claude/skills/session-wrapup/`. The skill calls the scripts from there.
2. `chmod +x scripts/*.sh`. `decision.py` needs PyYAML (`pip install pyyaml`); the rest use only the standard library.
3. Copy `bin/prices.example.json` to `~/agent-hub/costs/prices.json`.
4. Point it at your own folders:
   - `AGENT_HUB`: the hub's location, if not `~/agent-hub`. Every script reads it.
   - `FRAMEWORK_REPOS`: space-separated repos that hold your Claude setup, for the drift sweep (default `~/.dotfiles`).
   - `CWD_RULES` in `bin/cost_state.py`: how a folder maps to a case, issue or project tag.
5. At the end of a session, run `/session-wrapup`. In a new session, ask "where did we leave off?" and have Claude run `scripts/list_sessions.py --cwd .` and read the latest note.

Try a few things:

```bash
python3 bin/cost_state.py scan                 # price every transcript you have
python3 bin/cost_state.py report --by month    # what would the API have cost?
python3 bin/harness_fix.py due --model claude-opus-5-5   # fixes to re-test on a new model
```
