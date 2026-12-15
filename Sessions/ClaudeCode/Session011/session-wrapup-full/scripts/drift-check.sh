#!/usr/bin/env bash
# List uncommitted changes in the framework repos and mark each path as
# NEW or REPORTED (already named in one of the last N session notes), plus
# any open task file that mentions it. Read-only.
#
# Usage:  drift-check.sh [N]      (default N=10 session notes)
#
# Settings (environment):
#   AGENT_HUB        agent hub root (default ~/agent-hub)
#   FRAMEWORK_REPOS  space-separated repos to check (default ~/.dotfiles)
set -uo pipefail

N="${1:-10}"
HUB="${AGENT_HUB:-$HOME/agent-hub}"
read -r -a REPOS <<<"${FRAMEWORK_REPOS:-$HOME/.dotfiles}"
mapfile -t ARCHIVES < <(ls -t "$HUB"/sessions/*/*/*.md 2>/dev/null | head -n "$N")
mapfile -t TASKS < <(ls "$HUB"/tasks/*.md 2>/dev/null)

clean=1
for repo in "${REPOS[@]}"; do
  [ -d "$repo" ] || { echo "skip: $repo is not a directory"; continue; }
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    clean=0
    path="${line:3}"; path="${path##* -> }"; path="${path%\"}"; path="${path#\"}"
    # Notes may name a stow-managed dotfiles path with or without the stow prefix
    # (claude/.claude/skills/x vs skills/x).
    needles=("${path%/}")
    [[ "$path" == claude/.claude/* ]] && needles+=("${path#claude/.claude/}")
    needles[-1]="${needles[-1]%/}"

    seen=""
    for n in "${needles[@]}"; do
      [ "${#ARCHIVES[@]}" -gt 0 ] && seen="$(grep -l -F -- "$n" "${ARCHIVES[@]}" 2>/dev/null | tail -n1)"
      [ -n "$seen" ] && break
    done
    task=""
    [ "${#TASKS[@]}" -gt 0 ] && task="$(grep -l -i -F -- "${needles[-1]}" "${TASKS[@]}" 2>/dev/null | head -n1)"
    [ -n "$task" ] && task="$(basename "$task" .md)"

    if [ -n "$seen" ]; then tag="REPORTED"; note="first seen in $(basename "$seen")"; else tag="NEW"; note=""; fi
    [ -n "$task" ] && note="${note:+$note; }task: $task"
    printf '%-9s %s  %s%s\n' "$tag" "${line:0:2}" "$repo/$path" "${note:+  ($note)}"
  done < <(git -C "$repo" status --short)
done
[ "$clean" = 1 ] && echo "clean: no uncommitted changes in the framework repos"
exit 0
