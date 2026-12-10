# Feature map

One section per feature. Agents: update this file in the same change as the
feature. "Org only" means the metadata exists in the ProntoApp org but not in
this repo. Find it with metadata grounding; retrieve it only if you must change it.

---

## late_delivery_make_good — status: new

**Capability:** Diner care
**Folder:** `force-app/late_delivery_make_good/`
**Goal:** When a delivery is late, the diner gets money back without having to ask.
Ops sees late-delivery refunds on the storefront.

### Depends on (org only)

| Kind | API name | Meaning (from its description) |
|---|---|---|

### Builds (decided in Step 2 — spec)

| Kind | Component | Test |
|---|---|---|

### Open questions for the spec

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
