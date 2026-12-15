# Meeting-agent procedure

Read by each per-recording subagent dispatched from `SKILL.md`. It is the whole job for
one Zoom recording: transcript to finished meeting note. Never move, copy, or delete the
recording. It lives here rather than inline in `SKILL.md` because the orchestrator never
executes it — only subagents do — and pasting it into the main context on every run is
pure cost.

Execute all steps immediately and autonomously — do not ask for approval, do not enter
plan mode. Complete end-to-end and return your Step 10 report.

## Inputs

The dispatch message supplies these; `{PLACEHOLDERS}` below refer to them.

| Value | Notes |
| --- | --- |
| `{RECORDING_DIR}` | Full path to the recording folder, e.g. `~/Documents/Zoom/2026-01-12 09.00.00 Demo Support Call` |
| `{RECORDING_TITLE}` | Everything after the timestamp. |
| `{DATE}` | Today's date, YYYY-MM-DD. |
| `{NOTES_DIR}` | Where the note goes. |

Scripts are in `~/.claude/skills/transcription/scripts/`; run them from any directory.

## Step 1: Parse meeting metadata

Extract from the recording folder name (format: `YYYY-MM-DD HH.MM.SS Meeting Title`):
- Date: YYYY-MM-DD
- Time: HH.MM (drop seconds)
- Title: everything after the timestamp

## Step 2: Locate the audio file

Glob for `*.m4a` files in the recording folder. If exactly one exists, use it. If zero
exist, report "no audio file found in {RECORDING_DIR}" and stop. If multiple exist, use
the largest one.

## Step 3: Check Zoom for cloud assets (if the Zoom connector is available)

Zoom's own AI summaries are often noticeably cleaner than Whisper alone — proper speaker
names, fewer ASR artifacts, well-structured topic sections, explicit action items per
owner. Check before relying solely on local Whisper output.

1. Convert the local meeting time to a UTC search window: one hour before to two hours
   after the meeting start.
