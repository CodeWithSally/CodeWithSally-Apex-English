# Skills from my own setup

Seven of the skills I actually use, cleaned of private details (my paths, org, customers
and teammates). Run counts are from my skill-usage log, August 31 to December 7, 2026
(604 runs of 56 skills in total; `/session-wrapup` led with 149). Each folder is the
whole skill: `SKILL.md` plus any `scripts/` and `references/` it uses.

These are examples to read and adapt, not drop-in installs. Every place where my setup
differs from yours is marked **Adapt this** in the skill itself.

| Skill | What it does | Runs | Depends on |
|---|---|---|---|
| [`transcription`](transcription/) | Turns Zoom recordings into meeting notes (attendees, recap, action items, transcript) with one subagent per recording, and proposes screenshots from screen-share calls. Also turns YouTube videos into markdown transcripts. | 38 | A Whisper ASR server with diarization (`WHISPER_URL`), `ffmpeg`, `yt-dlp`; optionally the Zoom and Microsoft 365 or Google Calendar connectors |
| [`herdr-dispatch`](herdr-dispatch/) | Hands a side request to a fresh Claude session in a new Herdr tab, so this conversation stays on topic. | 29 | [Herdr](https://herdr.dev) (`HERDR_ENV=1`) |
| [`case-review-tabs`](case-review-tabs/) | Opens each open support case as its own Claude session in a Herdr tab, after one shared Slack search for all of them. | 25 | Herdr (TUI or desktop app), the Slack connector, case notes from `case-create`, and a per-case review skill of your own (described in the skill) |
| [`loop-item`](loop-item/) | Keeps a list of things I'm waiting on (a reply, an email, a file) and checks them every 30 minutes from one `/loop` tab, each check in a cheap subagent. | 22 | `/loop`, PyYAML; `gh` and email connectors for the checks you add |
| [`case-create`](case-create/) | Creates a Salesforce Case (with a duplicate check, contact lookup, description and classification) and the local case note other skills read. | 18 | A Salesforce org with Case, through a Salesforce MCP server or the `sf` CLI |
| [`preview-nvim`](preview-nvim/) | Opens a draft in nvim beside the session so text can be copied without the terminal's hard line wraps. | 16 | `nvim`; Herdr, or a terminal you can launch (Foot in mine) |
| [`grill-me`](grill-me/) | Interviews you about a plan one question at a time, each with a recommended answer, and saves the decisions to a markdown file as it goes. | 4 | Nothing |

`grill-me` is here because I called it "probably the most useful skill I've ever
created" in Part 5, and the log says it ran 4 times. The skills that earn their place
are the everyday chores.

## Notes on a few of them

- **case-create and Salesforce skills.** On the call I described Claude asking which
  Salesforce skills to load when a case means building something. That prompt runs when
  the case's SFDX project is set up (a separate skill, not included). The bundles it
  offers, all from [`forcedotcom/sf-skills`](https://github.com/forcedotcom/sf-skills),
  are in [`case-create/references/skill-bundles.md`](case-create/references/skill-bundles.md).
  Break-fix cases usually get none.
- **case-create's note.** My version writes the note through a small Python script so
  every note has the same frontmatter. The schema is in
  [`case-create/references/case-note.md`](case-create/references/case-note.md).
- **The email loop is gone from this list.** It used to be a local skill that ran on a
  `/loop` every few minutes to sort my inbox. Since Part 10 it runs as a cloud routine
  once an hour, so there's no local skill left to share.
- **transcription** in my setup also pulls teammates' recordings from a shared OneDrive
  and Zoom cloud recordings, backs everything up to a NAS, and writes into an Obsidian
  vault. Those parts were taken out; the core flow is intact.

## Install

Copy a skill's folder into `~/.claude/skills/` to use it everywhere, or into a
project's `.claude/skills/` to use it in that project only:

```bash
cp -r case-create ~/.claude/skills/
```

The `SKILL.md` files call their scripts at `~/.claude/skills/<name>/scripts/...`. If you
install a skill into a project instead, change those paths to match. Start a new Claude
Code session after copying, then run it as `/<name>` or just ask for it.
