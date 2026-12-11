# Whisper ASR corrections

Known misrecognitions from the Whisper model, grouped by the **correct** term. Applied
in Step 5 of `meeting-agent.md`.

My own table has well over a hundred rows, mostly the names of people and companies I
meet with, so it isn't shared. This is the shape, with a few rows that apply to anyone
talking about Claude and Salesforce. Fill it with your own.

Grouping by correct term is deliberate. A flat append-only list ends up with the same
term's variants scattered across many rows, because nobody scrolls the whole list to
find the existing entry before appending. One row per term makes the append target obvious.

**Adding a correction:** find the row for the correct term and add your variant to its
Heard-as cell. Only start a new row if the term genuinely isn't here.

---

## Tier 1 — safe literal replacements

These are non-words or unambiguous manglings. Replace on sight.

### People

| Heard as | Correct |
| --- | --- |
| <how Whisper spells a colleague's name> | <their real name (who they are)> |

### Products and tools

| Heard as | Correct |
| --- | --- |
| cloud code, quad code, plot code | Claude Code (Anthropic's CLI tool) |
| cloud.ai, quad.ai | claude.ai |
| Epic change, Epic Exchange | AppExchange |
| Herter | Herdr (terminal multiplexer for coding agents) |
| tail scale | Tailscale (mesh VPN) |
| Getia | Gitea (self-hosted git server) |
| Code With Sally variants (Kodwissali, Cobra Sally) | Code with Sally |

### Salesforce platform terms

| Heard as | Correct |
| --- | --- |
| government elements | governor limits |
| agent force, age and force | Agentforce |
| bad shapeX | batch Apex |

## Tier 2 — context-dependent, do not blind-replace

Each of these is a real word. Replace **only** when the surrounding sentence is about
the topic in the Applies-when column; leave it alone otherwise. A blind sweep here
corrupts legitimate usage.

| Heard as | Correct | Applies when |
| --- | --- | --- |
| cloud, quad, clawed | Claude (Anthropic's assistant) | standalone, and the topic is building/coding/AI tooling |
| Dreaming (after a city or region name) | Dreamin' (Salesforce community events) | a Salesforce community event is being discussed |
| ISP product, ISP app | ISV product, ISV app | topic is AppExchange / managed packages |
| edible | editable | referring to fields or cells |
| an idea | an NDA | topic is contracts or paperwork |
