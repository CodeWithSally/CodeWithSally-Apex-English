# Salesforce skill bundles

The bundles I pick from when a case (or project) needs Salesforce skills. Each bundle is
one `npx skills add` command, run inside the case folder, which copies the chosen skills
from [`forcedotcom/sf-skills`](https://github.com/forcedotcom/sf-skills) into that
folder's `.claude/skills/`. Only that project loads them, so other sessions don't pay
for skills they don't use.

The `skills` CLI is third-party (`vercel-labs/skills`); `npx skills` runs their code.

> **Skill names are upstream-owned and do change.** `sf-skills` once renamed all of its
> skills to a `<domain>-<subject>-<verb>` scheme, which broke every command below with
> `No matching skills found.` If that happens, get the current names with
> `npx skills add forcedotcom/sf-skills --list` and fix the bundle here, not in one case
> folder. Names below were checked in July 2026.

## Bundles

### core
*General Salesforce case work: query data, deploy, read logs, switch orgs, fetch docs.*

```bash
npx skills add forcedotcom/sf-skills --agent claude-code -y --skill platform-soql-query platform-data-manage platform-metadata-deploy dx-org-switch platform-apex-logs-debug platform-docs-get
```

### apex-dev
*Writing and running Apex and tests, with code analysis and SOQL.*

```bash
npx skills add forcedotcom/sf-skills --agent claude-code -y --skill platform-apex-generate platform-apex-test-generate platform-apex-test-run platform-apex-logs-debug platform-soql-query dx-code-analyzer-run
```

### lwc-slds-ui
*Building LWC UI to SLDS 2, plus SLDS validation and SLDS 1→2 uplift. Carries
`platform-metadata-api-context-get` because the FlexiPage generator writes `*-meta.xml`.*

```bash
npx skills add forcedotcom/sf-skills --agent claude-code -y --skill design-systems-slds-apply experience-lwc-generate design-systems-slds-validate design-systems-slds2-migrate platform-flexipage-generate platform-metadata-api-context-get
```

### agentforce
*Building, testing, and observing Agentforce agents.*

```bash
npx skills add forcedotcom/sf-skills --agent claude-code -y --skill agentforce-generate agentforce-test agentforce-observe agentforce-architecture-analyze
```

### metadata-config
*Declarative metadata: objects, fields, tabs, permission sets, validation rules, flows,
list views. `platform-metadata-api-context-get` is the required companion for every
generator here: it ships the offline schema for the Metadata API types, so generated
`*-meta.xml` deploys instead of guessing element names. Keep it in the bundle.*

```bash
npx skills add forcedotcom/sf-skills --agent claude-code -y --skill platform-custom-object-generate platform-custom-field-generate platform-custom-tab-generate platform-permission-set-generate platform-validation-rule-generate automation-flow-generate platform-list-view-generate platform-metadata-api-context-get
```

### all
*Everything in `sf-skills`. Heavy context footprint; use when unsure.*

```bash
npx skills add forcedotcom/sf-skills --agent claude-code -y --skill '*'
```

## Lifecycle (run inside the project folder)

```bash
npx skills list                 # what's installed here
npx skills update               # pull latest for installed skills
npx skills remove <skill-name>  # drop one
```

`update` pulls the latest, not a pinned version, and does not remove skills that were
renamed upstream; clear stale ones with `npx skills remove <old-name>`.
