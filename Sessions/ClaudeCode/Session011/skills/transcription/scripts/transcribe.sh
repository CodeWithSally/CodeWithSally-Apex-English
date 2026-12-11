#!/bin/bash
# Transcribe audio using a self-hosted Whisper ASR server (WhisperX, e.g. the
# onerahmet/openai-whisper-asr-webservice container). Set WHISPER_URL to its base URL.
#
# Usage: transcribe.sh <audio-file> [json|text|vtt|srt] [--words] [--force]
#
# Writes <audio-basename>.<ext> next to the audio file. Exits non-zero and
# leaves no output file if the server errors -- see "Why the validation" below.
set -uo pipefail

SERVER="${WHISPER_URL:-${WHISPER_SERVER:-}}"
if [ -z "$SERVER" ]; then
	echo "error: set WHISPER_URL to your Whisper ASR server (e.g. http://localhost:9000)" >&2
	exit 1
fi
OUTPUT="text"
AUDIO=""
FORCE=0

for arg in "$@"; do
	case "$arg" in
	--words)
		# Word-level timestamps require the json output (WhisperX forced-alignment
		# populates a `words` array per segment; text/vtt/srt don't carry it).
		OUTPUT="json"
		;;
	--force)
		FORCE=1
		;;
	json | text | vtt | srt)
		OUTPUT="$arg"
		;;
	*)
		AUDIO="$arg"
		;;
	esac
done

if [ -z "$AUDIO" ]; then
	echo "Usage: transcribe.sh <audio-file> [format] [--words] [--force]"
	echo "Formats: json, text, vtt, srt (default: text)"
	echo "  --words   request word-level timestamps (implies json output)"
	echo "  --force   re-transcribe even if a valid transcript already exists"
	exit 1
fi

if [ ! -f "$AUDIO" ]; then
	echo "error: no such audio file: $AUDIO" >&2
	exit 1
fi

EXT="txt"
case "$OUTPUT" in
json) EXT="json" ;;
vtt) EXT="vtt" ;;
srt) EXT="srt" ;;
esac
OUTFILE="${AUDIO%.*}.${EXT}"

# ---------------------------------------------------------------------------
# Why the validation below exists
#
# The server answers a bad request with HTTP 500 and the 21-byte body
# "Internal Server Error". The old version of this script piped curl straight
# into $OUTFILE, printed "transcription saved", and exited 0 -- so that string
# became the transcript. It is non-empty, so a caller checking `ls -l` for a
# zero-byte file reuses it forever, and render-transcript.py only fails later
# with a confusing "no segments". Worse, the poisoned file sits in the recording
# dir and gets backed up along with it.
#
# So: stage to .part, verify HTTP status AND payload shape, and only then move
# it into place. A failed run leaves any previously-good transcript untouched.
# ---------------------------------------------------------------------------

# is_valid() lives in _transcript-lib.sh so wait-for-transcript.sh applies the
# identical "is this actually a transcript" rule.
# shellcheck source=_transcript-lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/_transcript-lib.sh"

if [ "$FORCE" -eq 0 ] && is_valid "$OUTFILE" "$EXT"; then
	echo "✓ Transcript already exists and is valid: ${OUTFILE} (--force to redo)"
	exit 0
fi

PART="${OUTFILE}.part"
rm -f "$PART" "${PART}.status" "${PART}.err"

echo "Transcribing $(basename "$AUDIO") (format=${OUTPUT}) via ${SERVER}..."

curl -sS --max-time 3600 -X POST \
	"${SERVER}/asr?task=transcribe&output=${OUTPUT}&diarize=true&language=en" \
	-H "Content-Type: multipart/form-data" \
	-F "audio_file=@${AUDIO}" \
	-o "$PART" -w '%{http_code}' >"${PART}.status" 2>"${PART}.err" &
PID=$!

# Progress: a spinner is only useful on a terminal. Under the Bash tool it would
# emit thousands of \r frames into the transcript, so print one elapsed line
# every 15s instead -- visible progress without flooding context.
START=$(date +%s)
if [ -t 1 ]; then
	SPIN='⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏'
	while kill -0 "$PID" 2>/dev/null; do
		for ((i = 0; i < ${#SPIN}; i++)); do
			printf "\r  ${SPIN:$i:1} Processing... ($(($(date +%s) - START))s)"
			sleep 0.1
			kill -0 "$PID" 2>/dev/null || break
		done
	done
	printf "\r"
else
	while kill -0 "$PID" 2>/dev/null; do
		sleep 15
		kill -0 "$PID" 2>/dev/null && echo "  ... still transcribing ($(($(date +%s) - START))s elapsed)"
	done
fi

wait "$PID"
CURL_RC=$?
STATUS=$(cat "${PART}.status" 2>/dev/null)
ELAPSED=$(($(date +%s) - START))

fail() {
	echo "✗ Transcription FAILED after ${ELAPSED}s: $1" >&2
	[ -s "${PART}.err" ] && sed 's/^/    /' "${PART}.err" >&2
	[ -s "$PART" ] && echo "    server said: $(head -c 200 "$PART")" >&2
	rm -f "$PART" "${PART}.status" "${PART}.err"
	exit 1
}

[ "$CURL_RC" -ne 0 ] && fail "curl exit ${CURL_RC} (server unreachable or timed out)"
[ "$STATUS" != "200" ] && fail "HTTP ${STATUS} from ${SERVER}"
is_valid "$PART" "$EXT" || fail "response was not a usable ${EXT} transcript"

mv "$PART" "$OUTFILE"
rm -f "${PART}.status" "${PART}.err"
echo "✓ Transcription saved to ${OUTFILE} (${ELAPSED}s, $(wc -c <"$OUTFILE") bytes)"
