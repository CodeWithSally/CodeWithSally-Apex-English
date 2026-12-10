#!/bin/bash
# PostToolUse hook (Edit|Write|MultiEdit): run this repo's own Code Analyzer
# rules (tag "Pronto" in code-analyzer.yml) on the file the agent just wrote.
# A Critical or High violation goes back to the agent (exit 2), so it fixes the
# file before it moves on. Moderate and lower are left to dx-code-analyzer-run.
set -uo pipefail

file=$(jq -r '.tool_input.file_path // empty')
case "$file" in
  */force-app/*.cls | */force-app/*.trigger | */force-app/*.xml) ;;
  *) exit 0 ;;
esac
[ -f "$file" ] || exit 0
cd "${CLAUDE_PROJECT_DIR:-.}" || exit 0

if out=$(sf code-analyzer run --rule-selector Pronto --target "$file" \
  --severity-threshold High --view table 2>&1); then
  exit 0
fi

# Show the violation rows. If there are none, the scan itself failed:
# say so instead of passing silently.
rows=$(printf '%s\n' "$out" | grep -E 'regex:|pmd:|eslint:' || true)
{
  echo "Code Analyzer found Critical or High violations in ${file#"$PWD"/}:"
  printf '%s\n' "${rows:-$(printf '%s\n' "$out" | tail -20)}"
  echo "Fix the code. Don't change or remove the rule in code-analyzer.yml."
} >&2
exit 2