2. Search the Zoom connector for meetings in that window. Try a salient word from the
   title first (host or invitee's name); if no results, retry without it. Match on
   attendee email or topic.
3. If a match is found, note its meeting UUID, meeting number and attendee list (name +
   email), and whether a summary and a cloud transcript exist and you have permission.
   The attendee list is the **invite** list, not a participation record. The host is
   usually reported separately.
4. If there's a summary, fetch it. If there's a cloud transcript, fetch it too.
5. You'll use:
   - **Zoom AI summary** → spine of the Quick Recap, Summary topic sections, and Next Steps. Authoritative for speaker names and action owners.
   - **Zoom cloud transcript** (when present) → reference for resolving Whisper-misheard names/terms.
   - **Zoom attendees** → the Email column in Step 8.
   - **Local Whisper transcript** (always produced — Step 4) → the verbatim Transcript blockquote.

If there's no match (local-only recording, no permission, no connector), proceed with
Whisper alone. Note it in your report.

**Optional: calendar cross-check.** If a calendar connector is available (Outlook,
Google Calendar), search the same window and match the event **by start time, not
subject** — a booking-tool title like `Jane Doe_ 30 Minute Meeting` is often a different
subject on the calendar. Keep the event's link (frontmatter `calendar-event`) and use its
attendees as a cross-check on Zoom's. If nothing matches, skip silently.

## Step 4: Transcribe (or reuse existing transcript)

Always transcribe with `--words`, which requests `json` instead of `text`. The server
computes segment and word timings on every run regardless (WhisperX forced alignment;
`diarize=true` implies it) — asking for `text` just throws the timing away. The JSON is a
superset, and it lets us map a moment in the transcript to a seek offset in the
recording's mp4 (Step 6).

The transcript file is the audio filename with a `.json` extension (e.g., audio123.m4a → audio123.json).

Just run it — the script is idempotent and self-validating:

```bash
~/.claude/skills/transcription/scripts/transcribe.sh "<audio-file-path>" --words
```

- **Exit 0** = a valid transcript is at `<audio>.json`, either freshly made or already there (the script says which).
- **Exit non-zero** = no transcript, and any previously-good one is untouched. Report the error and stop. Do not retry blindly and do not proceed to Step 5.
- The script refuses to write a broken transcript: it checks the HTTP status and that the payload actually parses with segments. A failed request answers HTTP 500 with the body `Internal Server Error`, which is *non-empty*, so a "reuse any non-empty file" rule would adopt that string as the transcript.
- Run it as a FOREGROUND Bash call with a long timeout (600000 ms) and wait — it may take several minutes (~2 min for a 15-min recording), and it prints an elapsed line every 15s. Do NOT background it and do NOT end your turn while it runs. If the Bash call itself times out, re-run the same command.
- **Why the foreground rule is absolute:** you are a subagent. If you end your turn while a background Bash job runs, that job does *not* resume you when it finishes — you stop, and the completion notification goes to your parent, who has none of your context.
- **If you already backgrounded it** — don't end your turn to wait, and don't start a second transcription on top of it. Recover with one blocking foreground call:
  ```bash
  ~/.claude/skills/transcription/scripts/wait-for-transcript.sh "<audio-file-path>"
  ```
  Exit 0 = valid transcript on disk, carry on. Exit 1 = nothing was in flight (or it failed); it prints the foreground command to run instead.

Do NOT probe the Whisper server before running the script. The orchestrator already
checked; the script reports precisely what went wrong if it's down.

**Never read the raw JSON** — it's ~400KB for a 15-minute meeting. Render the two views
you need instead:

```bash
~/.claude/skills/transcription/scripts/render-transcript.py <json> --mode text  --out <scratch>/<slug>-transcript.txt
~/.claude/skills/transcription/scripts/render-transcript.py <json> --mode index --out <scratch>/<slug>-index.txt
```

`<slug>` MUST be unique to this recording (derive it from the folder name, e.g.
`2026-07-20-15.29`). **Never** use bare `transcript.txt` / `index.txt`: parallel
subagents share one scratchpad, so unnamespaced files clobber each other and a wrong
transcript can reach the note.

- `<slug>-transcript.txt` — `[SPEAKER_NN]: text`, one line per segment. This becomes the Transcript blockquote.
- `<slug>-index.txt` — the same lines prefixed `[MM:SS]`. Used only by Step 6.

## Step 5: Read and analyze the transcript

Read the rendered `<slug>-transcript.txt` (never the raw JSON), then:

1. Map `[SPEAKER_NN]` labels to real names. If a Zoom AI summary or cloud transcript was
   retrieved, use those as the authoritative source for names and speaker order; fall
   back to context clues otherwise. Speaker order varies — don't assume the user is
   always Speaker 0.
2. Build the attendee list: name, speaker label, email, attended, role/company. See the
   Attendees rules in Step 8.
3. **Determine whether the user was on the call** from the transcript (they speak, or
   someone addresses them), not from the invite list. Being host or invitee doesn't prove
   they showed up.
4. Apply transcription corrections from [`asr-corrections.md`](asr-corrections.md) —
   **read it now**. Tier 1 entries are safe literal replacements; Tier 2 entries are real
   words that must only be replaced when the surrounding sentence matches the stated
   context. If you notice a misrecognition that isn't in the table, report it in Step 10
   rather than editing the table yourself.
5. Identify topics discussed, decisions made, action items (with owner and deadline).
   **When a Zoom AI summary is available, use its topic structure and action items as the
   spine.** Verify each item against the Whisper transcript, then add anything the
   summary missed (pre-meeting chatter, late-call asks and side topics that summarizers skip).

## Step 6: Propose screenshot candidates

**Skip this step** if the recording has no `video*.mp4`.

For screen-share meetings the video frames are the thing that's painful to reconstruct
from prose later: a permission table, an error, a record's state. This step *proposes*;
it never embeds. The user selects back in the main context ("Screenshot selection" in
`SKILL.md`), because a subagent can't ask them.

**1. Gate on whether anything was actually shared.** Most meetings are gallery-view faces:

```bash
~/.claude/skills/transcription/scripts/grab-frames.sh "{RECORDING_DIR}" --probe --out <scratch>/probe
```

Read the three 640px probe frames. If they're webcam faces, a waiting room, or a static
slide, **stop this step** and note "no screen share" in your report. Exit code 3 means
audio-only — also stop.

**2. Pick candidates from `<slug>-index.txt` alone.** Do not read frames to choose them.
Look for where someone is *showing* something: "let me show you", "you can see here",
"if I click", "it says", a walkthrough of config, an error, a record's state. Skip
greetings, scheduling, and pure discussion.

Propose **4-8 candidates**, each with its `[MM:SS]`, what's on screen, and why it
matters. Fewer is better.

**Timing nuance:** speech runs 1-3 seconds ahead of the UI. For a page that's *loading
or settling*, aim a few seconds late. For an *in-the-act* moment ("click save, it lets me
do it"), take it as spoken. When unsure, prefer as-spoken.

Write the candidates into the note (Step 8) and your report. Do not extract them.

## Step 7: Determine output location

If a note for this recording (same `YYYY-MM-DD (HH.MM)` prefix) already exists in
`{NOTES_DIR}`, report "already processed: <path>" and stop.

Otherwise write to `{NOTES_DIR}/YYYY/YYYY-MM/` (create the folders if needed). (Adapt
this: route by title, e.g. marketing meetings to a marketing folder, one-on-one reviews
to a people folder.)

## Step 8: Write the meeting notes file

Filename: `YYYY-MM-DD (HH.MM) - {RECORDING_TITLE}.md`

```markdown
---
title: {Meeting Title}
date: YYYY-MM-DD HH:MM
meeting: true
attended: true
zoom-meeting-id: 12345678901
calendar-event: https://...
---

## Attendees

| Name | Speaker | Email | Attended | Role / Company |
| ---- | ------- | ----- | -------- | -------------- |
| Me | Speaker 0 | me@example.com | ✅ | My Company (organizer) |
| Jane Doe | Speaker 1 | jane@customer.example | ✅ | Customer |
| Sam Lee | | sam@example.com | ❌ | My Company |

## Quick recap

2-4 sentence overview.

## Next steps

- [ ] Me to do thing 📅 YYYY-MM-DD
- [ ] Jane to do thing 📅 YYYY-MM-DD

## Summary

### Topic Heading

Substantive paragraph (not bullets). Capture specific details, numbers, decisions.

## Screenshot candidates

<!-- pending selection — see Screenshot selection in SKILL.md -->
Recording: `2026-01-12 09.00.00 Demo Support Call`

1. `[02:05]` User Access Summary — read-only on the object — establishes the premise
2. `[03:44]` Forecast cell open for edit as that user — the defect itself

---

## Transcript

> Full transcript with [SPEAKER_NN] replaced by identified names.
> Preserve original line-by-line format as a blockquote.
```

Formatting rules:
- **Screenshot candidates section:** include it only if Step 6 produced candidates. It's a holding pen so an unattended run leaves the picks recoverable; it's replaced by the embedded frames on selection. Omit the section entirely when there are none.
- If the user was not on the call, set `attended: false` and add a line right after the frontmatter: `> Not on this call — notes are based on the recording only.`
- Every action item is a `- [ ]` checkbox, whoever owns it, starting with the owner's first name ("Jane to...").
- Every action item gets a due date: ` 📅 YYYY-MM-DD`. Infer from context ("today" → meeting date, "next week" → next Monday). Default to meeting date + 7 days.
- Transcript section is mandatory — always include the full blockquote.
- **Attendees = everyone on the invite, plus anyone who turned up.** Build it from the organizer/host (usually reported separately from the attendee list, so add them explicitly), the invite list, and any identified speaker not on the invite.
- **Attended column:** ✅ if they spoke or are otherwise evidenced as present. ❌ if invited with no sign of them. ❓ if genuinely unclear. Being on an invite is not evidence of attending.
- **Speaker column:** empty for anyone who didn't attend or never spoke.
- **Email column:** from the Zoom attendees (or the calendar event). Leave it empty when you can't resolve one — never guess an address from a name.
- If an expected participant missed the call and it matters, say so in the Quick recap.
- Include `zoom-meeting-id` / `calendar-event` only when actually resolved. Never write an empty or placeholder value.

## Step 9: Optional follow-ups (adapt this)

My version does three more things here, each tied to my own setup and left out:
linking people and company names to existing notes, turning every Next-steps checkbox
into a tracked task record, and, when the note mentions a support case number, proposing
Salesforce Tasks to close or create on that case (with my confirmation in the main
context). Add your own here.

## Step 10: Report completion

Return a brief report with:
- Full path to the notes file created
- Whether a Zoom AI summary was found and used (and whether a cloud transcript was available)
- Number of summary sections and action items
- Any unidentified speakers still labeled [SPEAKER_NN]
- Any attendee whose email couldn't be resolved, and any invitee who appears not to have attended
- Any new ASR errors noticed that should be added to the corrections table
- **Screenshot candidates** — one of: "no screen share", "no video / audio-only", or the candidate list as `[MM:SS] | what's on screen | why it matters`, plus the recording folder and note path so the main context can extract without re-deriving anything.
