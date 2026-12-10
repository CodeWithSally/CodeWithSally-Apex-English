# Agentic Engineering for Building on Salesforce

A Code With Sally community session with Mohith Shrivastava, Principal Developer Advocate at Salesforce.

- Date: Thursday, December 10, 2026, 12:00 to 1:00 PM ET
- Language: English
- Guest: Mohith Shrivastava, https://www.linkedin.com/in/mohith-shrivastava/
- Based on the blog post [Accelerate Agent-Driven Development with the Headless Toolkit](https://developer.salesforce.com/blogs/2026/11/accelerate-agent-driven-development-with-the-headless-toolkit)

## About the session

How Salesforce skills, MCP servers and developer tools support a seven-stage lifecycle for building, testing,
reviewing and deploying on Salesforce with an AI coding agent.

We build one feature, **Late Delivery Make-Good**, for a made-up food delivery company called Pronto. When a
courier drops off an order more than 20 minutes late, Pronto creates a refund for the diner, and ops see every
late-delivery refund on the storefront's record page.

The idea that runs through every stage: **each time the agent gets something wrong, improve the harness** (the
instructions, ontology, skills, tests, rules and hooks around the model) so it can't go wrong the same way again.

```mermaid
flowchart LR
  G[1 Ground] --> S[2 Specify] --> B[3 Build] --> V[4 Verify] --> R[5 Review] --> L[6 Release] --> O[7 Observe]
  O -- new spec --> S
  O -- new constraint --> H[(Harness)]
  H -. guides .-> G
```

| # | Stage | What the agent does | What we add to the harness |
|---|---|---|---|
| 1 | Ground | Finds the org's existing objects by meaning, through the Metadata Grounding MCP server | `ontology.yaml` term for "restaurant", so it stops picking the `Restaurant__c` decoy |
| 2 | Specify | Interviews you with the `/write-spec` skill and writes a one-page spec | A reworded `AGENTS.md` rule that the spec showed was wrong |
| 3 | Build | Builds the trigger, service, Custom Metadata, permission sets and page, deploys, runs tests | |
| 4 | Verify | Runs Apex tests, Code Analyzer and ApexGuru, and adds a 200-record bulk test | A Code Analyzer rule (`NoHardcodedSalesforceIds`) and a hook that runs it on every edit |
| 5 | Review | A second, read-only agent reviews the feature | Each finding becomes a test or a Code Analyzer rule |
| 6 | Release | Validates the deploy, waits for your approval, quick-deploys | `permissions.deny` for gate overrides, and a pre-commit gate |
| 7 | Observe | Reads the debug logs from a nightly load | Every finding is a new spec or a new constraint |

## What's in this folder

| Folder | What it is | When you need it |
|---|---|---|
| [`slides/`](slides/) | The deck as a PDF (18 slides, 1920×1080) | Start here |
| [`demo-script/`](demo-script/) | The run-of-show: every prompt, command and expected result, stage by stage | To run the session yourself |
| [`pronto-harness/`](pronto-harness/) | The Salesforce DX project in its **start state**: `AGENTS.md`, `ontology.yaml`, `.mcp.json`, `.claude/settings.json`, the skills, and `docs/` | You open Claude Code here |
| [`org-setup/`](org-setup/) | Pronto's legacy data model (50 objects, about 1,100 fields), two existing features, and 8 demo storefronts, plus `setup-org.sh` | To recreate the demo org in your own org |
| [`stages/`](stages/) | Answer keys and captured agent output for stages 1, 2, 4 and 6 | When a run goes another way, or to skip a long step |
| [`solution/`](solution/) | The **end state** after all seven stages: the finished feature and the final harness | To see where it ends up, or to copy patterns |
| [`scripts/`](scripts/) | `simulate-hub-load.apex` (200 drop-offs in one transaction), `check-org.sh`, `revert-org.sh` | During and after the run |

### Skills included

| Skill | Where | Source |
|---|---|---|
| `write-spec` | `pronto-harness/.claude/skills/write-spec/` | Written for this session. Interviews you, checks every claim against the org, writes `docs/specs/<feature>-spec.md` |
| `platform-metadata-grounding-get`, `dx-apexguru-scan`, `dx-org-analyze`, `external-diagram-mermaid-generate`, `platform-docs-get` | `pronto-harness/.agents/skills/`, linked from `.claude/skills/` | Copied from [forcedotcom/sf-skills](https://github.com/forcedotcom/sf-skills) (Apache-2.0) at the commit pinned in `skills-lock.json` |
| The rest of the Salesforce skills, hooks and the deploy gate | Claude Code plugins, enabled in `pronto-harness/.claude/settings.json` | Installed in step 3 below |

## Just want the patterns?

You don't have to run the demo to reuse the harness. These files work in any Salesforce DX project:

| Pattern | File |
|---|---|
| Agent instructions, with "ground before you build" and hard rules | [`solution/AGENTS.md`](solution/AGENTS.md) |
| Business vocabulary mapped to legacy API names | [`solution/ontology.yaml`](solution/ontology.yaml) |
| Spec interview skill | [`pronto-harness/.claude/skills/write-spec/`](pronto-harness/.claude/skills/write-spec/) |
| Custom Code Analyzer rules from review findings | [`solution/code-analyzer.yml`](solution/code-analyzer.yml) |
| PostToolUse hook that runs those rules on every edit | [`solution/.claude/hooks/code-analyzer-on-edit.sh`](solution/.claude/hooks/code-analyzer-on-edit.sh) |
| Hook registration and `permissions.deny` for gate overrides | [`solution/.claude/settings.json`](solution/.claude/settings.json) |
| Pre-commit gate (lint-staged runs Code Analyzer) | [`solution/package.json`](solution/package.json) |
| One row per harness improvement, with the "rung" used | [`solution/docs/harness-log.md`](solution/docs/harness-log.md) |

## Run it yourself

### Before you start

- [Salesforce CLI](https://developer.salesforce.com/tools/salesforcecli) (`sf`), plus the Code Analyzer plugin:
  `sf plugins install code-analyzer`
- [Claude Code](https://docs.claude.com/en/docs/claude-code), Node.js 20 or later, Python 3, git, and `jq` (the Stage 4 hook uses it)
- A Salesforce org you can change freely. Two options:

| Org | Metadata Grounding (Stages 1 and 2) | Notes |
|---|---|---|
| Developer Edition org | Yes, if the org has Data 360 and Salesforce Catalog | The full experience. Revert with `scripts/revert-org.sh` |
| Scratch org | No, not available in scratch orgs | Everything else works. The agent falls back to the CLI to find metadata, so it guesses more in Stage 1 |

> Use a free org you can throw away, never production. The agent deploys, deletes records, and changes permission sets.

### 1. Get the kit

Clone only this session's folder:

```bash
git clone --depth 1 --filter=blob:none --sparse https://github.com/CodeWithSally/CodeWithSally-Apex-English.git ~/CodeWithSally-Apex-English
cd ~/CodeWithSally-Apex-English
git sparse-checkout set Sessions/Guest_Speakers/AgenticEngineering_MohithShrivastava
export KIT=~/CodeWithSally-Apex-English/Sessions/Guest_Speakers/AgenticEngineering_MohithShrivastava
```

### 2. Recreate the org

Log in with the alias `ProntoApp`. The demo script uses that alias everywhere, so you can paste commands as they are.

```bash
# Developer Edition org
sf org login web -a ProntoApp

# or a scratch org (needs a Dev Hub)
sf org create scratch -f $KIT/pronto-harness/config/project-scratch-def.json -a ProntoApp -v <your-dev-hub-alias> -y 7
```

Then deploy the data model, give yourself access, load the storefronts, and save a baseline (a few minutes):

```bash
$KIT/org-setup/setup-org.sh ProntoApp
```

It's safe to run again. It ends by saving a snapshot that `scripts/check-org.sh ProntoApp` compares against later.

### 3. Set up the harness

Work in your own copy, so you can reset it with git, and so the Stage 6 pre-commit gate has a repo to run in:

```bash
cp -R $KIT/pronto-harness ~/pronto-harness
cd ~/pronto-harness
git init -q
npm install
sf config set target-org=ProntoApp
git add -A && git commit -qm "start state" && git tag start
```

Install the Salesforce plugins for this folder. Plugins are installed per folder, so if they're only installed
for another project, none of their skills, hooks or deploy gate load here.

```bash
claude plugin marketplace add forcedotcom/sf-skills   # the "salesforce" marketplace
claude plugin install salesforce-development@claude-plugins-official --scope project
claude plugin install salesforce-code-quality@salesforce --scope project
claude plugin install experience-lwc@salesforce --scope project
claude plugin install dx-devops@salesforce --scope project
claude plugin install agentforce-adlc@salesforce --scope project
claude plugin install platform-observability@salesforce --scope project
```

Connect the Metadata Grounding MCP server (Developer Edition org only):

1. In the org: Setup → Quick Find **MCP Servers** → API Catalog → turn on **Metadata Grounding**. Activation
   takes up to 2 minutes.
2. In `~/pronto-harness/.mcp.json`, replace `<YOUR-MY-DOMAIN>` in the URL with the endpoint shown on the
   server's page in Setup, and `<YOUR-EXTERNAL-CLIENT-APP-CONSUMER-KEY>` with the consumer key of the External
   Client App you use to connect to it.
3. Start Claude Code in `~/pronto-harness`, accept the project MCP server and plugins, run `/mcp`, and log in.

On a scratch org, skip this and turn the server off in `.claude/settings.json` (remove it from `enabledMcpjsonServers`).

### 4. Run the stages

Open [`demo-script/README.md`](demo-script/README.md) and go stage by stage. Each stage lists the prompt to paste,
what you should see, and how to improve the harness. Plan on about 2 hours for all seven. The full `/write-spec`
interview in Stage 2 takes about 20 minutes. The script shows how to skip ahead with the answer key.

When you're done, the **Reset** section at the end of the demo script puts the org and your harness copy back to the start.

## Good to know

- Agents don't answer the same way twice. The "You should see" lists say what to look for, not the exact output.
  The answer keys in `stages/` and the end state in `solution/` are from real runs.
- The org's API names are abbreviated on purpose (`Mrch_Site__c`, `Drop_Evt__c`, `Refnd_Req__c`); their meaning
  is only in the descriptions. `Restaurant__c` is a decoy with no records. That's what makes grounding and the
  ontology matter.
- Stage 7 (Observe) is a guided exercise. It has no answer key.
- `solution/` was tested in a fresh scratch org: 41 of 41 Apex tests and 4 of 4 Jest tests pass, the 200-drop-off
  load creates 96 late refunds, and the repo's own `Pronto` Code Analyzer rules report one Moderate violation that
  stays on purpose (see harness log row 8).

Thank you, Mohith, for sharing this with our community.
