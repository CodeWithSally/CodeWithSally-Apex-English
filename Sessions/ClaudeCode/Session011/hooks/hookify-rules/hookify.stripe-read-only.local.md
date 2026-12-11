---
name: block-stripe-writes
enabled: true
event: bash
action: block
pattern: dashboard\.stripe\.com|\bstripe\s+(post|delete)\b|\bstripe\s+\w+\s+(create|update|delete|cancel|confirm|capture|refund|void|modify|approve|decline|close|finalize|mark_\w+|pay|send|verify|activate|deactivate|attach|detach|transfer|payout|archive|unarchive|accept|reject|release|reverse|fail|return|fund|expire|increment|submit|advance|issue|transition)\b
---

**Stripe write operation blocked.**

Stripe is read-only. This blocks Stripe CLI commands that modify data
(`stripe <resource> create|update|delete|...`), raw API writes (`stripe post`,
`stripe delete`), and browser automation to the Stripe dashboard.

**Allowed:** reads (`stripe payouts list`, `stripe customers retrieve`), a
local sync script, querying a local cache database, and **writing
files that merely mention Stripe** -- reports, skills, docs and comments are not
Stripe operations.

**If you need to modify Stripe data**, ask me to do it manually.

<!--
Scope, and why it is what it is (2026-07-17):

This rule was `event: all`, which hookify maps to the `content` field. `content`
only exists on Write/Edit, so the rule did the exact opposite of its name:

    stripe payouts create ................... allowed
    stripe refunds create ................... allowed
    open dashboard.stripe.com ............... allowed
    MCP Stripe write tool ................... allowed
    editing a doc that mentions Stripe ...... BLOCKED

It blocked prose about Stripe and permitted every write it claimed to stop.
`event: bash` binds the pattern to `command`, where CLI writes actually live,
and stops it reading file content at all.

Pattern notes:
  - Write verbs require a preceding resource (`stripe \w+ create`) and a
    trailing \b. The old pattern had a bare `pay` alternative with no boundary,
    so `stripe payouts list` -- a READ -- matched on "pay" and was blocked.
    The resource slot plus word boundaries keep reads working.
  - `stripe post` / `stripe delete` are the raw-API escape hatch, matched
    separately since they take a path rather than a resource word.
  - a script named `stripe-sync.sh` does not match: `\bstripe\s+` needs whitespace after the
    word and the hyphen blocks it, so a sync wrapper keeps working.
  - Scanning `command` means a bash heredoc or grep quoting a write command is
    also blocked. That is the accepted trade-off: file writes are the thing that
    needed freeing, and Edit/Write are now untouched.

Known gap: hookify cannot match MCP tools by name pattern -- _matches_tool()
does exact membership on `tool_matcher`, so `mcp__claude_ai_Stripe__*` is not
expressible, and MCP tool_input has no `command` field to scan. If you connect
the claude.ai Stripe connector, block its write tools with a permissions deny rule in
settings.json rather than here.
-->
