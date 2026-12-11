---
name: block-buffer-edit
enabled: true
event: all
action: block
tool_matcher: mcp__claude_ai_Buffer__edit_post|mcp__claude_ai_Buffer__delete_post
conditions:
  - field: postId
    operator: regex_match
    pattern: .
---

**Buffer post blocked.** Creating, editing or deleting a Buffer post can publish to (or remove from) a public social channel, and a published post can't be unsent. That needs my approval first.

**Do this instead:** show me the post text, channel and timing (clipboard for the text), or save it as a Buffer idea with `create_idea`, which never publishes.

If I have already approved this exact post in this turn, tell me the hook is blocking and ask me to queue it myself. Don't work around it by other means (the buffer CLI, curl, another tool). The rule lives in `~/.claude/policy/.claude/hookify.block-buffer-edit.local.md`.
