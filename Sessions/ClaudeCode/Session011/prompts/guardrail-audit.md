# Guardrail audit prompt

Run `/doctor` first. It covers setup hygiene: unused extensions, CLAUDE.md size, slow hooks,
your default permission mode. Then paste this into a fresh session:

```
Audit my Claude Code setup against the model I use today, and close the gaps with mechanical
fixes, not more instructions.

Background: every part of a harness (a hook, a rule, a skill, a CLAUDE.md line) encodes an
assumption about what the model can't do on its own. Models improve, so some parts go stale
while new mistakes show up.

1. Map my current setup first: CLAUDE.md files and memory, hooks, permission rules, skills and
   plugins, and the model and effort level I run. For each part, say what it assumes the model
   can't do, and whether that still holds for today's model. Flag parts that could be retired.
2. Run two read-only subagents in parallel:
   a. Repeat mistakes. Read my session transcripts from the last 14 days
      (~/.claude/projects/*/*.jsonl). Find mistakes that happened more than once: times I
      corrected Claude, commands that failed and were retried, and actions a hook blocked.
      For each, give how often it happened, one example, why an existing guard didn't catch
      it, and the mechanical fix that would: a hook, a permission rule, a script check, a test
      or a lint.
   b. Rule audit. Read every always-loaded instruction plus my permission settings and hooks.
      Sort each rule into: enforce mechanically, keep as prose, load on demand (a skill or a
      doc), or delete. Also flag hooks or rules that only apply in some folders, blocks that
      don't say why, allow rules broader than they need to be (deploys, data writes, git
      push), and checks that mostly block harmless work.
3. Put every finding on one page with your recommended fix, and let me decide each one before
   you change anything.
4. Apply what I approve. Every block must tell Claude why it was blocked. Anything that writes
   outside my machine should ask, not be pre-approved.
5. Keep a log of each fix: what went wrong, the fix, where it lives, what it assumes the model
   can't do, and the model in use. When I change models, re-test the logged fixes and retire
   the ones the new model no longer needs.
```
