---
name: block-teams-send
enabled: true
event: all
action: block
tool_matcher: mcp__claude_ai_Microsoft_365__teams_send_channel_message|mcp__claude_ai_Microsoft_365__teams_send_chat_message|mcp__claude_ai_Microsoft_365__teams_reply_channel_message
conditions:
  - field: body
    operator: regex_match
    pattern: .
---

**Teams message blocked.** Posting to Teams (a channel post, a chat message or a channel reply) is outward-facing and needs my approval first.

**Do this instead:** put the message on my clipboard (`wl-copy` on Linux, `pbcopy` on macOS) and tell me which chat or channel it's for, so I can post it myself.

If I have already said "send it" for this exact message in this turn, tell me the hook is blocking and ask me to post it myself. Don't work around it by other means (Bash, curl, another tool). The rule lives in `~/.claude/policy/.claude/hookify.block-teams-send.local.md`.
