#!/usr/bin/env bash
# Save a session summary as its own note in the agent hub (one note per Claude
# Code session), with frontmatter that list_sessions.py reports on. Work and
# personal sessions share the folder; the account field tells them apart.
#
# Note path: $AGENT_HUB/sessions/YYYY/YYYY-MM/YYYY-MM-DD-<first 8 of session id>.md
# The session id comes from $CLAUDE_CODE_SESSION_ID (set inside Claude Code's
# Bash tool; it matches the transcript file under ~/.claude/projects/). When it
# is unset the script falls back to the current HHMMSS.
#
# A second wrapup in the same session lands in the same note, appended below a
# --- separator. Create is noclobber and everything else appends, so this script
# never truncates or rewrites an existing note.
#
# Usage:  save-archive.sh <summary-file> --summary "one line" \
#             [--projects a,b] [--cases 1234,5678] [--repos dotfiles] \
#             [--drift N] [--path hub-relative-path]
set -uo pipefail
HUB="${AGENT_HUB:-$HOME/agent-hub}"

summary_file="${1:?usage: save-archive.sh <summary-file> --summary \"...\" [--projects ..] [--cases ..] [--repos ..] [--drift N]}"
shift
[ -s "$summary_file" ] || { echo "summary file missing or empty: $summary_file" >&2; exit 2; }

one_line=""; projects=""; cases=""; repos=""; drift="0"; rel=""
while [ $# -gt 0 ]; do
  case "$1" in
    --summary)  one_line="$2"; shift 2 ;;
    --projects) projects="$2"; shift 2 ;;
    --cases)    cases="$2"; shift 2 ;;
    --repos)    repos="$2"; shift 2 ;;
    --drift)    drift="$2"; shift 2 ;;
    --path)     rel="$2"; shift 2 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done
[ -n "$one_line" ] || { echo "--summary \"one line\" is required (it is the row text in list_sessions.py)" >&2; exit 2; }

today="$(date +%F)"
now="$(date +%H:%M)"
sid="${CLAUDE_CODE_SESSION_ID:-}"
# Which claude.ai account ran the session: a second (work) account can set
# CLAUDE_CONFIG_DIR to ~/.claude-team; the default account leaves it unset.
case "${CLAUDE_CONFIG_DIR:-}" in */.claude-team) account=team ;; *) account=personal ;; esac
if [ -n "$sid" ]; then short="${sid:0:8}"; else short="$(date +%H%M%S)"; sid="unknown"; fi
[ -n "$rel" ] || rel="sessions/${today:0:4}/${today:0:7}/${today}-${short}.md"
abs="$HUB/$rel"

# Comma list -> YAML flow list of quoted strings.
yaml_list() {
  local IFS=',' out="" item
  for item in $1; do
    item="$(sed -E 's/^[[:space:]]+|[[:space:]]+$//g' <<<"$item")"
    [ -n "$item" ] || continue
    out="${out:+$out, }\"${item//\"/\\\"}\""
  done
  printf '[%s]' "$out"
}

mkdir -p "$(dirname "$abs")"
body="$(cat "$summary_file")"

append() { printf '\n---\n\n## Wrapup %s\n\n%s\n' "$now" "$body" >> "$abs"; }

if [ -f "$abs" ]; then
  mode=append
  append
else
  fm="---
title: \"Session $today $short\"
date: $today
time: \"$now\"
session-id: $sid
account: $account
cwd: \"$PWD\"
summary: \"${one_line//\"/\\\"}\"
projects: $(yaml_list "$projects")
cases: $(yaml_list "$cases")
repos: $(yaml_list "$repos")
drift: $drift
---

$body"
  mode=create
  # noclobber: if the file appeared in the meantime, the create fails and we
  # fall through to append.
  if ! ( set -o noclobber; printf '%s\n' "$fm" > "$abs" ) 2>/dev/null; then
    mode=append
    append
  fi
fi

# Verify: the summary's last non-empty line must be the file's last non-empty line.
want="$(grep -v '^[[:space:]]*$' <<<"$body" | tail -n1)"
got="$(grep -v '^[[:space:]]*$' "$abs" 2>/dev/null | tail -n1)"
[ "$got" = "$want" ] && { echo "saved ($mode): $abs"; exit 0; }
echo "VERIFY FAILED ($mode): $abs does not end with the summary." >&2
echo "Do not overwrite the file. Re-run, or append by hand with >>." >&2
exit 1
