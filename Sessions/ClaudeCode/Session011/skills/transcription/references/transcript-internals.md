# Transcript JSON, renders, and frame grabs

Background on how `transcribe.sh`, `render-transcript.py`, and `grab-frames.sh` behave
and why. Read when changing them or debugging odd output; day-to-day usage is in
[`meeting-agent.md`](meeting-agent.md) Steps 4 and 6.

`transcribe.sh <audio-file> --words` requests JSON instead of plain text. The Whisper
server runs WhisperX (that's what `diarize=true` requires), which forced-aligns every
word and returns, per segment: `start`, `end`, `text`, `speaker`, and a `words` array
with per-word `start`/`end`/`score`/`speaker`. Output extension matches the format (`.json`).

Asking for `output=text` doesn't save any work — the server computes the timings either
way and discards them on the way out. `render-transcript.py --mode text` reproduces the
server's own text output, so JSON is a strict superset.

`render-transcript.py` turns the JSON into the two views anything downstream should read:

| Mode | Output | Used by |
|---|---|---|
| `text` | `[SPEAKER_NN]: ...` per segment | the note's Transcript blockquote |
| `index` | the same, prefixed `[MM:SS]` | screenshot candidate selection (Step 6) |

Both are ~16KB for a 15-minute meeting; the raw JSON is ~400KB. Read the renders, not the JSON.

A segment can have `speaker: null` when the diarizer can't attribute it. The renderer
falls back to the majority speaker of the segment's words, and omits the label when
there is none; it does not invent `SPEAKER_??`.

## Validation, and the blocking waiter

`is_valid()` lives in `_transcript-lib.sh`, sourced by both `transcribe.sh` and
`wait-for-transcript.sh` so one rule decides what counts as a transcript. It exists
because the server answers a bad request with HTTP 500 and the 21-byte body
`Internal Server Error` — non-empty, so a size check adopts that string as the
transcript and only fails later, confusingly, in `render-transcript.py`.

`wait-for-transcript.sh <audio-file>` blocks until a valid `.json` appears, printing an
elapsed line every 15s. It's the recovery path for a subagent that backgrounded
`transcribe.sh`: a subagent that ends its turn while a background Bash job runs is not
resumed by that job — it stops, and the notification goes to its *parent*, which has
none of its context. Blocking keeps the turn alive.

It tells "still working" from "nothing is happening" by the `.part` staging file
`transcribe.sh` writes: no `.part` and no valid output after a 45s grace window means no
run is in flight, so it exits 1 with the foreground command to run instead.

## Screenshots from recordings

Each Zoom recording folder holds a `video*.mp4` next to the audio. For screen-share calls
these frames show exactly what was on screen. `grab-frames.sh` pulls them:

```bash
grab-frames.sh <recording-dir> --probe --out DIR            # 3 frames @640 — is this even a screen share?
grab-frames.sh <recording-dir> --at 125,224 --out DIR       # frames @1280 at those seconds
```

Exit 3 = no mp4 (audio-only). Exit 4 = recording folder not found (a bare name resolves
against `ZOOM_DIR`).

No vision API is involved: the agent that read the transcript understands what matters
in the frame better than a generic captioner would, and Claude reads images directly.

Two ffmpeg notes, both learned the hard way: Zoom writes non-full-range YUV, which the
mjpeg encoder rejects outright unless forced to `-pix_fmt yuvj420p`; and slicing a Zoom
`.m4a` with `-c copy` yields a file the ASR server 500s on — re-encode (`-ac 1 -ar 16000`
to wav) if you need a clip.
