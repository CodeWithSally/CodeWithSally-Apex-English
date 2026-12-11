---
name: transcription
description: "Transcribe Zoom recordings into structured meeting notes (with screenshot candidates for screen-share calls) and YouTube videos or playlists into markdown, using a self-hosted Whisper server. With no arguments, processes every local recording that has no note yet. Use for \"transcribe this meeting\", \"create meeting notes\", \"transcribe everything\", \"add screenshots\"."
---

# Transcription

Transcribe audio and video content into structured markdown notes. Two source types:

- **Zoom recordings** -- transcribe local meeting audio and produce structured meeting notes. Handled below.
- **YouTube videos/playlists** -- download captions or audio and save clean transcripts. Follow [`references/youtube.md`](references/youtube.md) instead; none of the Zoom orchestration applies.

Run autonomously end-to-end. Do not ask for confirmation, do not enter plan mode.

This file is the orchestration layer only: find recordings, dispatch a subagent per
recording, run the screenshot menu with the user. The per-recording work is in
[`references/meeting-agent.md`](references/meeting-agent.md) and is read by the
subagents, not here.

## Setup (adapt this)

| Setting | Default | What it is |
|---|---|---|
| `WHISPER_URL` | none, required | Base URL of a Whisper ASR server with diarization (I run WhisperX in a container on a machine at home) |
| `ZOOM_DIR` | `~/Documents/Zoom` | Where the Zoom desktop app saves local recordings, one folder per meeting |
| `NOTES_DIR` | `~/notes/meetings` | Where meeting notes are written |

Needs `curl`, `ffmpeg`/`ffprobe`, `python3`, and `yt-dlp` for YouTube.

My own version also pulls in teammates' recordings from a shared OneDrive and Zoom
cloud recordings, backs recordings up to a NAS that transcribes them on a timer, and
writes notes into an Obsidian vault. Those parts are tied to my machines and were taken
out; the flow below is the core.

---

## Zoom Meeting Recordings

### Finding Recordings

Each Zoom recording is a folder in `ZOOM_DIR` named:

```
YYYY-MM-DD HH.MM.SS Meeting Title
```

### Determining What to Process

**With a specific recording path or title:** Process only that recording.

**With no arguments:** First check the conversation context. If the user is clearly
referring to one specific meeting ("meeting finished, transcribe it" right after a known
call), scope to that recording only — do NOT batch everything. Another Claude session may
already be processing other recordings, and double-dispatching one causes duplicate
work and transcript clobbering. Batch all unprocessed recordings only when the request
is genuinely general ("transcribe everything", "catch up on recordings", a scheduled run).

Run the helper script to get the list:

```bash
bash ~/.claude/skills/transcription/scripts/find-unprocessed.sh
```

Each line of output is one recording folder with no note yet. It matches a recording
to its note on the **date + start-time key** (`2026-07-09 (14.58)`) rather than the
title, because note titles get corrected after transcription — Zoom can't put a `:` in a
folder name. Do not "helpfully" re-check by title. If the script produces no output,
there is nothing new. Do not ask for confirmation before proceeding with the batch.

A recording that is only seconds long, or measures silent (`ffmpeg -af volumedetect`,
mean below -50 dB), is a no-show or a test call: write a `.no-speech` file in its folder
rather than dispatching it, and the script skips it from then on.

**Confirm the Whisper server is up, once, before dispatching:**

```bash
curl -s -o /dev/null -w '%{http_code}\n' --max-time 10 "$WHISPER_URL/"
```

Any `2xx`/`3xx` means it's up. `000` means it isn't — stop and tell the user rather than
dispatching. The *subagents* never probe it; the orchestrator checks once because agents
do expensive work (Zoom lookup, calendar match) before they reach Whisper at Step 4, so
one `curl` up front saves N wasted agent runs.

If it's down, diagnose before handing it over: `ping` the host and probe the port. Host
answers ping but the port refuses means the box is up and the service is down — a more
useful thing to tell the user than "unreachable".

### Dispatch

Always use parallel agent dispatch — one `general-purpose` Agent tool call per meeting,
all in a single message, each with `model: sonnet`. This applies whether there's one
meeting or ten. Agents handle each meeting end-to-end in their own context, keeping the
main context free of transcript content.

**Prompt for each agent** — fill in the values and send nothing else. The procedure is a
file the agent reads in its own context; do not paste it into the prompt.

```
Process one Zoom meeting recording end-to-end.

Read ~/.claude/skills/transcription/references/meeting-agent.md
and follow it exactly, Steps 1 through 10. Execute immediately and autonomously —
do not ask for approval, do not enter plan mode. Return your Step 10 report.

Step 4 runs Whisper, which takes minutes. Run it in the FOREGROUND with a
600000 ms timeout and stay in your turn. Do NOT background it and do NOT end
your turn to wait for a notification — you will simply stop, and the
notification goes to your parent, not you. If you have already backgrounded
it, run scripts/wait-for-transcript.sh to block until it lands.

{RECORDING_DIR}   = <full path to the recording folder>
{RECORDING_TITLE} = <everything after the timestamp>
{DATE}            = <today, YYYY-MM-DD>
{NOTES_DIR}       = <notes folder>
```

