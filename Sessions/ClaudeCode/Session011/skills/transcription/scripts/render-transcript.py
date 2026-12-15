#!/usr/bin/env python3
"""Render WhisperX JSON into the two views the transcription skill needs.

The ASR server computes segment- and word-level timings on every run (WhisperX
forced alignment; `diarize=true` implies it). Asking for `output=text` makes the
server throw that timing away before we see it, so we ask for `--words` (json)
and render locally instead:

  text   -> the transcript blockquote the meeting note has always carried
  index  -> [MM:SS] [SPEAKER_NN]: ... one line per segment, so a moment in the
            transcript maps to a seek offset in the recording's mp4

Word-level timings stay in the JSON for anything that needs them later (caption
sync), but segment granularity is what note-taking and frame-grabbing use.

Usage:
  render-transcript.py <json> --mode text  [--out FILE]
  render-transcript.py <json> --mode index [--out FILE]
"""
import argparse
import json
import sys


def load_segments(path):
    with open(path) as fh:
        data = json.load(fh)
    segs = data.get("segments")
    if not segs:
        sys.exit(f"error: no segments in {path} (failed transcription?)")
    return segs


def speaker_of(seg):
    """Segment-level speaker, falling back to the majority speaker of its words.

    Diarization rides along at both levels, but a segment can lack the key when
    the diarizer couldn't attribute the span; the words usually still carry it.
    Returns None when nothing is attributable -- callers omit the label entirely,
    which is what the server's own text renderer does (e.g. a leading "Thank you."
    before anyone is identified).
    """
    if seg.get("speaker"):
        return seg["speaker"]
    votes = {}
    for w in seg.get("words", []):
        if w.get("speaker"):
            votes[w["speaker"]] = votes.get(w["speaker"], 0) + 1
    return max(votes, key=votes.get) if votes else None


def mmss(seconds):
    total = int(seconds or 0)
    return f"{total // 60:02d}:{total % 60:02d}"


def render_text(segs):
    """Match the existing .txt shape exactly: [SPEAKER_NN]: text, one per line."""
    lines = []
    for s in segs:
        spk, text = speaker_of(s), s["text"].strip()
        lines.append(f"[{spk}]: {text}" if spk else text)
    return "\n".join(lines)


def render_index(segs):
    lines = []
    for s in segs:
        spk, text = speaker_of(s), s["text"].strip()
        label = f"[{spk}]: " if spk else ""
        lines.append(f"[{mmss(s.get('start'))}] {label}{text}")
    return "\n".join(lines)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("json_file")
    ap.add_argument("--mode", choices=["text", "index"], required=True)
    ap.add_argument("--out", help="write here instead of stdout")
    args = ap.parse_args()

    segs = load_segments(args.json_file)
    body = (render_text if args.mode == "text" else render_index)(segs) + "\n"

    if args.out:
        with open(args.out, "w") as fh:
            fh.write(body)
        print(f"{args.mode}: {len(segs)} segments -> {args.out}")
    else:
        sys.stdout.write(body)


if __name__ == "__main__":
    main()
