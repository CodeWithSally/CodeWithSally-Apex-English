# Feature map

One section per feature. Agents: update this file in the same change as the
feature. "Org only" means the metadata exists in the ProntoApp org but not in
this repo. Find it with metadata grounding; retrieve it only if you must change it.

---

## late_delivery_make_good — status: built and deployed to ProntoApp (2026-12-10); Setup steps pending

**Capability:** Diner care
**Folder:** `force-app/late_delivery_make_good/`
**Goal:** When a delivery is late, the diner gets money back without having to ask.
Ops sees late-delivery refunds on the storefront.

### Depends on (org only)

Grounded in the ProntoApp org catalog on 2026-12-09. Migration/sync fields
(`Hub_*`, `Dq_*`, `Ext_Ref_*`, `Lgcy_Sts_Cd__c`, `Bi_Exp__c`, `Pii_Cls__c`) are
deliberately left out. The one exception is `Drop_Evt__c.Migr_Btch__c`, which is
read only to skip migrated drop-offs (user decision; `ontology.yaml` "migrated record").

| Kind | API name | Meaning (from its description) |
|---|---|---|
| Object | `Drop_Evt__c` | "The hand-off of an order to the diner at the door, with proof and timing." OWD ReadWrite. |
| Field | `Drop_Evt__c.Late_Min__c` | "Minutes later than the time promised to the diner." Number, precision 4, scale 0, optional. |
| Field | `Drop_Evt__c.Ord_Ref__c` | "Order number that was handed over." Text. |
| Field | `Drop_Evt__c.Drop_At__c` | "When the hand-off happened." Datetime. |
| Field | `Drop_Evt__c.Crr__c` | "Courier who handed the order over." Reference → `Crr_Prof__c`, optional. |
| Field | `Drop_Evt__c.Is_Arch__c` | "These hand-offs have been archived and are read only." Checkbox. |
| Field | `Drop_Evt__c.Migr_Btch__c` | "Migration batch that loaded these hand-offs into Salesforce." Text. Not blank = migrated → no refund. |
| Object | `Refnd_Req__c` | "A diner's request for money back on an order." OWD ReadWrite. |
| Field | `Refnd_Req__c.Ord_Ref__c` | "Order number being refunded." Text. |
| Field | `Refnd_Req__c.Rsn__c` | "Why the diner wants money back." Picklist: Cold, Late, Missing item, Never arrived, Wrong item. Use `Late`. |
| Field | `Refnd_Req__c.Amt__c` | "Amount requested." Currency. |
| Field | `Refnd_Req__c.Appr__c` | "Refund approved." Checkbox. |
| Field | `Refnd_Req__c.Chrg_Back_Site__c` | "The cost is passed on to the partner." Checkbox. |
| Object | `Mrch_Site__c` (label Merchant Site) | "A physical storefront operated by a partner kitchen. One partner can run several sites. Migrated from the Hub system in 2021; the Hub vendor code links a site back to its partner." OWD ReadWrite. Candidate for "restaurant"; see open question 1. |
| Object | `Crr_Prof__c` | "A courier who carries orders. Holds onboarding status and the vehicle they ride." OWD ReadWrite. |

**Searched, no match found in the org catalog** (not proof of absence):
- A lookup from `Refnd_Req__c` or `Drop_Evt__c` to `Mrch_Site__c`. The two objects share only the text `Ord_Ref__c`.
- A diner identifier (`Gst_Email__c`) on `Refnd_Req__c` or `Drop_Evt__c`.
- A field linking a `Refnd_Req__c` to the `Drop_Evt__c` that caused it.
- An order value in Salesforce. Orders live in the ordering platform (see `ontology.yaml`).
- Flows (filtered by trigger object), Apex triggers, or Apex classes on these objects.
- A Lightning record page (`Flexipage`) for `Mrch_Site__c`.
- The catalog does not cover custom metadata types or custom settings. Check for an existing late-threshold setting with SOQL.

**Not chosen:** `Restaurant__c`: "Object used to track and manage restaurant
information for the Pronto food delivery application." Its fields (`Image__c`
"Image representation or emoji for the restaurant", `Is_Popular__c`, `Rating__c`)
look like app-display data. No lookups to it were found. Standard `Refund`
is a Salesforce payments object, not Pronto's refund record.

### Data model today (relationships that exist in the org)

