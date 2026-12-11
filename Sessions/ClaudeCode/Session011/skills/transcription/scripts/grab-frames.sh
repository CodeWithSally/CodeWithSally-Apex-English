#!/usr/bin/env bash
# Pull frames out of a Zoom recording's mp4 at given timestamps.
#
# Every Zoom recording dir carries a video*.mp4 next to the audio*.m4a we
# transcribe. For screen-share meetings those frames are the customer's org
# mid-problem -- the thing that's painful to reconstruct from a transcript.
#
# Usage:
#   grab-frames.sh <recording-dir> --at 300,612,904 --out DIR [--prefix SLUG]
#   grab-frames.sh <recording-dir> --probe --out DIR      # 3 frames for the screen-share gate
#
# --at takes seconds (map them from the [MM:SS] index that render-transcript.py
# emits). Frames land as <prefix>-<MMSS>.jpg, scaled to 1280 wide.
#
# Note the -pix_fmt: Zoom writes non-full-range YUV, which the mjpeg encoder
# rejects outright ("Error while opening encoder") unless forced to yuvj420p.
set -euo pipefail

REC=""
ATS=""
OUT=""
PREFIX="frame"
PROBE=0

while [[ $# -gt 0 ]]; do
	case "$1" in
	--at)
		ATS="$2"
		shift 2
		;;
	--out)
		OUT="$2"
		shift 2
		;;
	--prefix)
		PREFIX="$2"
		shift 2
		;;
	--probe)
		PROBE=1
		shift
		;;
	*)
		REC="$1"
		shift
		;;
	esac
done

if [[ -z "$REC" || -z "$OUT" ]]; then
	echo "Usage: grab-frames.sh <recording-dir> (--at S,S,S | --probe) --out DIR [--prefix SLUG]" >&2
	exit 1
fi

# A bare folder name resolves against ZOOM_DIR (default ~/Documents/Zoom).
if [[ ! -d "$REC" ]]; then
	ALT="${ZOOM_DIR:-$HOME/Documents/Zoom}/$(basename "$REC")"
	if [[ -d "$ALT" ]]; then
		REC="$ALT"
	else
		echo "recording dir not found: $(basename "$REC")" >&2
		exit 4
	fi
fi

VIDEO=$(find "$REC" -maxdepth 1 -name "video*.mp4" | head -1)
if [[ -z "$VIDEO" ]]; then
	echo "no video*.mp4 in $REC (audio-only recording -- skip screenshots)" >&2
	exit 3
fi

DUR=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$VIDEO" | cut -d. -f1)
mkdir -p "$OUT"

# --probe: sample across the meeting so the caller can eyeball whether anything
# was actually shared, rather than burning tokens on a gallery of faces. Probes
# render at 640 -- "screen share or faces?" is legible at a glance, and this gate
# runs on every meeting, so it stays ~4x cheaper than a full-size frame.
WIDTH=1280
if [[ $PROBE -eq 1 ]]; then
	ATS="$((DUR / 4)),$((DUR / 2)),$((DUR * 3 / 4))"
	PREFIX="probe"
	WIDTH=640
fi

IFS=',' read -ra STAMPS <<<"$ATS"
for T in "${STAMPS[@]}"; do
	T=$(echo "$T" | tr -d ' ')
	if [[ "$T" -ge "$DUR" ]]; then
		echo "  skip ${T}s -- past end of recording (${DUR}s)" >&2
		continue
	fi
	LABEL=$(printf "%02d%02d" $((T / 60)) $((T % 60)))
	DEST="$OUT/${PREFIX}-${LABEL}.jpg"
	# -ss before -i: seeks by keyframe, near-instant even on a 200MB file.
	ffmpeg -v error -ss "$T" -i "$VIDEO" -frames:v 1 \
		-vf "scale=${WIDTH}:-1" -pix_fmt yuvj420p -q:v 3 -y "$DEST"
	echo "  $(printf '%02d:%02d' $((T / 60)) $((T % 60))) -> $DEST"
done
