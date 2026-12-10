# Recreate the Pronto demo org

The demo depends on an org with years of history: legacy objects with abbreviated names, whose meaning is only in
their descriptions. That metadata isn't in `pronto-harness/` on purpose (the agent has to find it in the org).
This folder recreates it.

```bash
./setup-org.sh <org-alias>
```

| Step | What it does |
|---|---|
| 1 | Deploys `force-app/`: 50 custom objects with about 1,100 fields, the `restaurant_finder` and `partner_health` features (4 Apex classes), and 4 permission sets |
| 2 | Assigns `Pronto_Ops_Data` to you, so you can see the Pronto fields |
| 3 | Loads 8 demo storefronts (`Mrch_Site__c`) from `data/Mrch_Site__c.json`, unless there are already some |
| 4 | Saves a baseline for `../scripts/check-org.sh` |

It's safe to run again. Tested on a fresh scratch org.

Worth a look before the demo:

| You'd say | The org says |
|---|---|
| restaurant | `Mrch_Site__c`, and a decoy, `Restaurant__c`, with no records |
| delivery / drop-off | `Drop_Evt__c` |
| minutes late | `Drop_Evt__c.Late_Min__c` |
| refund | `Refnd_Req__c` with `Rsn__c = 'Late'` |
| courier | `Crr_Prof__c` |

The schema was retrieved from the original demo org. It contains no records other than the 8 made-up storefronts.