```mermaid
%%{init: {"flowchart": {"nodeSpacing": 60, "rankSpacing": 60}} }%%
flowchart LR
    subgraph legend["LEGEND"]
        direction LR
        L_CUST["Custom object [CUST]"]
        L_LK["─── LK (Lookup)"]
    end

    subgraph cust["CUSTOM OBJECTS (ProntoApp)"]
        Crr["Crr_Prof__c<br/>courier<br/>OWD:ReadWrite"]
        Drop["Drop_Evt__c<br/>drop-off<br/>Ord_Ref__c · Late_Min__c · Drop_At__c<br/>OWD:ReadWrite"]
        Refnd["Refnd_Req__c<br/>refund<br/>Ord_Ref__c · Rsn__c · Amt__c · Appr__c<br/>OWD:ReadWrite"]
        Site["Mrch_Site__c<br/>storefront<br/>OWD:ReadWrite"]
    end

    Crr -->|"LK · Crr__c"| Drop

    style Crr fill:#fed7aa,stroke:#c2410c,color:#1f2937
    style Drop fill:#fed7aa,stroke:#c2410c,color:#1f2937
    style Refnd fill:#fed7aa,stroke:#c2410c,color:#1f2937
    style Site fill:#fed7aa,stroke:#c2410c,color:#1f2937
    style L_CUST fill:#fed7aa,stroke:#c2410c,color:#1f2937
    style L_LK fill:#f8fafc,stroke:#334155,color:#1f2937
    style legend fill:#f8fafc,stroke:#334155,stroke-dasharray:5
    style cust fill:#fff7ed,stroke:#c2410c,stroke-dasharray:5
```

`Refnd_Req__c` and `Mrch_Site__c` have no relationship to any object here.
`Drop_Evt__c` and `Refnd_Req__c` share only a text order number (`Ord_Ref__c`),
which is not a relationship. `Crr__c` is drawn as a lookup because it is nillable
and not required (inferred, not stated by the catalog).

### Builds (decided in Step 2 — spec; deployed 2026-12-10)

Spec: [`docs/specs/late-delivery-make-good-spec.md`](specs/late-delivery-make-good-spec.md)
(15 changes: 14 Create, 1 Update). The open questions below are answered in its Section 8;
build results and differences from the spec are in its Section 10.

Source: everything in `force-app/late_delivery_make_good/` except the layout, which
is org metadata this feature changes and lives in `force-app/main/default/layouts/`.
All 14 components deployed (Deploy ID `0AfWs00001fILlsKAG`). Verified 2026-12-10
(spec Section 10, "Verification"): Apex classes redeployed (Deploy ID `0AfWs00001fIRJNKA4`, adds
`LateDeliveryTestData`); `LateDeliveryRefundServiceTest` 21/21 pass, 100% coverage of the service
and trigger; Code Analyzer 0 violations; ApexGuru 0 violations.

**Review fixes (2026-12-10, spec Section 11):** deployed (Deploy ID `0AfWs00001fISP7KAO`);
`LateDeliveryRefundServiceTest` 24/24 pass; `lateDeliveryRefunds` Jest 4/4 pass.
- Storefront list now filters `Rsn__c = Late` through the `lateDeliveryRefunds` LWC (replaces the
  unfiltered Dynamic Related List).
- One automatic `Late` refund per order even across concurrent saves (unique `Refnd_Req__c.Late_Ord_Key__c`).
- Drop-off saves by `Pronto_Ops_Data`-only users (the System Administrator today) work again. They
  don't fill a blank refund storefront.
- **Open:** the dedupe query is still non-selective at volume. It needs `Refnd_Req__c.Ord_Ref__c`
  indexed (spec proposal P6, an existing field). The Code Analyzer rule `RefundQueryByUnindexedOrderRef`
  stays red until then.

**Not done yet (Setup steps owned by the user):**
- Assign `Late_Delivery_Make_Good_Hub_Sync` to the Hub nightly copy user before the next copy, so
  the copy can set `Drop_Evt__c.Site__c` and fill storefronts on existing refunds.
- Assign `Late_Delivery_Make_Good_Ops` to ops users (they need it to see the storefront list).
- Activate `Mrch_Site_Record_Page` (no App Builder filter step any more).
- Decide spec proposals P6 (index `Ord_Ref__c`) and P7 (Read on `Refnd_Req__c.Site__c` in `Pronto_Ops_Data`).

