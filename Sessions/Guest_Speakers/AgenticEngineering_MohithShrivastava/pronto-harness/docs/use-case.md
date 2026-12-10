# Use case: Late Delivery Make-Good

## The business problem

Pronto delivers food from partner kitchens in Seattle. When an order arrives
late, the diner has to contact support and ask for money back. Support creates
the refund by hand, and partners argue about who pays.

**Feature:** when a courier marks a drop-off more than 20 minutes late, Pronto
creates a refund request for the diner automatically. Ops sees every
late-delivery refund on the storefront's record page.

## Why this org makes a good demo

The ProntoApp org looks like an org with years of history. Its objects have
legacy abbreviated names, and their meaning is only in the descriptions:

| You'd say | The org says |
|---|---|
| restaurant | `Mrch_Site__c` (and a decoy, `Restaurant__c`, with no records) |
| delivery / drop-off | `Drop_Evt__c` |
| minutes late | `Drop_Evt__c.Late_Min__c` |
| refund | `Refnd_Req__c` with `Rsn__c = 'Late'` |
| courier | `Crr_Prof__c` |

An agent that only sees the repo invents new objects. An agent with grounding
finds the right ones, but can still pick the decoy. The ontology fixes that.

## One feature, seven stages

| # | Stage | What we do with this feature | Harness improvement we expect to make |
|---|---|---|---|
| 1 | Ground | Find the existing objects by meaning, write the feature map and ERD | Add `restaurant` to `ontology.yaml` after the agent picks `Restaurant__c` |
| 2 | Specify | Interview → one-page spec: threshold, amount, approval, who pays, one refund per order, how a drop-off links to a storefront | Add the missing decision topic to the spec template |
| 3 | Build | Custom Metadata for the threshold, Apex trigger handler on `Drop_Evt__c`, LWC on `Mrch_Site__c`, permission set; parallel subagents | Give each subagent only the schema and standards it needs |
| 4 | Verify | Bulk Apex tests (200 drop-offs), Code Analyzer, LWC accessibility, hooks | Every escaped bug becomes a test or rule |
| 5 | Review | Separate read-only reviewer agent. Expected find: `WITH USER_MODE` query on fields the permission set doesn't grant | Turn the finding into a check |
| 6 | Release | Validate deploy, then quick deploy after human approval | Move late failures earlier |
| 7 | Observe | Debug logs and tracing on real drop-offs | New spec or new constraint |

The detail for each stage is decided when we get there.
