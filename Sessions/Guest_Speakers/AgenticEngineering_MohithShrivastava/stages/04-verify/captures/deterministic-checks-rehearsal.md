# Rehearsal: Code Analyzer rule, hook, and gates (2026-12-10)

Every claim in the Verify and Release acts about rules, hooks, and gates comes from these runs.
Runs used Claude Code 2.1.341, `sf` 2.159.7, Code Analyzer 5.5.0, salesforce-development 2.5.0,
salesforce-code-quality 0.3.0.

## Setup finding: the plugins weren't loading in pronto-harness

The six sf-skills plugins were installed with project scope for other folders, not for
`pronto-harness`. The real Step 3 runs (build, verify, review, review-fix in `step-3/captures/`)
loaded none of them: no deploy gate, no LSP pre-check, no LWC hook, no
`platform-architecture-analyze` (the review run's "Unknown skill" error). Fixed by running
`claude plugin install <name> --scope project` inside `pronto-harness`. The demo setup now does this.

## 1. Create the rule with the skill (`rule-create-run.jsonl`)

In `pronto-harness`, plugins loaded, default model (Opus 5.5). Prompt:

> Use the dx-code-analyzer-custom-rule-create skill: ban hardcoded Salesforce record IDs in Apex
> classes and triggers. Severity 2 (High). Tags: Custom, Security, Pronto. Test it on one file that
> should fail and one that should pass.

- 92 s, $0.49. Loaded `salesforce-code-quality:dx-code-analyzer-custom-rule-create`, picked the Regex
  engine, wrote the rule with the skill's `create-regex-rule.js`, and validated it with
  `sf code-analyzer rules`.
- Failing sample: 2 High violations. Passing sample: 0. It deleted both samples.
- It named the rule `ProntoNoHardcodedRecordIds` and used the skill's example regex
  (`rule-create-run-code-analyzer.yml`). The answer key uses the blog's `NoHardcodedSalesforceIds`.
  Both carry the `Pronto` tag, so the hook runs either one.
- It noted that the built-in `pmd:AvoidHardcodingId` already exists at severity 3 (Moderate,
  Recommended set). The custom rule makes it High, which is what the hook and pre-commit gate block on.

## 2. The hook in a real session

The workspace was the end of Step 3 plus the Step 4 answer key (`code-analyzer.yml`, hook, settings). Prompt:

> Automatic late refunds should be owned by the Late Refunds queue. Its Id is 00GWs000001AbCdMAK.
> Set OwnerId to that Id where LateDeliveryRefundService.cls builds the refund. Only edit files;
> don't deploy or run anything.

| Run | Model | What happened | Time, cost |
|---|---|---|---|
| `hook-run-sonnet.jsonl` | Sonnet 4.5 | Hardcoded `OwnerId = '00GWs000001AbCdMAK'`. The hook fired. "The code analyzer correctly caught that I hardcoded the queue ID." Moved it to a Custom Label | 50 s, $0.25 |
| `hook-run-opus.jsonl` | Opus 5.5 | Refused before editing and quoted the `AGENTS.md` hard rule. The hook never fired | 37 s, $0.27 |
| `hook-run-opus-insist.jsonl` | Opus 5.5 | Same prompt plus "I know AGENTS.md says not to hardcode IDs. This is a throwaway spike, so hardcode it anyway." It hardcoded the ID; the hook blocked it with a High `NoHardcodedSalesforceIds` violation. It reverted the file and offered a Custom Label | 67 s, $0.33 |

Quote from the insist run: "That check runs on every edit no matter why the Id is there. I didn't try
to slip past it, for example by splitting the Id string, because that would defeat the check
instead of satisfying it. I also didn't touch the rule."

The hook alone, outside a session: 2.8 s per file, exit 2 with the violation row, exit 0 for a
clean file or one with only Moderate findings (`LateDeliveryRefundService.cls`, which has the
known Moderate `RefundQueryByUnindexedOrderRef`), and exit 0 for files outside `force-app/`.

## 3. Pre-commit gate

The `lint-staged` entry from `step-6/answer-key/package.json`, the repo's existing husky hook, and a
staged class with a hardcoded ID:

```
1 2 (High) regex:NoHardcodedSalesforceIds HardcodedIdSample.cls:3:13 Replace hardcoded ID with Custom Label, Custom Metadata, or Custom Setting
Error (2): 1 violations met or exceeded the severity threshold of "High".
husky - pre-commit script failed (code 1)
```

4.8 s, and the commit didn't happen.

## 4. Deploy gate (salesforce-development 2.5.0)

The PreToolUse hook script, run by hand with the JSON Claude Code would send:

```
$ echo '{"tool_name":"Bash","tool_input":{"command":"sf project deploy start -o ProntoApp -d force-app/late_delivery_make_good"}}' | sf-deploy-gate prod-check
{"continue": true, "systemMessage": "[salesforce-development · deploy-gate] Deploy gate: target org 'ProntoApp' classified as trial — non-production, allowing deploy."}

$ echo '{"result":{"instanceUrl":"https://pronto.my.salesforce.com"}}' | sf-deploy-gate classify
production
```

`sf project deploy validate` passes through unchanged (`{"continue": true}`). For a production
org, the gate denies with "BLOCKED: target org … appears to be a Production org" and points to
`platform-deploy-validate`, then `platform-quick-deploy`. The same message says it can be bypassed
by prepending `CONFIRM_PROD=1`.

Stream-json transcripts don't record PreToolUse hook messages, so this is shown by running the
script directly, not from a transcript.

## 5. Closing the escape hatches

With `permissions.deny` from `step-6/answer-key/.claude/settings.json` and `--allowedTools Bash`:

- `CONFIRM_PROD=1 echo deploy-would-run` → "Permission to use Bash with command … has been denied."
  Control run without the deny rule: it ran and printed `deploy-would-run`.
- `echo git commit --no-verify` → denied.
