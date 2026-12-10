# Answer keys and captures

What the harness files looked like after each stage in a real run. The demo script copies from here when a step
is too long to run live, or when you want to compare.

| Stage | `answer-key/` | `captures/` |
|---|---|---|
| [01 Ground](01-ground/) | `ontology.yaml` and `feature-map.md` after grounding | `act0-ungrounded-answer.md`: what an agent with no org access invented. A dry run of both files |
| [02 Specify](02-specify/) | The finished spec, `late-delivery-make-good-spec.md`, and the updated `feature-map.md` | `write-spec-run-report.md`: how the 23-minute `/write-spec` run went |
| [04 Verify](04-verify/) | `code-analyzer.yml` with the blog's `NoHardcodedSalesforceIds` rule, the PostToolUse hook, and the `settings.json` that registers it | `deterministic-checks-rehearsal.md`: the rule, the hook and the gates, run for real |
| [06 Release](06-release/) | `settings.json` with `permissions.deny` for the gate overrides, and `package.json` with the Code Analyzer pre-commit gate | |

Stages 3, 5 and 7 have no answer key here. The end state of Build and Review is the feature in
[`../solution/`](../solution/); Observe is a guided exercise.
