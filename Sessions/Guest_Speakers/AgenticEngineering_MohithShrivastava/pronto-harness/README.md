# Pronto Harness (start state)

The Salesforce DX project for **Agentic Engineering for Building on Salesforce**. This is where you start Claude
Code. Setup steps are in the [kit README](../README.md#run-it-yourself); the run-of-show is in
[`../demo-script/`](../demo-script/README.md).

Pronto is a food delivery company. We build one feature, **Late Delivery Make-Good**, through 7 stages: Ground,
Specify, Build, Verify, Review, Release, Observe. At every stage, when the agent gets something wrong, we improve
the harness. See `docs/use-case.md`.

`force-app/late_delivery_make_good/` is empty on purpose: the agent builds it. The finished version is in
[`../solution/`](../solution/).

## The project harness

| Piece | File |
|---|---|
| Instructions | `AGENTS.md` (Claude Code reads it through `CLAUDE.md`) |
| Business vocabulary | `ontology.yaml` |
| What exists and where | `docs/feature-map.md` |
| Org context (tool) | `.mcp.json`: Metadata Grounding MCP server (Beta). Fill in the two placeholders first |
| Plugins and MCP permissions | `.claude/settings.json` |
| Skills | `.claude/skills/write-spec/` (spec interview), and five sf-skills in `.agents/skills/` |
| Every improvement we made | `docs/harness-log.md` |
| Checks on commit | `.husky/pre-commit` runs `lint-staged` (Prettier, ESLint, LWC Jest) |
