# End state: after all seven stages

The finished feature and the final harness, laid out like `pronto-harness/`. To see the end state in your copy:

```bash
rsync -a --exclude README.md $KIT/solution/ ~/pronto-harness/
```

| Path | What changed from the start state |
|---|---|
| `force-app/late_delivery_make_good/` | The feature: `DropEvtTrigger`, `LateDeliveryRefundService` and `LateDeliveryRefundWriter`, tests (24 methods), `Late_Refund_Tier__mdt` with two tiers, three fields, two permission sets, the `lateDeliveryRefunds` LWC (with a Jest test), and the storefront record page |
| `force-app/main/default/layouts/` | The `Refnd_Req__c` layout, with the new fields |
| `docs/specs/late-delivery-make-good-spec.md` | The spec, kept in step with what was built |
| `docs/harness-log.md` | Ten harness improvements, one per row, with the rung each used |
| `AGENTS.md`, `ontology.yaml` | The rules and terms added along the way |
| `code-analyzer.yml` | `NoHardcodedSalesforceIds` (Stage 4), `StorefrontRefundListUnfiltered` and `RefundQueryByUnindexedOrderRef` (Stage 5) |
| `.claude/settings.json`, `.claude/hooks/` | The edit hook (Stage 4) and the `permissions.deny` rules (Stage 6) |
| `package.json` | The Code Analyzer pre-commit gate (Stage 6) |

Tested in a fresh scratch org set up with `org-setup/`: the deploy succeeds with 41 of 41 Apex tests (including the
two existing features), the LWC Jest test passes, and the pre-commit gate blocks a commit with a hardcoded Id.
`RefundQueryByUnindexedOrderRef` still reports one Moderate violation. That's by design: the fix needs an index on
an existing field (harness log row 8).
