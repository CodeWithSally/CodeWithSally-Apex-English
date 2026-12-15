#!/bin/bash
# Block until a transcription started by transcribe.sh has produced a valid
# transcript. This is the RECOVERY path for an agent that backgrounded
# transcribe.sh and needs to get back in sync without ending its turn.
#
# Usage: wait-for-transcript.sh <audio-file> [--timeout SECONDS]
#
# Exit 0 = valid transcript on disk (path printed).
# Exit 1 = timed out, or nothing was in flight, or the run failed.
#
# Why this exists: a subagent that ends its turn while a background Bash job
# runs does not get resumed by that job -- it stops, and the notification goes
# to its PARENT. The transcript survives, but the agent's context does not.
# Blocking here keeps the turn alive instead.
set -uo pipefail

# shellcheck source=_transcript-lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/_transcript-lib.sh"

AUDIO=""
TIMEOUT=1800

while [ $# -gt 0 ]; do
	case "$1" in
	--timeout)
		TIMEOUT="$2"
		shift 2
		;;
	*)
		AUDIO="$1"
		shift
		;;
	esac
done

if [ -z "$AUDIO" ]; then
	echo "Usage: wait-for-transcript.sh <audio-file> [--timeout SECONDS]" >&2
	exit 1
fi

# Mirrors transcribe.sh --words, the only mode the meeting pipeline uses.
OUTFILE="${AUDIO%.*}.json"
PART="${OUTFILE}.part"

# A run that never started looks identical to one that just finished failing.
# Give the .part file a grace window to appear before calling it "not in flight",
# so racing right behind a background launch doesn't false-negative.
GRACE=45
START=$(date +%s)

while :; do
	if is_valid "$OUTFILE" json; then
		echo "✓ Transcript ready: ${OUTFILE} ($(($(date +%s) - START))s waited, $(wc -c <"$OUTFILE") bytes)"
		exit 0
	fi

	ELAPSED=$(($(date +%s) - START))

	if [ ! -f "$PART" ] && [ "$ELAPSED" -gt "$GRACE" ]; then
		echo "✗ No transcription in flight for $(basename "$AUDIO") and no valid transcript." >&2
		echo "    Nothing is staging to ${PART##*/}. Run transcribe.sh in the FOREGROUND instead:" >&2
		echo "    ~/.claude/skills/transcription/scripts/transcribe.sh \"${AUDIO}\" --words" >&2
		exit 1
	fi

	if [ "$ELAPSED" -gt "$TIMEOUT" ]; then
		echo "✗ Timed out after ${ELAPSED}s waiting for ${OUTFILE}" >&2
		exit 1
	fi

	echo "  ... waiting for transcript (${ELAPSED}s elapsed)"
	sleep 15
done
