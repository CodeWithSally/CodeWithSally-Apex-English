#!/usr/bin/env bash
# find-unprocessed.sh -- list Zoom recording folders that have no meeting note yet.
#
# Usage: find-unprocessed.sh [zoom-dir] [notes-dir]
#   zoom-dir   where Zoom saves local recordings (default: $ZOOM_DIR or ~/Documents/Zoom)
#   notes-dir  where meeting notes are written     (default: $NOTES_DIR or ~/notes/meetings)
#
# Output: one recording folder name per line, or nothing.
#
# Matching is on the DATE + START-TIME key only ("2026-07-09 (14.58)"), never on the
# title. Note titles get corrected after transcription (Zoom can't put a ":" in a folder
# name, and people fix typos), so an exact-filename comparison reports an already
# transcribed recording as new and transcribes it twice. Two recordings starting in the
# same minute would collide, which does not happen in practice.
#
# A folder holding a .no-speech marker is a silent recording (a no-show, a test call):
# it is never listed, so it doesn't come back on every run.
set -uo pipefail

ZOOM_DIR="${1:-${ZOOM_DIR:-$HOME/Documents/Zoom}}"
NOTES_DIR="${2:-${NOTES_DIR:-$HOME/notes/meetings}}"

[[ -d "$ZOOM_DIR" ]] || { echo "no recordings folder: $ZOOM_DIR" >&2; exit 3; }

# Collect the "YYYY-MM-DD (HH.MM)" key of every meeting note, in one pass.
declare -A NOTED=()
while IFS= read -r note; do
	base=$(basename "$note")
	if [[ "$base" =~ ^([0-9]{4}-[0-9]{2}-[0-9]{2}\ \([0-9]{2}\.[0-9]{2}\))\ -\  ]]; then
		NOTED["${BASH_REMATCH[1]}"]=1
	fi
done < <(find -L "$NOTES_DIR" -type f -name '*.md' 2>/dev/null)

while IFS= read -r name; do
	# Only folders named "YYYY-MM-DD HH.MM.SS <title>"
	[[ "$name" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}\ [0-9]{2}\.[0-9]{2}\.[0-9]{2}\  ]] || continue
	key="${name:0:10} (${name:11:5})" # YYYY-MM-DD (HH.MM)
	[[ -v NOTED["$key"] ]] || echo "$name"
done < <(find -L "$ZOOM_DIR" -mindepth 1 -maxdepth 1 -type d ! -exec test -e {}/.no-speech ';' -printf '%f\n' | sort)

exit 0