| Kind | Component | Test |
|---|---|---|
| CustomField (Create) | `Drop_Evt__c.Site__c` — lookup to `Mrch_Site__c`, set by the nightly Hub copy | T1, T11, M3 |
| CustomField (Create) | `Refnd_Req__c.Site__c` — lookup to `Mrch_Site__c` | T1, T11, T12, M1 |
| CustomObject (Create) | `Late_Refund_Tier__mdt` | T2, T15, M2 |
| CustomField (Create) | `Late_Refund_Tier__mdt.Over_Min__c` | T2, M2 |
| CustomField (Create) | `Late_Refund_Tier__mdt.Amt__c` | T2, M2 |
| CustomMetadata (Create) | `Late_Refund_Tier.Over_20_Min` (> 20 min → 5.00) | M2 |
| CustomMetadata (Create) | `Late_Refund_Tier.Over_40_Min` (> 40 min → 10.00) | M2 |
| ApexClass (Create) | `LateDeliveryRefundService` | `LateDeliveryRefundServiceTest` T1–T21 |
| ApexTrigger (Create) | `DropEvtTrigger` (after insert, after update on `Drop_Evt__c`) | `LateDeliveryRefundServiceTest` |
| ApexClass (Create) | `LateDeliveryRefundServiceTest` | — |
| ApexClass (Create) | `LateDeliveryTestData` (test fixtures) | — |
| FlexiPage (Create) | `Mrch_Site_Record_Page` (sidebar: `lateDeliveryRefunds`) | Code Analyzer `StorefrontRefundListUnfiltered`, M1 |
| LightningComponentBundle (Create) | `lateDeliveryRefunds` — refunds by storefront, `Rsn__c = Late`, UI API | Jest `lateDeliveryRefunds.test.js`, M1 |
| CustomField (Create) | `Refnd_Req__c.Late_Ord_Key__c` — unique key on automatic Late refunds | T24 |
| ApexClass (Create) | `LateDeliveryRefundWriter` — system-mode writes, failure reporting | T19, T24 |
| Layout (Update) | `Refnd_Req__c-Refnd Req Layout` (add `Site__c`) | M1 |
| PermissionSet (Create) | `Late_Delivery_Make_Good_Ops` | T18, M1 |
| PermissionSet (Create) | `Late_Delivery_Make_Good_Hub_Sync` | T16, T17, M3 |

### Open questions for the spec

1. **Which object is "the restaurant"?** `Mrch_Site__c` (recommended; the goal says
   "storefront", and `restaurant_finder` and `partner_health` use it) or `Restaurant__c`?
2. **How does a refund find its storefront?** Nothing links `Refnd_Req__c` or `Drop_Evt__c`
   to `Mrch_Site__c`. Do we add `Refnd_Req__c.Site__c` (the org's naming pattern for
   storefront lookups)? If so, where does the value come from? A drop-off has no storefront either.
3. **Does the refund need to identify the diner?** Diners are identified by `Gst_Email__c`,
   which `Refnd_Req__c` lacks. Is `Ord_Ref__c` enough for the ordering platform to pay out?
4. **What is `Amt__c` for an automatic refund?** Salesforce has no order value. Is it a flat
   amount, a tiered amount by minutes late, or supplied by the source system?
5. **Is it approved on creation?** Should `Appr__c` be true, or does it go through the normal approval?
6. **Who pays?** Should `Chrg_Back_Site__c` be false (lateness is on the courier side), or
   does it depend on the cause?
7. **How do we prevent duplicates?** One automatic refund per drop-off. How do we tell an
   automatic `Late` refund from one a diner filed, and stop both being paid for the same
   order? Do we need a link from `Refnd_Req__c` to `Drop_Evt__c`?
8. **When does it fire?** On insert of `Drop_Evt__c` only, or also when `Late_Min__c` is set
   or changed later? How do drop-offs arrive (real time or the nightly Hub copy), and at what volume?
9. **Which records are in scope?** Exclude archived (`Is_Arch__c`) and historical or migrated
   drop-offs? Skip when `Late_Min__c` is blank?
10. **Threshold:** "more than 20" means `Late_Min__c > 20`. Store 20 in Custom Metadata so ops
    can change it? Check first whether a setting already exists (the catalog can't see custom metadata).
11. **Storefront page:** `Mrch_Site__c` has no Lightning record page in the catalog. Which page
    and app gets the related list or component, and which permission set grants ops read access
    to `Refnd_Req__c`?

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
