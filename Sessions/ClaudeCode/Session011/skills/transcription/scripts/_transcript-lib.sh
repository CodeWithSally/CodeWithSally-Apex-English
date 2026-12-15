#!/bin/bash
# Shared helpers for the transcription scripts. Source, don't execute.

# is_valid <file> <ext>
#
# True when <file> is a usable transcript. The server answers a bad request with
# HTTP 500 and the 21-byte body "Internal Server Error" -- non-empty, so a plain
# size check adopts that string as the transcript and fails confusingly later.
# See the long comment in transcribe.sh for the full history.
is_valid() {
	local f="$1" ext="${2:-txt}"
	[ -s "$f" ] || return 1
	if [ "$ext" = "json" ]; then
		python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); sys.exit(0 if d.get("segments") else 1)' \
			"$f" 2>/dev/null
	else
		# text/vtt/srt: the error body is one short line, a real transcript is not
		[ "$(wc -c <"$f")" -gt 200 ]
	fi
}
