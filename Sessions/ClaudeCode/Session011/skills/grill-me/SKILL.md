---
name: grill-me
description: "Interview the user about a plan or design one question at a time, resolving each branch, and save the session as a cooked-idea record in ~/agent-hub/cooked-ideas. Use for \"grill me\", \"interview me on this\", \"poke holes in my plan\", or thinking a decision through before building."
---

# Grill Me

Interview the user thoroughly (but not pedantically) about every meaningful aspect of their plan, walking down each branch of the decision tree and resolving dependencies between decisions one at a time. The goal is shared understanding plus a durable record you can hand to implementation later.

The output of a session is a **cooked idea** — a markdown artifact that captures the context, every question/recommendation/decision, and a distilled list of resolved decisions. You maintain it *as you go*, not at the end, so an interrupted session is never lost.

## Core behaviors

- **One question at a time.** Never dump multiple questions. Sequence them so each answer can inform the next.
- **Every question ships with your recommended answer.** Don't just ask — take a position. Recommend, then let the user confirm or redirect.
- **Explore instead of asking when you can.** If a question can be answered by reading the codebase, the notes, or context, go find the answer rather than spending the user's attention on it.
- **Thorough but not pedantic.** Cover the branches that actually matter. Don't manufacture trivial questions to keep the interview going — convergence governs when you stop (see below), not a quota.

## Session flow

1. **Determine the topic.** Take it from the invocation args if given; otherwise ask one question: "What are we cooking up?" If invoked by another skill/command rather than interactively, it may also supply the output path, `type`, and/or `related` links up front (see below) — use those directly instead of the defaults.
2. **Orient.** Explore the codebase/notes/context relevant to the topic so your questions and recommendations are grounded, not generic.
3. **Restate your understanding** of the plan or problem in 2-3 sentences, and **create the artifact file** (see below) with that as the Context section.
4. **Grill**, one question at a time, recording each Q/A to the artifact immediately after the user answers.
5. **Converge and hand off** when the tree is exhausted or the user calls it.

## The artifact

**Location (works from any directory):**
`~/agent-hub/cooked-ideas/YYYY/YYYY-MM/YYYY-MM-DD-<topic-slug>.md`

(Adapt this: `~/agent-hub/` is my folder of plain-markdown agent records. Point it at
any folder you keep notes in.)

Use the year/month nesting. If a file for the same topic and day already exists, append `-2`, `-3`, etc. Write to this path unless one of these redirects it — then honor the redirect:

- **The invoking skill/command supplies an explicit output path** (an issue's own working directory, say). Use it verbatim.
- **The session is scoped to work that keeps its records beside the work.** When the grill is about something living in its own project/repo tree, co-locate the cooked idea *there* (e.g. `<repo>/docs/cooked-ideas/`), versioned alongside the work, rather than in the central folder. If the working directory or the user's framing points at such a tree, prefer co-location; when it's genuinely ambiguous, ask which home the user wants.
- **The user instructs otherwise for the session.**

Every cooked idea carries `tags: [cooked-idea]` regardless of where it lives.

**Structure:**

```markdown
---
title: <topic>
date: YYYY-MM-DD
topic: <short topic phrase>
status: in-progress
type: general
tags: [cooked-idea]
related: []
---

# Cooked Idea: <topic>

## Context
<2-3 sentence restatement of the plan/problem being grilled>

## Decisions
<running, distilled answer key — the resolved decisions, kept current>

## Q&A Log
### Q1: <question>
**Recommendation:** <your recommended answer>
**Decision:** <the user's answer>
```

- **Decisions** is the distilled outcome you actually reuse later — keep it current as things firm up.
- **Q&A Log** is the append-only audit trail of every question.
- **`type`** — `general` by default (a standalone, interactively-topic'd session). If the invoking skill/command tells you which `type` to set, write that value instead — don't invent new type values on your own; the caller owns the taxonomy.
- **`related`** — links to artifacts this session is scoped to (e.g. the original design cooked-idea). Populate only when the caller supplies them; otherwise leave `[]`.

**Write mechanics:** Write once to create the file, then Edit to append each Q&A block after every answer, before asking the next question. Never Write over an existing file. (If your notes live in an app that owns its files, such as an Obsidian vault, append through that app's CLI instead of overwriting.)

## Handling terse answers

The user accepts recommendations cheaply, so read their replies generously — but never turn a soft answer into a fabricated decision:

- Explicit answer → record their answer.
- "yes" / "sounds good" / "go with that" → record **your recommendation** as the decision.
- Vague or partial → record what's settled, and either fold the gap into a follow-up question or flag it as open in the Decisions section. Don't silently invent the rest.

## Converging and handing off

End when the decision tree is exhausted (no unresolved branches or dependencies) or the user says they're done. On ending:

1. Do a final clean pass on the **Decisions** section so it's complete and self-contained.
2. Flip frontmatter `status` to `resolved`.
3. Give a one-line summary plus the file path.
4. Offer a **numbered handoff menu** so the user can pick a next step with a single number. Default options:

   ```
   Cooked idea resolved → <file path>

   What next?
     1. Start building now
     2. Nothing, I'm done
   ```

   Keep it short, but add topic-specific options when the discussion surfaced an obvious next step. Offer, don't auto-execute.