The transcription paragraph is in the prompt on purpose, duplicating Step 4: agents act
on it before they finish reading the procedure file, and an agent that yields
mid-transcription has to be resumed by hand.

**If an agent returns early anyway** (its result is a status line like "waiting for the
transcription job", not a Step 10 report), the transcript is fine — it's still being
written to disk. Resume that agent with `SendMessage` rather than re-dispatching a new
one: re-dispatching restarts from Step 1 and throws away work. Tell it to block on
`scripts/wait-for-transcript.sh` and continue through Step 10.

While the agents run, keep working in the main context: print one line as each agent
returns (meeting, note path, candidate count, new ASR corrections). Do not narrate the
wait. The screenshot menu below is the one step that needs every agent back, because it
is a single numbered list.

### Screenshot selection

Agents propose screenshot candidates (Step 6) but never extract them — selection is the
user's, and a subagent can't ask them. Do this in the main context, after all agents
have returned.

**Skip entirely if no agent reported candidates.**

**If the user isn't present** — a batch run they kicked off and walked away from, or any
run where nobody's driving — do nothing here. The candidates are already written into
each note, and the user can select later (see "Selecting later" below). Never guess at
picks on their behalf; a wrong frame in a note is worse than no frame.

**If the user is present**, present ONE consolidated menu across all meetings, numbered
`1..N` end to end (not per-meeting), grouped by meeting:

```
Screenshot candidates — 2 meetings

Demo Support Call (1/12)
  1. [02:05] The user's permission page, read-only confirmed — establishes the premise
  2. [03:44] A field open for edit as that user — the defect
  3. [04:08] The record's Last Modified By showing that user — the proof

Onboarding call (7/16)
  4. [11:20] Old org's assignment layout — what they're migrating from

Which? (numbers, "all", or "none")
```

Recommend a lean subset if some candidates are redundant with the prose. Then, for the picks:

1. **Extract:**
   ```bash
   ~/.claude/skills/transcription/scripts/grab-frames.sh "<recording-dir>" --at <secs,secs> --out <scratch>/sel --prefix <slug>
   ```
   Pass seconds, converted from `[MM:SS]`.

2. **Verify each one.** Read the extracted frames. Speech runs ahead of the UI, so a
   frame can land on a loading spinner or a page mid-navigation. If one is transitional,
   re-grab a few seconds either side and keep the best. This is the only step that reads
   frames, and it's why selection is cheap: 4 images, not 40.

3. **Place them next to the note:**
   - Files → `<note's folder>/attachments/`, named `YYYY-MM-DD-<slug>-<MMSS>.jpg`. Create `attachments/` if needed.
   - Embed with a markdown image link (`![](attachments/<file>.jpg)`, or `![[<file>.jpg]]` in Obsidian).
   - **Put each frame inside the `## Summary` subsection it supports**, immediately after that section's prose, with an italic caption starting `*[MM:SS]`. Frames are evidence for a specific claim, not a gallery — never append them in a lump at the bottom.
   - Remove the `## Screenshot candidates` section once its frames are embedded.

4. **Report** what was added.

#### Selecting later

Unattended runs leave candidates sitting in the note, so this skill is also the entry
point when the user later asks to "add screenshots" for a meeting. There's no
transcription to redo — the candidates and their timestamps are already in the note's
`## Screenshot candidates` section, including the recording folder name.

Read that section, present the menu, then run the same extract → verify → place →
remove-the-section flow above. If the section is absent, the meeting either had no
screen share or predates this feature; say so rather than transcribing again.

### Summary

Report in a single response: all files created, action item counts, and any issues.

---

## Reference files

Load these on demand — none of them are needed to orchestrate a run.

| File | Contents | Read when |
| --- | --- | --- |
| [`references/meeting-agent.md`](references/meeting-agent.md) | Steps 1-10: the whole per-recording job, transcript to finished note | Never in the main context — each dispatched subagent reads it |
| [`references/asr-corrections.md`](references/asr-corrections.md) | Whisper misrecognition table, grouped by correct term, two-tier | A subagent reads it at Step 5; you read it to add a correction |
| [`references/transcript-internals.md`](references/transcript-internals.md) | How the JSON/renders/frame-grabs work and the ffmpeg traps | Changing the scripts, or debugging odd transcript output |
| [`references/youtube.md`](references/youtube.md) | The YouTube video/playlist path | The user gives you a YouTube URL |

## Adding a correction

New misrecognitions come back in subagent Step 10 reports. Add them to
`references/asr-corrections.md` **on the existing row for that term**, not as a new
row — the table is grouped by correct term so one name doesn't end up scattered across
six rows. Tier 2 is for real words that need sentence context; everything else is Tier 1.
