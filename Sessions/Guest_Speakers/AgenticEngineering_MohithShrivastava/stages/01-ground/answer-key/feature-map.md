# Feature map

One section per feature. Agents: update this file in the same change as the
feature. "Org only" means the metadata exists in the ProntoApp org but not in
this repo. Find it with metadata grounding; retrieve it only if you must change it.

---

## late_delivery_make_good — status: grounded (end of Step 1)

**Capability:** Diner care
**Folder:** `force-app/late_delivery_make_good/`
**Goal:** When a delivery is late, the diner gets money back without having to ask.
Ops sees late-delivery refunds on the storefront.

### Depends on (org only, found by grounding)

| Kind | API name | Meaning (from its description) |
|---|---|---|
| Object | `Drop_Evt__c` | Hand-off of an order to the diner, with proof and timing |
| Field | `Drop_Evt__c.Late_Min__c` | Minutes later than the time promised to the diner |
| Field | `Drop_Evt__c.Ord_Ref__c` | Order number that was handed over |
| Field | `Drop_Evt__c.Crr__c` | Courier who handed the order over |
| Object | `Refnd_Req__c` | A diner's request for money back on an order |
| Field | `Refnd_Req__c.Rsn__c` | Why — includes the value `Late` |
| Field | `Refnd_Req__c.Amt__c` / `Appr__c` / `Chrg_Back_Site__c` | Amount, approved, cost passed to the partner |
| Object | `Mrch_Site__c` | A storefront operated by a partner kitchen |
| Permission set | `Pronto_Ops_Data` | Existing grant on all three objects |

### Builds (decided in Step 2 — spec)

| Kind | Component | Test |
|---|---|---|
| _tbd_ | | |

### Open questions for the spec
- `Drop_Evt__c` has no link to a storefront. How do we know which storefront a late refund belongs to?
- How much is refunded, and does it need approval (`Appr__c`)?
- Who pays: when is `Chrg_Back_Site__c` set?
- One refund per order: what stops a second refund for the same `Ord_Ref__c`?
- Where does the 20-minute threshold live? (Hard rule: no hardcoded values.)

---

## restaurant_finder — status: live (org only)

**Capability:** Diner experience
Finds storefronts that are open now. Apex `FindOpenRestaurantsAction` (+ test),
permission set `Restaurant_Finder_Access`, MCP server definition `RestaurantFinderServer`.
Reads `Mrch_Site__c`, `Svc_Win__c`, `Gst_Fdbk__c`, all `WITH USER_MODE`.

## partner_health — status: live (org only)

**Capability:** Partner operations
Scores a partner's compliance and disputes. Apex `PartnerHealthAction` (+ test),
permission set `Partner_Health_Access`, MCP server definition `PartnerHealthServer`.
Reads `Mrch_Site__c`, `Lic_Doc__c`, `Hyg_Insp__c`, `Disp_Cs__c`, `Ctrct_Trm__c`, `Inv_Hdr__c`, all `WITH USER_MODE`.
