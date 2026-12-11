#!/usr/bin/env bash
# PostToolUse hook (Edit|Write|MultiEdit): fast per-file checks on the file just edited.
#   LWC .js      -> eslint --quiet (errors only; the repo tolerates existing warnings)
#   .cls/.trigger/.js/.html under force-app -> prettier --check
# Silent on pass. On failure prints to stderr and exits 2 so Claude sees it and fixes it.
# Slow checks (code-analyzer PMD, jest) belong in the Stop hook, not here.

set -u
input=$(cat)
file=$(jq -r '.tool_input.file_path // empty' <<<"$input")
[[ -z "$file" || ! -f "$file" ]] && exit 0

root="${CLAUDE_PROJECT_DIR:-$(git -C "$(dirname "$file")" rev-parse --show-toplevel 2>/dev/null)}"
[[ -z "$root" ]] && exit 0
rel="${file#"$root"/}"
[[ "$rel" != force-app/* ]] && exit 0

cd "$root" || exit 0

# Record the edit so the Stop hook (stop-check.sh) knows what this session touched.
sid=$(jq -r '.session_id // empty' <<<"$input")
if [[ -n "$sid" ]]; then
   state="${XDG_RUNTIME_DIR:-/tmp}/claude-dev-hooks"
   mkdir -p "$state" && printf '%s\n' "$rel" >>"$state/$sid.edits"
fi

bin="$root/node_modules/.bin"
[[ -x "$bin/prettier" ]] || exit 0

errors=""

case "$rel" in
   *.cls | *.trigger | *.js | *.html)
      if ! "$bin/prettier" --check "$rel" >/dev/null 2>&1; then
         errors+="prettier: $rel is not formatted to the repo's .prettierrc. Fix: run \`npx prettier --write $rel\`."$'\n'
      fi
      ;;
esac

if [[ "$rel" == force-app/main/default/lwc/*.js && -x "$bin/eslint" ]]; then
   if ! out=$("$bin/eslint" --quiet --no-color "$rel" 2>&1); then
      errors+="eslint errors in $rel:"$'\n'"$out"$'\n'
   fi
fi

if [[ -n "$errors" ]]; then
   printf 'post-edit-check found problems in the file you just edited. Fix them before moving on.\n%s' "$errors" >&2
   exit 2
fi
exit 0
