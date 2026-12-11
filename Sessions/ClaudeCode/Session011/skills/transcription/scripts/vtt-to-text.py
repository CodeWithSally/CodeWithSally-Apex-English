#!/usr/bin/env python3
"""Convert a VTT subtitle file to clean plain text.

Usage:
  python scripts/vtt-to-text.py input.vtt          # prints to stdout
  python scripts/vtt-to-text.py input.vtt out.txt  # writes to file
  cat input.vtt | python scripts/vtt-to-text.py -  # reads from stdin
"""

import re
import sys


def vtt_to_text(content: str) -> str:
    lines = content.splitlines()

    # Skip WEBVTT header block
    start = 0
    for i, line in enumerate(lines):
        if line.startswith("WEBVTT"):
            start = i + 1
            break

    cleaned = []
    for line in lines[start:]:
        line = line.strip()

        # Skip timestamp lines (e.g. "00:00:01.000 --> 00:00:03.500")
        if re.match(r"^\d{2}:\d{2}:\d{2}[\.,]\d{3}\s+-->\s+", line):
            continue

        # Skip cue identifiers (numeric or NOTE lines)
        if re.match(r"^\d+$", line) or line.startswith("NOTE") or line.startswith("STYLE"):
            continue

        # Strip inline timing codes: <00:00:00.000><c>word</c>
        line = re.sub(r"<\d{2}:\d{2}:\d{2}[\.,]\d{3}>", "", line)
        line = re.sub(r"</?c>", "", line)
        line = re.sub(r"<[^>]+>", "", line)  # any remaining tags
        line = line.strip()

        if line:
            cleaned.append(line)

    # Remove consecutive duplicate lines (common in auto-captions)
    deduped = []
    prev = None
    for line in cleaned:
        if line != prev:
            deduped.append(line)
            prev = line

    return "\n".join(deduped)


def main():
    if len(sys.argv) < 2 or sys.argv[1] in ("-h", "--help"):
        print(__doc__)
        sys.exit(0)

    src = sys.argv[1]
    dst = sys.argv[2] if len(sys.argv) > 2 else None

    if src == "-":
        content = sys.stdin.read()
    else:
        with open(src, "r", encoding="utf-8") as f:
            content = f.read()

    result = vtt_to_text(content)

    if dst:
        with open(dst, "w", encoding="utf-8") as f:
            f.write(result)
        print(f"Written to {dst}", file=sys.stderr)
    else:
        print(result)


if __name__ == "__main__":
    main()
