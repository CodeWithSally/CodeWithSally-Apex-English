# Hookify rules, applied in every session

These are my 22 [hookify](https://github.com/anthropics/claude-plugins-public/tree/main/plugins/hookify) rule files: 21 switched on, plus one I keep switched off. They're cleaned copies of the files I actually run. Personal names, paths and skill names are taken out, and the logic is unchanged.

## The problem: hookify only reads one folder

Hookify reads `.claude/hookify.*.local.md` relative to the folder the session started in. A rule you write with `/hookify` in one project does nothing in any other project. My rules are about me, not about a project ("never send email", "never rewrite git history"), so I want all of them in every session.

## The fix: one folder and a small wrapper

```
~/.claude/policy/            <- a symlink into my dotfiles repo, so the rules are versioned and backed up
  .claude/
    hookify.block-email-send.local.md
    hookify.block-git-history-rewrite.local.md
    ...
~/.claude/hooks/policy-guard.py   <- a global PreToolUse hook (see ../global/)
```

1. Claude calls a command or a connector (`Bash` or any `mcp__*` tool).
2. The global PreToolUse hook runs `policy-guard.py`.
3. `policy-guard.py` runs hookify's own engine (`hooks/pretooluse.py` from the installed plugin) with `~/.claude/policy` as its working directory, so hookify finds the rules there.
4. If a rule blocks, the wrapper copies hookify's message into `permissionDecisionReason`. Hookify on its own only fills in `systemMessage`, which Claude never sees, so without the wrapper Claude only gets a bare "Blocked by hook".
5. **It fails open.** If hookify isn't installed or errors, the call goes ahead and you see a `[policy-guard]` notice. A broken guard shouldn't stop all your work.

Hookify still has to be installed from Anthropic's official plugin marketplace (run `/plugin` and search for hookify): the wrapper uses its engine and adds no matching logic of its own.

## Adding a rule

1. In any project, run `/hookify` and describe the rule in plain English ("block any command that sends a Teams message").
2. Hookify writes `.claude/hookify.<name>.local.md` in that project.
3. Move the file to `~/.claude/policy/.claude/`. From then on it applies everywhere.

Rules that really belong to one project can stay in that project's `.claude/`. Hookify's own hook still picks those up.

To switch a rule off for a while, set `enabled: false` in its front matter.

## Two things that bite

- **`event: all` with a bare `pattern:` checks the `content` field**, which only `Write` and `Edit` have. Such a rule never fires on a Bash command or a connector call. Use `event: bash` for commands, or `tool_matcher:` plus a `conditions:` field for connector tools. The Stripe and Slack rules have comments explaining how they got this wrong at first.
- **Patterns are case-insensitive.** To tell `-D` from `-d`, wrap it like this: `(?-i:-D)`. See `block-git-destructive`.

## The rules

| Rule | Event | Does |
|---|---|---|
| `block-buffer-edit` | Buffer connector | Blocks editing or deleting a scheduled social post |
| `block-buffer-publish` | Buffer connector | Blocks creating a social post. Saving an idea is still allowed |
| `block-email-send` | Microsoft 365 connector | Blocks sending or forwarding Outlook mail. Drafts only |
| `block-email-send-draft` | Microsoft 365 connector | Blocks sending an existing Outlook draft |
| `block-vacation-autoreply` | Microsoft 365 connector | Blocks turning the out-of-office auto-reply on or off |
| `block-teams-send` | Microsoft 365 connector | Blocks Teams channel posts, chat messages and replies |
| `block-gmail-send` | Gmail connector | Blocks sending a new message |
| `block-gmail-send-existing-draft` | Gmail connector | Blocks sending a draft by `draftId` (same tool, second field) |
| `block-gmail-reply` | Gmail connector | Blocks replies |
| `block-gmail-forward` | Gmail connector | Blocks forwards |
| `block-gmail-create-draft` | Gmail connector | Blocks creating Gmail drafts (keyed on `body`) |
| `block-gmail-create-draft-subject` | Gmail connector | Same, keyed on `subject`. That tool has no required field |
| `block-gmail-update-draft` | Gmail connector | Blocks editing Gmail drafts |
| `slack-read-only` | Slack connector | Blocks sending, drafting or scheduling Slack messages |
| `slack-canvas-read-only` | Slack connector | Blocks creating Slack canvases. **Switched off** |
| `block-gh-comment` | bash | Blocks `gh issue/pr comment` and the comments API |
| `block-git-destructive` | bash | Blocks `reset --hard`, `checkout .`, `restore .`, `clean -f`, `branch -D`, `stash drop/clear` |
| `block-git-history-rewrite` | bash | Blocks force pushes, remote deletes, rebase, `--amend`, resetting to a commit, `filter-branch` and similar |
| `warn-external-git` | bash | Warns, without blocking, when a git command targets another folder (`-C`, `cd`, `--git-dir`) |
| `handoff-user-only` | bash | Blocks `gh pr merge` and production website commands. Claude copies the command to my clipboard instead |
| `pkill-self-match` | bash | Blocks `pkill -f` / `pgrep -f` patterns that would kill the Bash tool's own shell |
| `block-stripe-writes` (`stripe-read-only` file) | bash | Blocks Stripe CLI writes, raw API writes and the Stripe dashboard. Reads still work |

The connector tool names (`mcp__claude_ai_Gmail__send_message` and so on) are the claude.ai connector names. If your connectors have different names, change `tool_matcher` to match yours.
