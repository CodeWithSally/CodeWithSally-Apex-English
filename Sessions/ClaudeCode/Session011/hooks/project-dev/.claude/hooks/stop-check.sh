#!/usr/bin/env bash
# Stop hook: slower checks on the force-app files this session edited (list written by post-edit-check.sh).
#   Apex (.cls/.trigger) -> code-analyzer PMD, Security + Critical/High rules. Blocks only when a file has
#                           more violations of a rule than apex-security-baseline.json records (a ratchet).
#   LWC bundle files     -> jest --findRelatedTests for each touched bundle.
# On problems: exit 2 once with details, so Claude fixes them. If Claude stops again while they remain
# (stop_hook_active), let it stop; the list is kept and the next turn end re-checks.
# On pass: clear the list; if Apex changed, remind the user that Apex tests did not run.
#
# Refresh the baseline (after deliberately accepting or fixing findings):
#   .claude/hooks/stop-check.sh --update-baseline

set -u
RULES="pmd:(Security,1,2)"
root="${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel 2>/dev/null)}"
cd "$root" || exit 0
baseline="$root/.claude/hooks/apex-security-baseline.json"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Run code-analyzer on the given files; print JSON {"<rel file>::<rule>": count} on stdout.
# Raw results are left in $tmp/ca.json.
analyze() {
   local args=()
   for f in "$@"; do args+=(--workspace "$f" --target "$f"); done
   sf code-analyzer run "${args[@]}" --rule-selector "$RULES" --output-file "$tmp/ca.json" >/dev/null 2>&1 || return 1
   [[ -f "$tmp/ca.json" ]] || return 1
   jq --arg r "$root/" '[.violations[] | select(.locations[0].file | test("\\.(cls|trigger)$"))
      | ((.locations[0].file | ltrimstr($r)) + "::" + .rule)] | group_by(.) | map({(.[0]): length}) | add // {}' "$tmp/ca.json"
}

if [[ "${1:-}" == "--update-baseline" ]]; then
   mapfile -t all < <(git ls-files 'force-app/**/*.cls' 'force-app/**/*.trigger')
   analyze "${all[@]}" | jq -S . >"$baseline" && echo "Wrote $(jq length "$baseline") entries to $baseline"
   exit 0
fi

input=$(cat)
sid=$(jq -r '.session_id // empty' <<<"$input")
active=$(jq -r '.stop_hook_active // false' <<<"$input")
list="${XDG_RUNTIME_DIR:-/tmp}/claude-dev-hooks/$sid.edits"
[[ -n "$sid" && -s "$list" ]] || exit 0

mapfile -t files < <(sort -u "$list" | while read -r f; do [[ -f "$f" ]] && echo "$f"; done)
apex=() bundles=()
for f in "${files[@]}"; do
   case "$f" in
      *.cls | *.trigger) apex+=("$f") ;;
      force-app/main/default/lwc/__tests__/*) ;;
      force-app/main/default/lwc/*/*)
         b=$(cut -d/ -f5 <<<"$f")
         [[ -f "force-app/main/default/lwc/$b/$b.js" ]] && bundles+=("force-app/main/default/lwc/$b/$b.js") ;;
   esac
done
mapfile -t bundles < <(printf '%s\n' "${bundles[@]}" | sed '/^$/d' | sort -u)

problems="" notes=""

if ((${#apex[@]})); then
   if counts=$(analyze "${apex[@]}"); then
      base="$baseline"
      [[ -f "$base" ]] || { base="$tmp/empty.json" && echo '{}' >"$base"; }
      over=$(jq -r --slurpfile b "$base" -n --argjson c "$counts" \
         '$c | to_entries[] | select(.value > ($b[0][.key] // 0)) | .key' 2>/dev/null)
      if [[ -n "$over" ]]; then
         detail=$(jq -r --arg r "$root/" --arg keys "$over" '($keys | split("\n")) as $k | .violations[]
            | ((.locations[0].file | ltrimstr($r)) + "::" + .rule) as $key | select($k | index($key))
            | "  \(.locations[0].file | ltrimstr($r)):\(.locations[0].startLine)  \(.rule) (sev \(.severity)): \(.message)"' "$tmp/ca.json")
         problems+="code-analyzer found new security or high-severity findings in Apex you changed:"$'\n'"$detail"$'\n'
         problems+="Fix them. If one is a deliberate, reviewed exception, say so to the user instead; the baseline is refreshed with .claude/hooks/stop-check.sh --update-baseline."$'\n\n'
      fi
   else
      notes+="code-analyzer did not run cleanly on the changed Apex; security checks were skipped. "
   fi
fi

if ((${#bundles[@]})); then
   if ! out=$(node_modules/.bin/jest --findRelatedTests "${bundles[@]}" --coverage=false --silent --ci --passWithNoTests 2>&1); then
      fails=$( { grep -E '^\s*FAIL' <<<"$out"; grep -E -A10 '^\s*●' <<<"$out"; grep -E '^Tests:' <<<"$out"; } | head -60)
      problems+="Jest tests related to the LWC bundles you changed are failing:"$'\n'"$fails"$'\n'
      problems+="Re-run with: npx jest --findRelatedTests ${bundles[*]}"$'\n'
   fi
fi

if [[ -n "$problems" ]]; then
   [[ "$active" == "true" ]] && exit 0
   printf 'stop-check: problems in files this session changed. Fix them before finishing.\n\n%s' "$problems" >&2
   exit 2
fi

rm -f "$list"
if ((${#apex[@]})); then
   notes+="Apex changed (${apex[*]}); the hook does not run Apex tests. Run them in a scratch org (sf apex run test --target-org <scratch-alias>)."
fi
[[ -n "$notes" ]] && jq -n --arg m "stop-check: $notes" '{systemMessage: $m}'
exit 0
