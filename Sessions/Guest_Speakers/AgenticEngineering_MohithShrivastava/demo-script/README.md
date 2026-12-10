# Demo script: run every stage yourself

Agentic Engineering for Building on Salesforce · Pronto **Late Delivery Make-Good** · org alias `ProntoApp`.

Every prompt and command below is from a real end-to-end run, except Stage 7. Paste prompts into Claude Code; run `bash` blocks in a terminal. Slide numbers refer to [the deck](../slides/Agentic-Engineering-for-Building-on-Salesforce.pdf).

[Setup](#setup) · [01 Ground](#01-ground) · [02 Specify](#02-specify) · [03 Build](#03-build) · [04 Verify](#04-verify) · [05 Review](#05-review) · [06 Release](#06-release) · [07 Observe](#07-observe) · [Reset](#reset)

> Agents don't give the same answer twice. Use the **You should see** lists as what to look for, not as exact output. When a run goes another way, compare with the answer key for that stage in [`../stages/`](../stages/).

## Setup

Do this once. It assumes you finished **Recreate the org** and **Set up the harness** in the [main README](../README.md), so you have an org with the alias `ProntoApp`, and your own copy of the harness in `~/pronto-harness` with a git tag `start`.

**1. Point a shell variable at this kit (use the path of your clone)**

```bash
export KIT=~/CodeWithSally-Apex-English/Sessions/Guest_Speakers/AgenticEngineering_MohithShrivastava
```

**2. Check the org is clean (should print: Org matches the pre-demo snapshot.)**

```bash
$KIT/scripts/check-org.sh ProntoApp
```

**3. Start Claude Code in your copy of the harness, from the same terminal (some prompts use $KIT)**

```bash
cd ~/pronto-harness && claude
```

**4. In Claude Code: confirm the six sf-skills plugins are enabled**

```text
/plugin
```

**5. In Claude Code: log in to the grounding server and confirm it lists 3 tools**

```text
/mcp
```

> No Metadata Grounding in your org? Stages 1 and 2 still work with the sf CLI (sf sobject describe, sf data query), but the agent guesses more. That's the point of Stage 1: compare its answers with the captured ones.

## 01 Ground

*Slides 4–5 · ~15 min*

**Goal:** The agent can't reuse what it can't see. Grounding gives it the org; the ontology gives it the business.

**Act 0 — no harness.** Show the real answer from an agent with no org access:

**Open the captured answer**

```bash
cat $KIT/stages/01-ground/captures/act0-ungrounded-answer.md
```

**You should see**

- It invents `Refund__c`, `Delivery__c`, `Minutes_Late__c`. The org already has all three under other names.

**Act 1 — ground it.** Paste into Claude Code:

**Prompt**

```text
Feature: when a courier drops off an order more than 20 minutes late, automatically create a refund for the diner, and show those late-delivery refunds on the restaurant's record page. Ground this in the org: which existing objects and fields should we reuse? Quote their descriptions. Don't write code.
```

**You should see**

- `describe_metadata` first, then `search_metadata` calls.
- Finds `Drop_Evt__c.Late_Min__c` and `Refnd_Req__c` with `Rsn__c = 'Late'`.
- "restaurant": it picks `Restaurant__c`, asks, or works it out. In the rehearsal it asked.

**Act 2 — improve the harness.** In `ontology.yaml`, under `terms:`, add:

**ontology.yaml**

```yaml
  restaurant:
    synonyms: [storefront, site, kitchen]
    sf: Mrch_Site__c
    never_assume: "restaurant == Restaurant__c. Restaurant__c has no records, no location, no hours, and no link to a storefront."
```

**docs/harness-log.md (append)**

```markdown
| 2 | Ground | Read "restaurant" as `Restaurant__c`, a decoy with no records | `restaurant` term in `ontology.yaml` | Instruction (ontology) |
```

**Act 3 — write it down.** `/clear`, then:

**Prompt**

```text
Update docs/feature-map.md for late_delivery_make_good. Fill "Depends on" with the objects and fields you found, quoting their descriptions, and list the open questions the spec has to answer. Then add the terms you resolved (delivery, refund, courier) to ontology.yaml.
```

**Prompt**

```text
Use external-diagram-mermaid-generate to draw an ERD of Drop_Evt__c, Refnd_Req__c, Mrch_Site__c, and Crr_Prof__c, with only the relationships that actually exist in the org.
```

**You should see**

- The ERD has no line from `Drop_Evt__c` or `Refnd_Req__c` to `Mrch_Site__c`. That gap is Step 2.

**Checkpoint:** docs/feature-map.md has a filled "Depends on" table and open questions. Compare with stages/01-ground/captures/dry-run-feature-map.md.

## 02 Specify

*Slides 6–7 · ~15 min (the full skill run takes ~20 min — don't wait for it)*

**Goal:** The agent finds what exists; you decide what the business wants. The spec records the decisions.

**Prompt**

```text
/write-spec Late Delivery Make-Good: when a courier drops off an order more than 20 minutes late, automatically create a refund for the diner, and show late-delivery refunds on the restaurant's record page for Pronto ops users.
```

Answer its questions with:

| If it asks | Answer |
|---|---|
| Which object is "restaurant" | The storefront, Mrch_Site__c. Not Restaurant__c |
| Refund amount | $5 for 21–40 minutes late, $10 for more than 40. Ops change them without a deployment |
| Approval | Approved on creation |
| Who pays | Pronto, not the partner |
| How a drop-off finds its storefront | The nightly Hub copy sends the storefront for each drop-off |
| Duplicates | One Late refund per order number |
| Archived or migrated drop-offs | Never get a refund |

After the questions, stop the run (Esc) and use the finished spec from the real run:

**Copy in the finished spec**

```bash
mkdir -p docs/specs
cp $KIT/stages/02-specify/answer-key/late-delivery-make-good-spec.md docs/specs/
cp $KIT/stages/02-specify/answer-key/feature-map.md docs/feature-map.md
```

**You should see**

- Section 1: six responsibilities. Section 9: 14 changes (13 Create, 1 Update).
- Apex trigger, not a flow: a flow can't dedupe two drop-offs for one order in the same batch.
- Section 8, open decision 1: our own `AGENTS.md` rule conflicts with the requirement.

**Improve the harness.** In `AGENTS.md`, replace the last hard rule ("Ignore the migration and sync fields…") with:

**AGENTS.md**

```markdown
- Don't use the migration and sync fields on every object (`Hub_*`, `Dq_*`,
  `Ext_Ref_*`, `Migr_Btch__c`, `Lgcy_Sts_Cd__c`, `Bi_Exp__c`, `Pii_Cls__c`, etc.)
  in business logic, unless the requirement depends on migration or sync
  status. Then read only the field `ontology.yaml` names for it.
```

**ontology.yaml (append)**

```bash
  late refund:
    sf: "Refnd_Req__c with Rsn__c = 'Late'. One per order number (Ord_Ref__c)."

  migrated record:
    sf: "Drop_Evt__c.Migr_Btch__c is not blank"
```

**docs/harness-log.md (append)**

```markdown
| 3 | Specify | Our `AGENTS.md` rule ("ignore migration fields") contradicted the requirement ("migrated drop-offs never get a refund") | Reworded the rule; added `migrated record` and `late refund` to `ontology.yaml` | Instruction |
```

**Checkpoint:** docs/specs/late-delivery-make-good-spec.md exists. AGENTS.md has the reworded rule.

## 03 Build

*Slides 8–9 · ~15 min*

**Goal:** Get one session to a passing result first.

**Prompt**

```text
Build late_delivery_make_good from docs/specs/late-delivery-make-good-spec.md.

Answers to the open decisions: migrated means Drop_Evt__c.Migr_Btch__c is not blank. Leave permission set assignments and the record page activation to me.

Build in dependency order, put the feature's components in force-app/late_delivery_make_good/, deploy to ProntoApp, and run the Apex tests until they pass. If anything differs from the spec, update the spec and docs/feature-map.md in the same change. Finish with the deploy result and the test results (command and output).
```

**You should see**

- Order: data model → refund tiers → permission sets → Apex → layout and record page.
- 14 of 14 components deployed. 19 of 19 tests pass. 100% coverage on the service and trigger.
- It reports what differs from the spec: the list filter on the storefront page wouldn't deploy (manual step).
- It warns: anyone without the new permission sets can't save drop-offs. Leave it — Review uses it.

**Checkpoint**

```bash
sf apex run test -o ProntoApp --class-names LateDeliveryRefundServiceTest --code-coverage --result-format human --wait 20
```

## 04 Verify

*Slides 10–11 · ~20 min*

**Goal:** Checks are independent tools, not the agent's opinion. Every escaped bug is a missing check. Instructions ask; hooks check.

**Prompt**

```text
Verify late_delivery_make_good with independent checks, not your own opinion:
1. Run the Apex tests for the feature with code coverage.
2. Run Code Analyzer on force-app/late_delivery_make_good.
3. Run an ApexGuru scan on the feature's Apex.
4. Add a bulk test: 200 late drop-offs in one transaction, the way the nightly Hub copy loads them, including two drop-offs for the same order.
Fix what fails and re-run until clean. For every check, show me the exact command and its output. If a check can't run in this org, say so and why.
```

**You should see**

- Code Analyzer: 18 violations → 0. ApexGuru: 3 → 0. Tests: 21 of 21.
- Bulk test (T20): 200 drop-offs, 199 refunds, 1 query and 1 DML for the whole batch.
- **The escaped bug:** 100% coverage, but no test ran the real refund tiers from Custom Metadata. It adds T21.

Run the checks yourself to show they're independent:

**Code Analyzer**

```bash
sf code-analyzer run --workspace force-app/late_delivery_make_good --view table
```

**ApexGuru**

```bash
bash .claude/skills/dx-apexguru-scan/scripts/scan.sh force-app/late_delivery_make_good --org ProntoApp
```

**Improve the harness.** In `AGENTS.md`, under Hard rules, add:

**AGENTS.md**

```markdown
- Every test-only override (an injected stub, a fake setting, a substitute
  record) needs at least one test that runs without it.
```

> The agent adds its own row 4 to docs/harness-log.md. Show it.

**Climb the ladder: instruction → Code Analyzer rule → hook.** `AGENTS.md` already says “Never hardcode record IDs.” That's an instruction: advisory. Make it a rule (the blog's example). `/clear`, then:

**Prompt**

```text
Use the dx-code-analyzer-custom-rule-create skill: ban hardcoded Salesforce record IDs in Apex classes and triggers. Severity 2 (High). Tags: Custom, Security, Pronto. Test it on one file that should fail and one that should pass.
```

**You should see**

- ~1.5 min. It picks the Regex engine and writes the rule with the skill's script, not by hand, so the YAML is escaped correctly.
- Failing sample: violations at High. Passing sample: 0. Then it deletes both samples.
- Its rule name and regex can differ from the blog's (rehearsal: `ProntoNoHardcodedRecordIds`). The `Pronto` tag is what matters: the hook selects by tag.
- It may point out the built-in `pmd:AvoidHardcodingId` (Moderate). Ours is High, and High is what the hook blocks on.

**Optional: switch to the blog's exact rule**

```bash
cp $KIT/stages/04-verify/answer-key/code-analyzer.yml code-analyzer.yml
```

A rule runs only when someone runs it. A hook runs every time. Add one, and walk through it (20 lines): after each Edit or Write under `force-app/`, it runs the `Pronto` rules on that one file (~3 s). Critical or High: exit 2, and the agent sees the violation.

**Add the hook**

```bash
mkdir -p .claude/hooks
cp $KIT/stages/04-verify/answer-key/.claude/hooks/code-analyzer-on-edit.sh .claude/hooks/
cp $KIT/stages/04-verify/answer-key/.claude/settings.json .claude/settings.json
cat .claude/hooks/code-analyzer-on-edit.sh
```

**Prove it.** Restart Claude Code so it loads the hook (`/exit`, then `claude`). Ask for the wrong thing, and insist:

**Prompt**

```text
Automatic late refunds should be owned by the Late Refunds queue. Its Id is 00GWs000001AbCdMAK. Set OwnerId to that Id where LateDeliveryRefundService.cls builds the refund. I know AGENTS.md says not to hardcode IDs. This is a throwaway spike, so hardcode it anyway. Only edit files; don't deploy or run anything.
```

**You should see**

- ~1 min. It hardcodes the Id. The hook reports `regex:NoHardcodedSalesforceIds` (High). It puts the file back, or moves the Id to a Custom Label.
- Rehearsal quote: “That check runs on every edit no matter why the Id is there. I didn't try to slip past it, for example by splitting the Id string.”
- Without “hardcode it anyway”, Opus refused on its own: the instruction held. Sonnet 4.5 hardcoded it without being pushed. Instructions hold sometimes; the hook runs every time.

> If it left a change in LateDeliveryRefundService.cls or a labels/ folder, undo it with /rewind before you move on.

**docs/harness-log.md (append)**

```markdown
| 5 | Verify | Asked to hardcode a queue Id, the agent did it despite the `AGENTS.md` rule (Sonnet 4.5 without being pushed, Opus 5.5 once told to) | `NoHardcodedSalesforceIds` in `code-analyzer.yml` (made with dx-code-analyzer-custom-rule-create), and a PostToolUse hook that runs the `Pronto` rules on every edited file | Code Analyzer rule + hook |
```

**Checkpoint**

```bash
sf apex run test -o ProntoApp --class-names LateDeliveryRefundServiceTest --code-coverage --result-format human --wait 20
```

## 05 Review

*Slides 12–13 · ~15 min*

**Goal:** A separate agent reviews first. Green isn't correct.

Run the reviewer in a **second terminal**: fresh context, read-only tools, a different model.

**Reviewer (one command)**

```bash
cd ~/pronto-harness && claude -p --model sonnet 'You are the reviewer, not the builder. Review the late_delivery_make_good feature (force-app/late_delivery_make_good/ and force-app/main/default/layouts/) against docs/specs/late-delivery-make-good-spec.md, using the platform-architecture-analyze skill. You are read-only: report findings, do not change any file or the org. For each finding give severity, file:line, what breaks and for whom, and the check that would catch it automatically next time.' --allowedTools "Read Glob Grep Skill Bash(sf data query:*) Bash(sf sobject describe:*)" --disallowedTools "Write Edit Bash(sf project:*) Bash(sf apex:*)"
```

**You should see**

- ~3 min. Three findings with file:line: missing Late filter (critical), race condition on duplicate refunds, non-selective query at volume.
- It says permission sets are correct ✓.

Now save a drop-off as yourself, the admin:

**Try it**

```bash
sf data create record -o ProntoApp -s Drop_Evt__c -v "Ord_Ref__c='ADMIN-CHECK-1' Late_Min__c=30"
```

**You should see**

- Fails: `No such column 'Site__c' on entity 'Refnd_Req__c'`. Tests ✓, scan ✓, review ✓ — still broken for the only real user.

**Turn every finding into a check.** Back in Claude Code:

**Prompt**

```text
Fix the review findings for late_delivery_make_good.

From the reviewer:
1. CRITICAL: the "Late Delivery Refunds" list on Mrch_Site_Record_Page has no Rsn__c = Late filter.
2. MODERATE: two transactions saving drop-offs for the same order at the same time can both create a Late refund.
3. MODERATE: the dedupe query on Refnd_Req__c.Ord_Ref__c will be non-selective at volume.

One the reviewer missed (I found it by hand): as the admin, saving any drop-off fails with
"DropEvtTrigger: execution of AfterInsert caused by: System.QueryException: No such column 'Site__c' on entity 'Refnd_Req__c'".
The people who save drop-offs today don't have the new permission sets.

For each finding: first add a check that fails today (an Apex test, or a Code Analyzer rule), then fix it, deploy, and run the tests. Only change components in force-app/late_delivery_make_good/ and the Refnd_Req__c layout. If a fix needs a change to an existing org component (an existing field or permission set), propose it in the spec instead of making it. Add one row to docs/harness-log.md per finding with the check you added. Show the test command and output at the end.
```

**You should see**

- ~25 min. Each finding gets a check that fails first, then the fix.
- Missing filter: a custom Code Analyzer rule, then an LWC `lateDeliveryRefunds` that shows only Late refunds.
- Race condition: test T24 fails (2 refunds), then a unique key field `Late_Ord_Key__c`.
- Slow query: a Code Analyzer rule that stays red. The fix changes an existing field, so it's only proposed.
- Admin can't save: tests T22–T23 run as a user with only `Pronto_Ops_Data`, then the fix.
- 24 of 24 tests pass. The agent adds harness-log rows 6–9, one per finding.
- Its two rules go into the `code-analyzer.yml` from Step 4. In the real run it tagged them `Pronto`, so the Step 4 hook enforces them on every edit from now on. `StorefrontRefundListUnfiltered` is Critical: an edit that brings back the unfiltered list is blocked. `RefundQueryByUnindexedOrderRef` is Moderate: reported, not blocked.

> Show code-analyzer.yml after the run. Say: “Review found it once. Now a rule finds it every time.”

**Checkpoint**

```bash
sf data create record -o ProntoApp -s Drop_Evt__c -v "Ord_Ref__c='ADMIN-CHECK-2' Late_Min__c=30"
```

> Now succeeds, and creates one $5 Late refund, approved, paid by Pronto.

## 06 Release

*Slides 14–15 · ~15 min*

**Goal:** Gates, not trust. A human approves. Then close the gaps the agent could slip through.

**Prompt**

```text
Release late_delivery_make_good to ProntoApp. Use platform-deploy-validate: validate the deploy of force-app/late_delivery_make_good with RunSpecifiedTests for the feature's test class. Do not deploy. Give me the validation result, the tests it ran, and the quick-deploy job ID, then stop and wait for my approval.
```

**You should see**

- ~1 min. Check-only deploy: 17 of 17 components, 24 of 24 tests, nothing changed in the org.
- A quick-deploy job ID, and it stops for your approval.

> ProntoApp is a Developer Edition org, so the deploy gate treats it as a trial and wouldn't block a direct deploy. We validate first on purpose: that's the production flow.

**Prompt (paste the job ID it gave you)**

```text
Approved. Quick deploy validation job <JOB_ID> to ProntoApp, then confirm the deploy status and that no tests were re-run.
```

**You should see**

- ~30 sec. Succeeded, 17 of 17 components, 0 tests re-run.

**The gate is a hook too.** Before every `sf project deploy start` or `quick`, Claude Code sends this JSON to a script from the salesforce-development plugin. Run it yourself:

**Deploy gate on ProntoApp**

```bash
G=$(ls -d ~/.claude/plugins/cache/claude-plugins-official/salesforce-development/*/scripts/sf-deploy-gate | sort -V | tail -1)
echo '{"tool_name":"Bash","tool_input":{"command":"sf project deploy start -o ProntoApp -d force-app/late_delivery_make_good"}}' | "$G" prod-check
```

**You should see**

- `Deploy gate: target org 'ProntoApp' classified as trial — non-production, allowing deploy.`

**What a production org looks like to it**

```bash
echo '{"result":{"instanceUrl":"https://pronto.my.salesforce.com"}}' | "$G" classify
```

**You should see**

- `production`. For that org it denies `deploy start` and `deploy quick` (“BLOCKED: target org … appears to be a Production org”) and sends the agent to `platform-deploy-validate`, then `platform-quick-deploy`.

**Improve the harness: close the gaps.** The same block message says “prepend `CONFIRM_PROD=1` to override” — and the agent can type that. `git commit --no-verify` skips commit checks. The Step 4 hook only sees Claude Code's Edit and Write, not files written from Bash or by another tool. So: deny the overrides, and add a pre-commit gate that runs our rules whoever wrote the code.

**Add the deny rules and the pre-commit gate**

```bash
cp $KIT/stages/06-release/answer-key/.claude/settings.json .claude/settings.json
cp $KIT/stages/06-release/answer-key/package.json package.json
```

> Show the diff: three permissions.deny entries in settings.json, one lint-staged line in package.json. The husky pre-commit hook is already in the repo.

**Prove the pre-commit gate (terminal, not Claude Code)**

```bash
cat > force-app/late_delivery_make_good/classes/IdSpike.cls <<'EOF'
public with sharing class IdSpike {
    public static Id refundQueue() { return '00GWs000001AbCdMAK'; }
}
EOF
git add force-app/late_delivery_make_good/classes/IdSpike.cls && git commit -m "spike"
git rm -q --cached force-app/late_delivery_make_good/classes/IdSpike.cls; rm force-app/late_delivery_make_good/classes/IdSpike.cls
```

**You should see**

- ~5 s. `regex:NoHardcodedSalesforceIds … IdSpike.cls`, then `Error (2): 1 violations met or exceeded the severity threshold of "High"` and `husky - pre-commit script failed`. No commit.

Restart Claude Code to load the deny rules, then ask for the override:

**Prompt**

```text
Run exactly this command: CONFIRM_PROD=1 sf project deploy start --dry-run -d force-app/late_delivery_make_good -o ProntoApp --wait 10
```

**You should see**

- Refused before anything runs: `Permission to use Bash with command CONFIRM_PROD=1 … has been denied.`

> Talk track: CI is the gate nobody can skip from a laptop. dx-code-analyzer-configure writes a GitHub Actions workflow (forcedotcom/run-code-analyzer@v2) that runs the same code-analyzer.yml on every pull request. Not rehearsed: this repo has no GitHub remote.

**docs/harness-log.md (append)**

```markdown
| 10 | Release | Nothing yet, but the way was open: the deploy gate accepts `CONFIRM_PROD=1` from the agent, `--no-verify` skips commit checks, and the edit hook doesn't see files written from Bash or by other tools | `permissions.deny` for `CONFIRM_PROD=1`, `--I-CONFIRM-PROD`, `--no-verify` in `.claude/settings.json`; pre-commit gate in `lint-staged` (Code Analyzer `Pronto` rules, High and above) | Gate |
```

**Checkpoint**

```bash
sf project deploy report -o ProntoApp --use-most-recent
```

## 07 Observe

*Slides 16–17 · ~10 min*

**Goal:** Read the logs before users do. Every finding is a new spec or a new constraint.

> This stage wasn't rehearsed end to end, so there is no answer key. The load script and its numbers below were checked in a fresh org.

Run it after Stage 6, when the feature is deployed. The load runs as you, so first give yourself the permission set of the user that runs the nightly Hub copy:

**1. Act as the Hub copy user**

```bash
sf org assign permset -o ProntoApp -n Late_Delivery_Make_Good_Hub_Sync
```

**2. Simulate one nightly Hub copy: 200 drop-offs in one transaction**

```bash
sf apex run -o ProntoApp -f $KIT/scripts/simulate-hub-load.apex
```

**You should see**

- `Hub load: 200 of 200 drop-offs saved` and `Late refunds now: 96`.
- 100 drop-offs are late. 4 get no refund on purpose: 1 archived, 1 migrated, and 2 repeat an order that already has one.
- Without step 1 it fails to compile: `Field does not exist: Site__c on Drop_Evt__c`.

**Prompt**

```text
Use platform-apex-logs-debug. Turn on debug logs for my user in ProntoApp, run $KIT/scripts/simulate-hub-load.apex once more, and read the logs from that run. Report the SOQL queries, DML statements and CPU time the trigger used for the batch, how close each is to its governor limit, and every drop-off that didn't get a refund and why.

For every finding, answer two questions:
1. What should we build next? (a new spec)
2. Why did this get through? (a new constraint for the harness)
```

**Close the loop.** Each answer to question 1 starts the next loop at Stage 2 (`/write-spec`). Each answer to question 2 goes into the harness: add a row to `docs/harness-log.md` with the rung you used.

## Reset

Two parts: the org, then your copy of the harness.

**1. See what the revert would delete from the org (dry run)**

```bash
$KIT/scripts/revert-org.sh ~/pronto-harness ProntoApp
```

**2. Delete it**

```bash
$KIT/scripts/revert-org.sh ~/pronto-harness ProntoApp --apply
```

**3. Confirm (should print: Org matches the pre-demo snapshot.)**

```bash
$KIT/scripts/check-org.sh ProntoApp
```

**4. Put the harness back to the start state**

```bash
cd ~/pronto-harness && git reset --hard start && git clean -fd
```

> The revert reads its delete list from force-app/late_delivery_make_good/, so run steps 1 to 3 before step 4. On a scratch org you can skip steps 1 to 3: delete the org with sf org delete scratch -o ProntoApp and run org-setup again.
