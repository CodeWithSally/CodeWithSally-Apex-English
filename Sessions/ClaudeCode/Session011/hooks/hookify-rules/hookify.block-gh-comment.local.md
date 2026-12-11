---
name: block-gh-comment
enabled: true
event: bash
action: block
pattern: (?:^\s*|[;&|\n]\s*|\$\(\s*|\bsudo\s+)gh\s+(?:(?:issue|pr)\s+comment\b|api\b[^;&|\n]*/(?:issues|pulls)/\d+/comments)
---

**GitHub comment blocked.** A comment on an issue or pull request notifies watchers and can't be taken back quietly. That needs my approval first.

**Do this instead:** put the comment on my clipboard (`wl-copy` on Linux, `pbcopy` on macOS) with the issue or PR number, so I can post it myself.

If I have already said "post it" for this exact comment in this turn, tell me the hook is blocking and ask me to post it myself. Don't work around it by other means. The rule lives in `~/.claude/policy/.claude/hookify.block-gh-comment.local.md`.
