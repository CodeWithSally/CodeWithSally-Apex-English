# Implementation spec — Late Delivery Make-Good

> When a courier drops off an order more than 20 minutes late, create one approved, Pronto-paid refund for the order automatically, and show late-delivery refunds on the storefront's record page for Pronto ops users.

_Based on the requirement, metadata grounding results, and read-only org queries where noted. Assumptions and missing evidence are identified below._

> **Build status (2026-12-10): built and deployed to `ProntoApp`; review fixes deployed (Deploy ID `0AfWs00001fISP7KAO`); `LateDeliveryRefundServiceTest` 24/24 passing (Section 11).** Source is in `force-app/late_delivery_make_good/` (layout in `force-app/main/default/layouts/`). Differences found while building are marked **Build note** below and summarized in Section 10. Review findings and their fixes are marked **Review fix** and summarized in Section 11. Permission set assignments and record page activation are left to the user (Section 8, decisions 2, 4, 5).

---

## 1. The requirement

When a `Drop_Evt__c` (drop-off) is saved with `Late_Min__c` above an ops-editable threshold, create one `Refnd_Req__c` (refund) with `Rsn__c = 'Late'` for that order number, with a tiered amount, approved and paid by Pronto. Ops see these refunds on the `Mrch_Site__c` (storefront) record page. The user's answers fixed the scope (*user decision*): "restaurant" means `Mrch_Site__c`; $5 for 21 to 40 minutes late and $10 for more than 40, with amounts and threshold changeable without a deployment; `Appr__c = true`; `Chrg_Back_Site__c = false`; the nightly Hub copy sends the storefront for each drop-off; at most one `Late` refund per order number; archived and migrated drop-offs never get a refund. The request contained no deploy, data-change, or credential instruction.

| # | Responsibility | Trigger | Where it lives |
| --- | --- | --- | --- |
| 1 | Hold the threshold and refund amounts so ops can change them without a deployment | Read on every drop-off save | `Late_Refund_Tier__mdt` and its records `Late_Refund_Tier.Over_20_Min`, `Late_Refund_Tier.Over_40_Min` |
| 2 | Record which storefront each drop-off came from | Nightly Hub copy writes the drop-off | `Drop_Evt__c.Site__c` (set by the Hub copy) |
| 3 | Create one approved, Pronto-paid `Late` refund for each qualifying drop-off, skipping archived and migrated drop-offs and orders that already have a `Late` refund | After insert and after update of `Drop_Evt__c` | `DropEvtTrigger` → `LateDeliveryRefundService` |
| 4 | Link each late refund to its storefront | Same transaction as responsibility 3 | `Refnd_Req__c.Site__c`, set by `LateDeliveryRefundService` |
| 5 | Show late-delivery refunds on the storefront record page | Ops user opens a `Mrch_Site__c` record | `Mrch_Site_Record_Page` with the `lateDeliveryRefunds` LWC (UI API, filtered on `Rsn__c = Late`). **Review fix:** replaces the Dynamic Related List, whose filter could not be deployed (Section 11) |
| 6 | Give ops users and the Hub copy user the access these pieces need | Permission set assignment (Setup step) | `Late_Delivery_Make_Good_Ops`, `Late_Delivery_Make_Good_Hub_Sync` |

## 2. Grounding — reuse before building

Target org: `ProntoApp` (Developer Edition, not a sandbox). API version: `69.0` (`sfdx-project.json` `sourceApiVersion` and org `apiVersion`). The metadata grounding MCP server points to the same org: every identifier it returned starts with the same org ID. _verified by org query_

**Objects and fields reused**

- **`Drop_Evt__c`** (CustomObject) — "The hand-off of an order to the diner at the door, with proof and timing." Internal sharing `ReadWrite`, external `Private`. **0 records.** _verified by org query_
  - `Drop_Evt__c.Late_Min__c` — "Minutes later than the time promised to the diner." Number (`double`, precision 4, scale 0), nillable. _verified by org query_
  - `Drop_Evt__c.Ord_Ref__c` — "Order number that was handed over." Text(255), nillable, not unique, not external ID, so not indexed. _verified by org query_
  - `Drop_Evt__c.Is_Arch__c` — "These hand-offs have been archived and are read only." Checkbox, default false. _verified by org query_
  - `Drop_Evt__c.Migr_Btch__c` — "Migration batch that loaded these hand-offs into Salesforce." Text(255). Used only to exclude migrated drop-offs (see Section 8, open decision 1). _verified by org query_
  - `Drop_Evt__c.Hub_Sync_Dt__c` — "Last time the nightly job copied these hand-offs from Hub." This is the evidence that drop-offs arrive through a nightly Hub copy. _verified by org query_
  - The complete custom field list (Tooling `CustomField`, 24 fields) has no lookup to `Mrch_Site__c` and no diner identifier. _verified by org query_
- **`Refnd_Req__c`** (CustomObject) — "A diner's request for money back on an order." Internal sharing `ReadWrite`, external `Private`. **0 records.** _verified by org query_
  - `Refnd_Req__c.Ord_Ref__c` — "Order number being refunded." Text(255), not unique, not external ID. _verified by org query_
  - `Refnd_Req__c.Rsn__c` — "Why the diner wants money back." Picklist: `Missing item`, `Wrong item`, `Late`, `Cold`, `Never arrived` (all active). _verified by org query_
  - `Refnd_Req__c.Amt__c` — "Amount requested." Currency(16,2). _verified by org query_
  - `Refnd_Req__c.Appr__c` — "Refund approved." Checkbox, default false. _verified by org query_
  - `Refnd_Req__c.Chrg_Back_Site__c` — "The cost is passed on to the partner." Checkbox, default false. _verified by org query_
  - `Refnd_Req__c.Name` is a Text(80) name field, not an auto-number. _verified by org query_
  - The complete custom field list (24 fields) has no lookup to `Mrch_Site__c`, no link to `Drop_Evt__c`, and no diner identifier (`Gst_Email__c`). _verified by org query_
- **`Mrch_Site__c`** (CustomObject, label "Merchant Site") — "A physical storefront operated by a partner kitchen. One partner can run several sites. Migrated from the Hub system in 2021; the Hub vendor code links a site back to its partner." Internal sharing `ReadWrite`. 8 records. _verified by org query_ (description _reported by metadata grounding_ and _verified by project file_ `docs/feature-map.md`)
  - 18 child objects already point to it with a lookup named `Site__c` and relationship names `<Object>_Site__r` (for example `Disp_Cs__c.Site__c` → `Disp_Cs_Site__r`, `Gst_Fdbk__c.Site__c` → `Gst_Fdbk_Site__r`). The new lookups follow this pattern. _verified by org query_
  - No custom field on `Mrch_Site__c` is an external ID (`Hub_Id__c`, "Record ID in the old Hub system, kept so these sites can be traced back after the 2021 migration.", is plain text). _verified by org query_
- **`Mrch_Site__c-Merchant Site Layout`** (Layout) — the only layout on `Mrch_Site__c`. _verified by org query_
- **`Refnd_Req__c-Refnd Req Layout`** (Layout) — the only layout on `Refnd_Req__c`. _verified by org query_
- **`Pronto_Ops_Data`** (PermissionSet) — "Read and edit access to Pronto operations data migrated from the Hub system." Grants Create, Read, Edit, Delete, and View All Records on `Drop_Evt__c`, `Refnd_Req__c`, and `Mrch_Site__c`, and Read/Edit on their business fields. It holds 49 object permission rows and 1,116 field permission rows, so it is broad and is not widened. Assigned to 1 active user (System Administrator profile). _verified by org query_
- **`ontology.yaml`** terms `storefront`, `drop-off`, `late delivery`, `refund`, `order`, `customer` (diner context). The `restaurant` term is `unresolved` there; the user resolved it to `Mrch_Site__c`. _verified by project file_
- **`restaurant_finder`, `partner_health`** features — their Apex reads `Mrch_Site__c` `with sharing` and `WITH USER_MODE`, which is the pattern this spec follows. _verified by project file_ `docs/feature-map.md`; class bodies _verified by org query_

**Absence checks the design rests on** (each _verified by org query_):

- **Automation on `Drop_Evt__c`, `Refnd_Req__c`, `Mrch_Site__c`:** no Apex triggers in the whole org (Tooling `ApexTrigger` returns 0 rows). No flows on the three objects (`FlowDefinitionView` by `TriggerObjectOrEventId`). No validation rules, workflow rules, approval processes (`ProcessDefinition`), or duplicate rules on `Drop_Evt__c` or `Refnd_Req__c`.
- **Readers and writers:** no unmanaged Apex class body mentions `Drop_Evt__c` or `Refnd_Req__c` (9 classes searched). `MetadataComponentDependency` returns no references to either object. The only writer of these objects today is outside the org: the nightly Hub copy and manual entry.
- **Configuration:** the org has no custom metadata types (`sf sobject list --sobject all` lists no `__mdt`), no custom settings (`EntityDefinition.IsCustomSetting = true` returns 0 rows), and no custom labels whose names contain "Late" or "Refund". Grounding search for a late or refund setting (`SObject`, subtypes `CustomMetadataType`, `CustomSetting`) found no match in the org catalog.
- **UI:** no Lightning record pages (Tooling `FlexiPage`, `Type = 'RecordPage'`, 0 rows), so `Mrch_Site__c` uses the system default page built from its layout. No unmanaged LWC or Aura bundles. No tabs for `Mrch_Site__c`, `Refnd_Req__c`, or `Drop_Evt__c` (`TabDefinition`).
- **Users:** the only active human user has the System Administrator profile. The other active users are the Salesforce Cloud Integration User, Analytics Cloud users, a Chatter Free user, and Automated Process users. No user dedicated to the Hub copy and no ops users exist today.
- **Field access:** the System Administrator profile has no `FieldPermissions` rows on the business fields of the three objects. The only holders of field access are `Pronto_Ops_Data` (Read/Edit), `sfdc_a360_sfcrm_data_extract` (Read), `Partner_Health_Access` and `Restaurant_Finder_Access` (Read, `Mrch_Site__c` only).

Candidates examined and rejected: `Restaurant__c` — "Object used to track and manage restaurant information for the Pronto food delivery application.", 0 records, no lookups to it; the user chose `Mrch_Site__c`. Standard `Refund` — a Salesforce payments object, not Pronto's refund record (`ontology.yaml`). `Rte_Pln__c`, `Crr_Incdt__c`, `Ref_Bns__c` — returned by grounding for "drop-off" and "refund" but describe route plans, road incidents, and referral credit. `Pronto_Ops_Data` as the grant vehicle — too broad to widen.

Evidence sources: `sf org display`; `sf sobject list` (custom and all); `sf sobject describe` on `Drop_Evt__c`, `Refnd_Req__c`, `Mrch_Site__c`; Tooling `CustomField` (complete field lists and descriptions), `ApexTrigger`, `ApexClass` bodies, `ValidationRule`, `WorkflowRule`, `FlexiPage`, `Layout`, `LightningComponentBundle`, `AuraDefinitionBundle`, `MetadataComponentDependency`, `ExternalString`; standard `FlowDefinitionView`, `ProcessDefinition`, `DuplicateRule`, `EntityDefinition`, `TabDefinition`, `PermissionSet`, `PermissionSetAssignment`, `ObjectPermissions`, `FieldPermissions`, `Profile`, `UserRole`, `User` (aggregate), `Organization`; record counts on the three objects and `Restaurant__c`. Metadata grounding: `describe_metadata` (`SObject`, `SObjectField`); `search_metadata` on `SObject` (drop-off, refund, late threshold settings), `SObjectField` inside `Drop_Evt__c` and `Refnd_Req__c`, and `SObjectField` filtered to `type = reference` for storefront lookups.

## 3. Architecture

```mermaid
flowchart LR
  hub["Nightly Hub copy (existing, outside Salesforce)"] -->|"insert / update, sets Site__c"| drop["Drop_Evt__c (existing) + Site__c (new)"]
  drop -->|"after insert, after update"| trg["DropEvtTrigger (new)"]
  trg -->|"calls"| svc["LateDeliveryRefundService (new)"]
  tier["Late_Refund_Tier__mdt + 2 records (new)"] -->|"getAll()"| svc
  svc -->|"SOQL WITH USER_MODE: Late refunds by Ord_Ref__c"| ref["Refnd_Req__c (existing) + Site__c (new)"]
  svc -->|"insert refund; fill blank Site__c (system mode)"| ref
  ref -->|"Site__c lookup"| site["Mrch_Site__c (existing)"]
  page["Mrch_Site_Record_Page (new)"] -->|"Dynamic Related List: Rsn__c = Late"| ref
  ops["Pronto ops users + Late_Delivery_Make_Good_Ops (new)"] -->|"open storefront"| page
```

Why the pieces are drawn this way:

1. **Nightly Hub copy → `Drop_Evt__c`.** Drop-offs arrive from the Hub nightly job (`Hub_Sync_Dt__c` description, _verified by org query_). The user said the copy can send the storefront (*user decision*), so it fills the new `Drop_Evt__c.Site__c`. The Hub mapping change happens outside Salesforce (Section 8, open decision 3).
2. **Apex trigger instead of a record-triggered flow.** The org has no automation on `Drop_Evt__c` (_verified by org query_), so nothing conflicts. Apex is chosen over a flow for three reasons: (a) "one `Late` refund per order number" must hold *inside* a nightly batch, where two drop-offs in the same 200-record chunk can carry the same order number; a flow's Get Records runs before any of the chunk's creates, so it would create two refunds. (b) Tier selection over a variable number of custom metadata records is a loop with a comparison, which is simpler and cheaper in Apex. (c) Errors must be mapped back to the exact drop-off (`addError`) so that the Hub copy sees which records failed. `docs/use-case.md` also plans "Apex trigger handler on `Drop_Evt__c`" (_verified by project file_). The trigger holds no logic; `LateDeliveryRefundService` holds all logic for this object and event.
3. **`Late_Refund_Tier__mdt`.** No setting exists (_verified by org query_). Custom metadata records can be edited in Setup without a deployment, which meets "change the amounts and the threshold without a deployment" (*user decision*). The service reads them with `Late_Refund_Tier__mdt.getAll()`, which uses no SOQL query. The threshold is the lowest `Over_Min__c`, so there is one source of truth for threshold and amounts.
4. **Dedupe query `WITH USER_MODE`; writes in system mode.** `AGENTS.md` requires `WITH USER_MODE` on all SOQL (_verified by project file_). Refund insert and `Site__c` fill use `AccessLevel.SYSTEM_MODE` so that the Hub copy user needs no Create on refunds and no Edit on `Appr__c` or `Amt__c` (Section 6).
5. **`Refnd_Req__c.Site__c` → `Mrch_Site__c`.** Nothing links refunds to storefronts today (_verified by org query_). A lookup named `Site__c` follows the 18 existing storefront lookups.
6. **`Mrch_Site_Record_Page`.** A layout related list cannot filter by `Rsn__c`, and the requirement asks for *late-delivery* refunds only. The standard Dynamic Related List – Single component filters on a picklist value without code, so no LWC is needed. No record page exists today (_verified by org query_); activation is a Setup step.

## 4. Metadata changes

**Data model**

- **Create `Drop_Evt__c.Site__c`** — CustomField, Lookup(`Mrch_Site__c`). Label "Site". Description "Storefront the order was picked up from. Sent by the nightly Hub copy." Not required. Delete constraint `SetNull`. Relationship name `Drop_Evt_Site`, relationship label "Drop Evts". Set only by the Hub copy (*user decision*); no layout placement (integration-only field; see Section 8, proposal P4).
- **Create `Refnd_Req__c.Site__c`** — CustomField, Lookup(`Mrch_Site__c`). Label "Site". Description "Storefront the refunded order came from. Set automatically for late-delivery refunds." Not required. Delete constraint `SetNull`. Relationship name `Refnd_Req_Site`, relationship label "Refund Requests". Drives the storefront related list.
- **Create `Late_Refund_Tier__mdt`** — CustomObject (custom metadata type). Label "Late Refund Tier", plural "Late Refund Tiers". Description "One row per refund tier for late drop-offs. A drop-off more than Over_Min__c minutes late gets Amt__c; the highest matching tier wins. The lowest Over_Min__c is the late threshold. Edit records in Setup; no deployment needed." Visibility `Public`.
- **Create `Late_Refund_Tier__mdt.Over_Min__c`** — CustomField, Number(4,0), required. Label "Over Minutes Late". Description "The tier applies when Drop_Evt__c.Late_Min__c is greater than this value."
- **Create `Late_Refund_Tier__mdt.Amt__c`** — CustomField, Number(16,2), required (custom metadata types have no Currency type). Label "Refund Amount". Description "Refund amount in the org currency for drop-offs in this tier."
- **Create `Late_Refund_Tier.Over_20_Min`** — CustomMetadata record. Label "More than 20 minutes late". `Over_Min__c = 20`, `Amt__c = 5.00`. Covers 21 to 40 minutes (*user decision*).
- **Create `Late_Refund_Tier.Over_40_Min`** — CustomMetadata record. Label "More than 40 minutes late". `Over_Min__c = 40`, `Amt__c = 10.00`. Covers 41 minutes and more (*user decision*).

**Apex**

- **Create `LateDeliveryRefundService`** — ApexClass, `with sharing`. Entry point `public static void handleDropOffs(List<Drop_Evt__c> newRecords, Map<Id, Drop_Evt__c> oldMap)`. Logic, per trigger chunk:
  1. **Candidates.** On insert, every record. On update, only records where `Late_Min__c`, `Ord_Ref__c`, `Is_Arch__c`, `Migr_Btch__c`, or `Site__c` changed.
  2. **Eligibility.** Keep a candidate only if `Late_Min__c` is not blank; `Ord_Ref__c` is not blank after trimming; `Is_Arch__c = false`; `Migr_Btch__c` is blank (*user decision*: migrated means `Migr_Btch__c` is not blank); and `Late_Min__c` is greater than the lowest `Over_Min__c`. If there are no tier records, nothing is created.
  3. **Tier.** Amount = `Amt__c` of the tier with the highest `Over_Min__c` that `Late_Min__c` exceeds. With the delivered records: 20 or less → none; 21–40 → 5.00; 41 or more → 10.00.
  4. **Dedupe.** One query: `SELECT Id, Ord_Ref__c, Site__c FROM Refnd_Req__c WHERE Rsn__c = 'Late' AND Ord_Ref__c IN :orderRefs WITH USER_MODE`. **Review fix (finding 4):** `Site__c` is selected only when the saving user can read `Refnd_Req__c.Site__c`. The query filters only on fields `Pronto_Ops_Data` already grants, and runs as dynamic SOQL with `AccessLevel.USER_MODE`. **Review fix (finding 2):** a second automatic refund for the order is also blocked by the database through the unique `Late_Ord_Key__c` (Section 11). Order numbers are compared trimmed and case-insensitively (SOQL text comparison is case-insensitive; the in-memory key is lower-cased to match). Any existing `Late` refund for the order, archived or not, blocks creation (*user decision*). Within the chunk, the first eligible drop-off per order number wins.
  5. **Create.** For each remaining drop-off: `Name` = "Late delivery " + `Ord_Ref__c`, cut to 80 characters; `Ord_Ref__c` = the drop-off's trimmed `Ord_Ref__c`; `Rsn__c = 'Late'`; `Amt__c` = tier amount; `Appr__c = true`; `Chrg_Back_Site__c = false`; `Site__c` = drop-off `Site__c` (may be blank). No other field is set; migration and sync fields are left blank.
  6. **Fill storefront.** For an existing `Late` refund on the order whose `Site__c` is blank, when the drop-off has `Site__c`, set the refund's `Site__c`. A non-blank `Site__c` is never overwritten. The fill uses the same first eligible drop-off per order as step 4, so only candidates that pass step 2 fill a storefront. **Review fix (finding 4):** the fill runs only when the saving user can read `Refnd_Req__c.Site__c`. Others cannot tell whether it is blank, so their save fills nothing (T23).
  7. **Write and report.** `Database.insert(refunds, false, AccessLevel.SYSTEM_MODE)` and `Database.update(fills, false, AccessLevel.SYSTEM_MODE)`. Each failed row calls `addError` on its source drop-off with the database error message, so the Hub copy rejects and reports that drop-off and keeps the others. Errors are never swallowed. **Review fix (finding 2):** the one exception is `DUPLICATE_VALUE` while `Late_Ord_Key__c` is the only unique field on `Refnd_Req__c`. That means another transaction already created the refund, so the drop-off saves. The writes moved to `LateDeliveryRefundWriter`.
  8. **Testability.** A `@TestVisible private static List<Late_Refund_Tier__mdt> tiersOverride` lets tests supply tiers, so tests do not depend on the values ops set in production.
  - Limits per 200-record chunk: 1 SOQL query, 0 queries for tiers, at most 2 DML statements.

**Automation**

- **Create `DropEvtTrigger`** — ApexTrigger on `Drop_Evt__c`, events `after insert`, `after update`. One line: `LateDeliveryRefundService.handleDropOffs(Trigger.new, Trigger.oldMap);` No other logic.

**Tests**

- **Create `LateDeliveryRefundServiceTest`** — ApexClass (`@IsTest`). Covers the cases in Section 7, including a 200-record bulk insert and `System.runAs` checks for both permission sets.
  - **Build note:** at API 69.0, plain `insert`/`update` in the test class ran in user mode (observed: "Operation failed due to fields being inaccessible on Sobject Drop_Evt__c" and "DML operation INSERT not allowed on Refnd_Req__c" on the first run). Test fixture DML therefore uses `insert as system` / `update as system` / `AccessLevel.SYSTEM_MODE`. The trigger still runs as the `System.runAs` user, so its `WITH USER_MODE` query is tested against the real permission sets. All test SOQL also runs `WITH USER_MODE`.
- **Create `LateDeliveryTestData`** — ApexClass (`@IsTest`, public). Fixtures shared by the test class (users with the permission sets, storefronts, drop-offs, refunds, refund readers). Split out during verification so the test class stays under Code Analyzer's class complexity limit.

**UX**

- **Create `Mrch_Site_Record_Page`** — FlexiPage, type `RecordPage`, `sobjectType` `Mrch_Site__c`, label "Merchant Site Record Page". Template: header and two columns. Components: Highlights Panel; Record Detail (renders `Mrch_Site__c-Merchant Site Layout`, so current fields are unchanged); Related Lists (renders the layout's current related lists); and one Dynamic Related List – Single titled "Late Delivery Refunds" on `Refnd_Req_Site__r` with filter `Rsn__c` equals `Late`, columns `Name`, `Ord_Ref__c`, `Amt__c`, `Appr__c`, `CreatedDate`, sorted by `CreatedDate` descending, showing 10 rows with "View All". Activation as the org default for `Mrch_Site__c` (desktop) is a Setup step (Section 8, open decision 5).
  - **Build note — as deployed:** template `flexipage:recordHomeTemplateDesktop` (header, main, sidebar). Header: `force:highlightsPanel`. Main: `force:detailPanel` (Record Detail) and `force:relatedListContainer` (Related Lists). Sidebar: `lst:dynamicRelatedList` "Late Delivery Refunds" on `Refnd_Req_Site__r`, columns `NAME`, `Ord_Ref__c`, `Amt__c`, `Appr__c`, `CREATED_DATE`, sort `CREATED_DATE` descending, 10 rows.
  - **Review fix (finding 1), supersedes the two notes below:** the sidebar now holds the `lateDeliveryRefunds` LWC instead of `lst:dynamicRelatedList`. It calls UI API `getRelatedListRecords` on `Refnd_Req_Site__r` with `where: { Rsn__c: { eq: "Late" } }`, the same columns, newest first, 10 rows. It runs as the viewer, so field access and sharing apply, and it uses no Apex. A user who cannot read `Refnd_Req__c.Site__c` sees the UI API error in the card instead of an empty list. The App Builder step is no longer needed. See Section 11.
  - **Build note — filter not deployed (must be added before activation):** the `Rsn__c = Late` filter is **not** in the deployed page. Every hand-written `adminFilters` value tried was rejected by the deploy with "An unexpected error occurred" (the page without the filter validates), including a filter on the standard `Name` field. So the problem is the filter JSON format, which the official docs could not be fetched to confirm. `relatedListComponentOverride` is not a valid property of `lst:dynamicRelatedList` and was removed. **Before activating:** in Lightning App Builder, open `Mrch_Site_Record_Page`, select "Late Delivery Refunds", add the filter Reason (`Rsn__c`) equals `Late`, save, and retrieve the page into `force-app/late_delivery_make_good/flexipages/` so the source matches the org. Until then the list shows every refund linked by `Refnd_Req__c.Site__c`. Today only `LateDeliveryRefundService` writes that field: no permission set or profile has Edit on it, and the layout shows it read-only (_verified by org query_ `FieldPermissions`).
- **Update `Refnd_Req__c-Refnd Req Layout`** — Layout. Add `Refnd_Req__c.Site__c` (read-only) to the first section so users who open a refund see its storefront. Retrieve the layout into `force-app/main/default/layouts/` before editing. This layout is shared by all users with refund access; adding one read-only field removes nothing.

**Security**

- **Create `Late_Delivery_Make_Good_Ops`** — PermissionSet, label "Late Delivery Make-Good Ops", description "Read-only access to late-delivery refunds on the storefront page." Object: `Refnd_Req__c` Read; `Mrch_Site__c` Read. Field Read (no Edit): `Refnd_Req__c.Site__c`, `Refnd_Req__c.Ord_Ref__c`, `Refnd_Req__c.Rsn__c`, `Refnd_Req__c.Amt__c`, `Refnd_Req__c.Appr__c`, `Refnd_Req__c.Chrg_Back_Site__c`. No View All, no Create/Edit/Delete.
- **Create `Late_Delivery_Make_Good_Hub_Sync`** — PermissionSet, label "Late Delivery Make-Good Hub Sync", description "For the user that runs the nightly Hub copy: set the storefront on drop-offs and let the late-refund check read existing refunds." Object: `Drop_Evt__c` Read, Create, Edit; `Mrch_Site__c` Read; `Refnd_Req__c` Read. Field: `Drop_Evt__c.Site__c` Read/Edit; `Refnd_Req__c.Ord_Ref__c`, `Refnd_Req__c.Rsn__c`, `Refnd_Req__c.Site__c` Read. These are exactly the fields the `WITH USER_MODE` query selects and filters on.

## 5. Data 360 (Data Cloud) data involved

Not applicable — this change does not use Data 360. (The `sfdc_a360_sfcrm_data_extract` permission set reads these objects today but does not get the new `Site__c` fields; see Section 8, proposal P5.)

## 6. Security considerations

**Execution context.** `DropEvtTrigger` runs as the user who saves the drop-off: the Hub copy user in production, or a person editing a drop-off by hand. Apex triggers ignore object and field permissions by default, *assumption (documented platform behavior)*. `LateDeliveryRefundService` is `with sharing`. All three objects have internal sharing `ReadWrite` (_verified by org query_), so sharing does not hide existing refunds from the dedupe query and the "one refund per order" check sees every internal record.

**User mode and system mode.**

- The dedupe query runs `WITH USER_MODE` (`AGENTS.md` hard rule). The running user needs Read on `Refnd_Req__c` and Read on `Refnd_Req__c.Ord_Ref__c`, `Refnd_Req__c.Rsn__c`, and `Refnd_Req__c.Site__c`. If any grant is missing, the query throws a `QueryException` and the whole drop-off save fails. This fails loud instead of skipping the check and creating duplicates. `Late_Delivery_Make_Good_Hub_Sync` grants exactly these fields.
- Refund insert and `Site__c` fill run in `AccessLevel.SYSTEM_MODE`. The refund amount, approval, and payer are Pronto's automated decision, not the Hub user's, so the Hub user gets no Create on `Refnd_Req__c` and no Edit on `Appr__c` or `Amt__c`. The new refunds are owned by the running user, *assumption (documented platform behavior)*.
- **Review fix (finding 4), supersedes this bullet:** the dedupe query now needs only what `Pronto_Ops_Data` already grants (Read on `Refnd_Req__c`, `Ord_Ref__c`, `Rsn__c`), so manual saves by its holders work without the new permission sets (T22). Without Read on `Refnd_Req__c.Site__c` their saves don't fill a blank storefront (T23); proposal P7 in Section 11 closes that gap.
- A person who edits a drop-off by hand (today only `Pronto_Ops_Data` holders can) needs the same Read grants. `Pronto_Ops_Data` already grants Read on `Refnd_Req__c.Ord_Ref__c` and `Refnd_Req__c.Rsn__c` but not on the new `Refnd_Req__c.Site__c` (_verified by org query_ for existing fields; new fields are granted only by the new permission sets). So that person also needs `Late_Delivery_Make_Good_Ops` or `Late_Delivery_Make_Good_Hub_Sync`, or their drop-off edits fail. See Section 8, open decision 4.

**Field-level security from FieldPermissions rows** (_verified by org query_, complete for the business fields of the three objects):

- `Pronto_Ops_Data`: Read/Edit on `Refnd_Req__c.Amt__c`, `Appr__c`, `Chrg_Back_Site__c`, `Ord_Ref__c`, `Rsn__c` and on the business fields of `Drop_Evt__c` and `Mrch_Site__c`.
- `sfdc_a360_sfcrm_data_extract`: Read on the same fields.
- `Partner_Health_Access`, `Restaurant_Finder_Access`: Read on a few `Mrch_Site__c` fields only; no access to refunds.
- System Administrator profile: **no rows** on these fields. View All Data and Modify All Data do not grant field access, *assumption (documented platform behavior)*. The admin sees refund fields only through the `Pronto_Ops_Data` assignment.
- Deploying `Drop_Evt__c.Site__c` and `Refnd_Req__c.Site__c` grants no field access to any profile. **Build note (_verified by org query_ after deploy):** the platform automatically gave the system permission set `sfdc_a360_sfcrm_data_extract` Read (no Edit) on both new fields; no other existing permission set or profile got access. Besides that, only `Late_Delivery_Make_Good_Ops` (Read on `Refnd_Req__c.Site__c`) and `Late_Delivery_Make_Good_Hub_Sync` (Read/Edit on `Drop_Evt__c.Site__c`, Read on `Refnd_Req__c.Site__c`) grant it. Consequence (_verified by org query_): the System Administrator, who holds only `Pronto_Ops_Data`, has no Read on `Refnd_Req__c.Site__c`, so their manual drop-off saves fail the `WITH USER_MODE` check until they get one of the new permission sets (open decision 4).
- A user without Read on `Refnd_Req__c.Site__c` does not see the "Late Delivery Refunds" list on the storefront page, *assumption (documented platform behavior)*. Users who see the new page but lack refund access (`Partner_Health_Access`, `Restaurant_Finder_Access` holders) see the rest of the page as today.

**Who can change money values.** Editing `Late_Refund_Tier__mdt` records in Setup requires the Customize Application permission, *assumption (documented platform behavior)*. Today only the System Administrator has it. Setup changes to custom metadata records are recorded in the Setup Audit Trail, *assumption (documented platform behavior)*. See Section 8, open decision 6.

**Data exposure.** Refunds hold no diner personal data: there is no email or contact field on `Refnd_Req__c` (_verified by org query_). The ops permission set is read-only. Hard-coded record IDs: none; the only configuration is custom metadata (`AGENTS.md` hard rule).

## 7. Testing strategy

All cases are in `LateDeliveryRefundServiceTest` (fixtures in `LateDeliveryTestData`) unless they are labelled recommended verification. Tests create their own `Mrch_Site__c` and `Drop_Evt__c` records and, except T21, set `LateDeliveryRefundService.tiersOverride` to two tiers (`Over_Min__c` 20 → 5.00, 40 → 10.00), so they do not depend on production values.

**Build note — test users.** T1–T15 and T19 save drop-offs as a `@TestSetup` user with profile `Minimum Access - Salesforce` and both new permission sets (Hub Sync to pass the trigger's `WITH USER_MODE` check, Ops to read results `WITH USER_MODE`). T16 also assigns the `SalesforceAPIIntegrationPsl` permission set license to the integration user before `Late_Delivery_Make_Good_Hub_Sync`. T17's integration user has neither. The org has 1 Salesforce Integration license and 1 `SalesforceAPIIntegrationPsl`, both free (_verified by org query_), so T16 and T17 each create one integration user in separate methods.

| # | Case | Expected |
| --- | --- | --- |
| T1 | Insert drop-off, `Late_Min__c = 21`, `Site__c` set, `Ord_Ref__c = 'A-1'` | One `Refnd_Req__c`: `Rsn__c = 'Late'`, `Amt__c = 5.00`, `Appr__c = true`, `Chrg_Back_Site__c = false`, `Ord_Ref__c = 'A-1'`, `Site__c` = the storefront, `Name = 'Late delivery A-1'` |
| T2 | Boundaries: `Late_Min__c` = 20, 40, 41, 0, -5, blank | 20 → none; 40 → 5.00; 41 → 10.00; 0, -5, blank → none |
| T3 | `Ord_Ref__c` blank or spaces only | No refund |
| T4 | `Is_Arch__c = true`, `Late_Min__c = 45` | No refund |
| T5 | `Migr_Btch__c = 'B1'`, `Late_Min__c = 45` (*user decision*: migrated = `Migr_Btch__c` not blank) | No refund |
| T6 | Existing `Late` refund for `'A-1'` (also with `Is_Arch__c = true`), then a late drop-off for `'a-1 '` | No new refund (trim and case-insensitive match) |
| T7 | Existing `Cold` refund for `'A-1'`, then a late drop-off for `'A-1'` | One new `Late` refund |
| T8 | Two late drop-offs with `Ord_Ref__c = 'A-1'` in one insert | Exactly one refund, amount from the first record |
| T9 | Update: `Late_Min__c` blank → 30 | One refund (5.00). Then 30 → 50: no second refund, amount unchanged (*user decision*: one per order) |
| T10 | Update: `Is_Arch__c` true → false on a 30-minute drop-off | One refund |
| T11 | Existing `Late` refund with blank `Site__c`; drop-off for the same order updated with `Site__c` | Refund `Site__c` filled; no new refund |
| T12 | Existing `Late` refund with `Site__c` = storefront A; drop-off for the same order with storefront B | Refund `Site__c` stays A |
| T13 | Update a field not in the candidate list (for example `Pf_Phot__c`) | No query: `Limits.getQueries()` unchanged |
| T14 | Bulk: 200 drop-offs, distinct orders, 100 at 30 minutes and 100 at 50 minutes | 200 refunds (100 × 5.00, 100 × 10.00); 1 SOQL query used by the handler |
| T15 | Tiers override set to an empty list | Late drop-offs create no refund and no error |
| T16 | `System.runAs` a user with profile `Minimum Access - API Only Integrations` (_verified by org query_ that it exists) and `Late_Delivery_Make_Good_Hub_Sync`: insert a late drop-off | Succeeds; refund created |
| T17 | Same user without the permission set | Insert fails with a `QueryException` from the `WITH USER_MODE` query (fail loud) |
| T18 | `System.runAs` a user with `Late_Delivery_Make_Good_Ops`: `SELECT Site__c, Ord_Ref__c, Rsn__c, Amt__c, Appr__c, Chrg_Back_Site__c FROM Refnd_Req__c WHERE Ord_Ref__c = 'A-1' WITH USER_MODE` | Query succeeds and returns the refund with every selected field's value |
| T19 | Refund insert fails for one record: tiers override sets the `Over_Min__c = 40` tier amount to `1000000000000000` (exceeds `Amt__c` Currency(16,2)); drop-offs at 30 and 50 minutes inserted with `Database.insert(list, false, AccessLevel.SYSTEM_MODE)` | The failing drop-off returns the database error (`addError`); the other drop-off and its refund are saved |
| T20 | Nightly Hub copy shape: `System.runAs` the T16 integration user (`SalesforceAPIIntegrationPsl` + `Late_Delivery_Make_Good_Hub_Sync` only); 200 drop-offs in one `Database.insert(list, false, AccessLevel.SYSTEM_MODE)`, each with `Site__c` (alternating two storefronts); rows 0–99 at 30 minutes, rows 100–198 at 50; row 199 repeats row 0's `Ord_Ref__c` at 50 minutes with the other storefront | All 200 saved; 199 refunds, one per order (100 × 5.00, 99 × 10.00); the repeated order keeps row 0's 5.00 and storefront; `Site__c` copied per drop-off; handler uses 1 SOQL query and 1 DML statement |
| T21 | No `tiersOverride`: drop-off at 9999 minutes (largest `Late_Min__c`) | Refund amount = `Amt__c` of the `Late_Refund_Tier__mdt` record with the highest `Over_Min__c` (read from the org, so ops changes don't break it); at least one tier record exists |
| T22 | Review finding 4: `System.runAs` a user with `Minimum Access - Salesforce` and only `Pronto_Ops_Data`; insert a 30-minute drop-off with `Site__c` | Saves; one 5.00 `Late` refund with the storefront |
| T23 | Review finding 4: existing `Late` refund with blank `Site__c`; the `Pronto_Ops_Data`-only user updates the drop-off's `Site__c` | Saves; no new refund; refund `Site__c` stays blank |
| T24 | Review finding 2: `simulateConcurrentSave = true` (the existing-refund check sees nothing, as if another transaction committed after it read); second drop-off for `'race-1 '` after `'RACE-1'` already created a refund | Drop-off saves; still one `Late` refund (5.00) |

Recommended verification (manual, in a sandbox):

- **M1 — page.** Add the `Rsn__c = Late` filter in App Builder (Section 4, UX build note), retrieve the page, then activate `Mrch_Site_Record_Page`. As a user with `Pronto_Ops_Data` and `Late_Delivery_Make_Good_Ops`, open a storefront that has one `Late` and one `Cold` refund linked by `Site__c`. Only the `Late` refund shows in "Late Delivery Refunds". Existing fields and related lists still show.
- **M2 — no-deploy change.** In Setup, change `Late_Refund_Tier.Over_20_Min` to `Over_Min__c = 25`, `Amt__c = 6.00`. A new drop-off at 24 minutes creates nothing; at 26 minutes creates 6.00.
- **M3 — Hub copy end to end.** Run one nightly Hub copy into the sandbox as the Hub user with `Late_Delivery_Make_Good_Hub_Sync`. Check that `Drop_Evt__c.Site__c` is filled and that refunds are created only for late, non-archived, non-migrated drop-offs.
- **M4 — migrated marker (non-blocking; decision 1 is resolved).** Confirm with the Hub team which field marks the 2021 migration and what new nightly copies put in `Migr_Btch__c`, `Src_Sys_Cd__c`, and `Hub_Id__c`.

No Flow Tests: the change has no flows. T1–T21 were run in `ProntoApp` on 2026-12-10 and pass (Section 10). M1–M4 have not been run.

## 8. Open decisions

### Open

1. _Resolved — see Resolved below (migrated = `Migr_Btch__c` not blank)._
2. **Which user runs the nightly Hub copy? (blocking for delivery; Setup step owned by the user).** No user dedicated to the Hub copy exists in the org (_verified by org query_). Assign `Late_Delivery_Make_Good_Hub_Sync` to `<Hub nightly copy user>` in Setup (Users → Permission Set Assignments). Without it, the `WITH USER_MODE` query fails and every drop-off save from the Hub fails. If the Hub copy runs as the System Administrator, assign it to that user.
3. **How does the Hub copy fill `Drop_Evt__c.Site__c`? (blocking for delivery of responsibility 5; non-blocking for refunds).** The user said the Hub copy can send the storefront (*user decision*). `Mrch_Site__c` has no external ID field (_verified by org query_), so the copy must send the Salesforce record ID of the `Mrch_Site__c`. **Recommended default:** the Hub team maps its site ID to the Salesforce ID with a lookup on `Mrch_Site__c.Hub_Id__c` before the load. Alternative proposal: mark `Mrch_Site__c.Hub_Id__c` as an External ID so the copy can upsert by relationship. That changes a Hub migration field and is out of scope here. If `Site__c` is blank, the refund is still created, but it does not show on the storefront page until a later update fills it (step 6 in Section 4).
4. **Who are the Pronto ops users? (blocking for delivery; Setup step owned by the user).** The only in-org candidate is `Pronto_Ops_Data` ("Read and edit access to Pronto operations data migrated from the Hub system."), assigned to 1 user, the System Administrator (_verified by org query_). **Default:** assign `Late_Delivery_Make_Good_Ops` in Setup to every user who holds `Pronto_Ops_Data` (`<Pronto ops users>`). This also lets them edit drop-offs by hand without failing the `WITH USER_MODE` check (Section 6).
5. **Activate `Mrch_Site_Record_Page` (blocking for delivery; Setup step owned by the user).** _Review fix: the filter step is gone; the page now uses the filtered `lateDeliveryRefunds` component (Section 11)._ Lightning App Builder → Activation → Assign as Org Default, desktop. This replaces the system default storefront page for everyone who opens a storefront: the System Administrator and holders of `Pronto_Ops_Data`, `Partner_Health_Access`, and `Restaurant_Finder_Access`. The page keeps the layout's fields and related lists, so nothing is removed. Page activation cannot be read with the allowed commands, but no record page exists today (_verified by org query_).
6. **Who edits the threshold and amounts? (non-blocking).** "Ops must be able to change the amounts and the threshold without a deployment" (*user decision*). Custom metadata records meet "without a deployment". Editing them requires Customize Application, which no ops user has, and no ops users exist yet. **Recommended default:** a Pronto admin edits `Late_Refund_Tier__mdt` records in Setup when ops ask. Alternative, if ops must edit the values themselves: replace the custom metadata type with a custom object that ops can edit through a permission set. That alternative adds an object, tab, layout, and permission set rows.
7. **How does the diner get paid? (non-blocking).** `Refnd_Req__c` has no diner field (`ontology.yaml`: diners are identified by `Gst_Email__c`, which neither object has), and nothing in the org reads `Refnd_Req__c` (_verified by org query_: no Apex, flows, triggers, or dependencies). **Assumption:** the ordering platform pays approved refunds by `Ord_Ref__c`. If it needs more, that is a separate change.
8. **Drop-offs that stop qualifying (non-blocking, proposal).** If `Late_Min__c` drops below the threshold or the drop-off is archived after a refund exists, the refund stays. Reversing an approved payment is a business process the requirement does not ask for.
9. _Review finding 3; now proposal P6 in Section 11._ **Dedupe query selectivity (non-blocking, proposal).** `Refnd_Req__c.Ord_Ref__c` and `Refnd_Req__c.Rsn__c` are not indexed (_verified by org query_: not unique, not external ID). Above about 200,000 `Refnd_Req__c` rows, a non-selective query in a trigger fails, *assumption (documented platform behavior)*. The object has 0 rows today. Proposal: mark `Refnd_Req__c.Ord_Ref__c` as an External ID (non-unique) to index it before volume grows.
10. _Resolved by review fix (finding 2): `Refnd_Req__c.Late_Ord_Key__c`, Section 11._ **Concurrent saves (non-blocking, proposal).** Two transactions that save drop-offs for the same order at the same moment could each create a refund. The nightly copy is one job, so this is unlikely. Stronger guard (proposal): a unique text field on `Refnd_Req__c` set to the order number for `Late` refunds.
11. **Other proposals (non-blocking).** P1: tabs for `Mrch_Site__c` and `Refnd_Req__c` and a Pronto Ops Lightning app; none exist (_verified by org query_), and users reach storefronts today only through links and URLs. P2: place `Drop_Evt__c.Site__c` on `Drop_Evt__c-Drop Evt Layout` for ops. P3: an ops notification for large refund volumes. P4: integration-only `Drop_Evt__c.Site__c` gets no layout placement in this spec. P5: _moot_ — the platform already gave `sfdc_a360_sfcrm_data_extract` Read on both new `Site__c` fields at deploy (Section 6 build note).
12. **Harness proposals (non-blocking).** Update `ontology.yaml`: set `restaurant` to `meaning: "storefront"`, `sf: "Mrch_Site__c"` (*user decision*, this spec); add `migrated record: "Drop_Evt__c.Migr_Btch__c is not blank"` once open decision 1 is answered; add `late refund: "Refnd_Req__c with Rsn__c = 'Late'. One per order number (Ord_Ref__c)."`. Add to `AGENTS.md`: "The migration-field rule does not apply when the user's rule depends on migration status; then read only the field the ontology names."

**Deployment sequence.**

1. Data model: `Drop_Evt__c.Site__c`, `Refnd_Req__c.Site__c`, `Late_Refund_Tier__mdt`, `Late_Refund_Tier__mdt.Over_Min__c`, `Late_Refund_Tier__mdt.Amt__c`.
2. Records: `Late_Refund_Tier.Over_20_Min`, `Late_Refund_Tier.Over_40_Min`.
3. Permission sets: `Late_Delivery_Make_Good_Ops`, `Late_Delivery_Make_Good_Hub_Sync`.
4. Apex: `LateDeliveryRefundService`, `LateDeliveryRefundServiceTest`, `DropEvtTrigger` (run `LateDeliveryRefundServiceTest`). The trigger is live as soon as it deploys.
5. UX: retrieve `Refnd_Req__c-Refnd Req Layout`, update it, then deploy it with `Mrch_Site_Record_Page`.
6. Setup steps (blocking for delivery, owned by the user): assign `Late_Delivery_Make_Good_Hub_Sync` to the Hub user (decision 2) **before the next nightly copy**; assign `Late_Delivery_Make_Good_Ops` to ops users (decision 4); activate the page (decision 5). Review proposals P6 and P7 (Section 11) are changes to existing org components for the user to decide.

Steps 1–5 were deployed to `ProntoApp` on 2026-12-10 in this order (Section 10). Steps 6–7 are not done.
7. External: the Hub team adds the storefront ID to the nightly copy (decision 3).

Backfill: none. `Drop_Evt__c` and `Refnd_Req__c` have 0 records (_verified by org query_).

### Resolved

- **Migrated drop-off (was open decision 1):** migrated means `Drop_Evt__c.Migr_Btch__c` is not blank (*user decision*, 2026-12-10). `Src_Sys_Cd__c` and `Hub_Id__c` are not read. Check M4 is still worth running with the Hub team, but it no longer blocks delivery.
- **User decisions:** "restaurant" = `Mrch_Site__c`; `Restaurant__c` is not used. $5 for 21–40 minutes late, $10 for more than 40; amounts and threshold changeable without deployment. `Appr__c = true` on creation. `Chrg_Back_Site__c = false`. The nightly Hub copy sends the storefront for each drop-off. One `Late` refund per order number; if one exists, create nothing. Archived and migrated drop-offs never get a refund.
- **"More than 20 minutes late"** means `Late_Min__c > 20`. `Late_Min__c` has scale 0, so 21 is the first qualifying value (*assumption*, from field definition _verified by org query_).
- **Answers to the feature-map open questions:** 1 → `Mrch_Site__c` (*user decision*). 2 → new `Refnd_Req__c.Site__c` copied from new `Drop_Evt__c.Site__c` (*user decision* that Hub sends it; field design *assumption*). 3 → open decision 7. 4 → tiered via custom metadata (*user decision*). 5 → approved (*user decision*). 6 → Pronto pays (*user decision*). 7 → dedupe by `Ord_Ref__c` + `Rsn__c = 'Late'`, so no link to `Drop_Evt__c` is needed (*user decision*). 8 → after insert and after update on relevant field changes; arrival by nightly Hub copy (_verified by org query_ `Hub_Sync_Dt__c` description); volume Not specified, designed for 200-record chunks (*assumption*). 9 → archived and migrated excluded (*user decision*); blank `Late_Min__c` or `Ord_Ref__c` skipped (*assumption*). 10 → custom metadata; no existing setting (_verified by org query_). 11 → new record page; new permission sets.
- **No existing reuse candidate** for the threshold (no custom metadata types, custom settings, or matching labels), for a storefront link on drop-offs or refunds, or for a storefront record page (_verified by org query_).
- **`Pronto_Ops_Data` is not widened:** 49 object and 1,116 field permission rows (_verified by org query_). New dedicated permission sets instead (design rule).
- **Duplicate rule rejected** as the dedupe mechanism: it would also block a second diner-filed `Late` refund, which changes behavior for manual writers. It cannot dedupe within one batch either.
- **Record-triggered flow rejected:** cannot guarantee one refund per order inside one batch (Section 3, point 2).
- **Custom LWC rejected:** the standard Dynamic Related List filters by `Rsn__c` without code. _Reversed by review fix 1 (Section 11): the filter could not be deployed, so `lateDeliveryRefunds` now does the filtering._
- **Migration-field rule in `AGENTS.md`:** the requirement depends on migration status, so reading `Drop_Evt__c.Migr_Btch__c` (one field, read only) is in scope. No other migration or sync field is read or written.
- **Grounding vs org queries:** grounding results agreed with every org query. Grounding results for the field lists were capped at 20; the complete lists come from Tooling `CustomField`.
- **Rejected candidates:** `Restaurant__c` (0 records, no lookups, user chose `Mrch_Site__c`); standard `Refund` (payments object); `Rte_Pln__c`, `Crr_Incdt__c`, `Ref_Bns__c` (different meanings per their descriptions).

## 9. Change set

| # | Action | Type | API name | Module | Why |
| --- | --- | --- | --- | --- | --- |
| 1 | Create | CustomField | `Drop_Evt__c.Site__c` | force-app/late_delivery_make_good/objects/Drop_Evt__c/fields | Storefront of each drop-off, sent by the nightly Hub copy |
| 2 | Create | CustomField | `Refnd_Req__c.Site__c` | force-app/late_delivery_make_good/objects/Refnd_Req__c/fields | Links a late refund to its storefront for the record page |
| 3 | Create | CustomObject | `Late_Refund_Tier__mdt` | force-app/late_delivery_make_good/objects | Threshold and amounts ops can change without a deployment |
| 4 | Create | CustomField | `Late_Refund_Tier__mdt.Over_Min__c` | force-app/late_delivery_make_good/objects/Late_Refund_Tier__mdt/fields | Minutes-late lower bound of a tier |
| 5 | Create | CustomField | `Late_Refund_Tier__mdt.Amt__c` | force-app/late_delivery_make_good/objects/Late_Refund_Tier__mdt/fields | Refund amount of a tier |
| 6 | Create | CustomMetadata | `Late_Refund_Tier.Over_20_Min` | force-app/late_delivery_make_good/customMetadata | $5 for 21 to 40 minutes late |
| 7 | Create | CustomMetadata | `Late_Refund_Tier.Over_40_Min` | force-app/late_delivery_make_good/customMetadata | $10 for more than 40 minutes late |
| 8 | Create | ApexClass | `LateDeliveryRefundService` | force-app/late_delivery_make_good/classes | Eligibility, tier, one-per-order dedupe, refund creation, storefront fill |
| 9 | Create | ApexTrigger | `DropEvtTrigger` | force-app/late_delivery_make_good/triggers | Runs the service after insert and update of drop-offs |
| 10 | Create | ApexClass | `LateDeliveryRefundServiceTest` | force-app/late_delivery_make_good/classes | Boundary, dedupe, bulk, and permission tests |
| 10a | Create | ApexClass | `LateDeliveryTestData` | force-app/late_delivery_make_good/classes | Test fixtures (added during verification) |
| 11 | Create | FlexiPage | `Mrch_Site_Record_Page` | force-app/late_delivery_make_good/flexipages | Storefront page with a list filtered to `Late` refunds |
| 12 | Update | Layout | `Refnd_Req__c-Refnd Req Layout` | force-app/main/default/layouts | Show the storefront on the refund record |
| 13 | Create | PermissionSet | `Late_Delivery_Make_Good_Ops` | force-app/late_delivery_make_good/permissionsets | Ops read access to late refunds and the new `Site__c` field |
| 14 | Create | PermissionSet | `Late_Delivery_Make_Good_Hub_Sync` | force-app/late_delivery_make_good/permissionsets | Hub copy user sets `Site__c` and passes the `WITH USER_MODE` refund check |
| 15 | Create | CustomField | `Refnd_Req__c.Late_Ord_Key__c` | force-app/late_delivery_make_good/objects/Refnd_Req__c/fields | Review fix 2: unique key, one automatic `Late` refund per order across concurrent saves |
| 16 | Create | ApexClass | `LateDeliveryRefundWriter` | force-app/late_delivery_make_good/classes | Review fix 2: system-mode writes and failure reporting, split out of the service |
| 17 | Create | LightningComponentBundle | `lateDeliveryRefunds` | force-app/late_delivery_make_good/lwc | Review fix 1: storefront list filtered on `Rsn__c = Late` |
| 18 | Update | FlexiPage | `Mrch_Site_Record_Page` | force-app/late_delivery_make_good/flexipages | Review fix 1: sidebar uses `lateDeliveryRefunds` instead of the unfiltered Dynamic Related List |

The nightly Hub copy sets a new storefront lookup on each drop-off. An Apex trigger reads tiers from custom metadata and creates one approved, Pronto-paid `Late` refund per order, linked to the storefront. A new storefront record page lists those refunds for ops.

Total: 19 · Create: 17 · Update: 2 · Delete: 0 (rows 15–18 added by the review fixes, Section 11)

## 10. Build record

Built and deployed to `ProntoApp` on 2026-12-10, in the Section 8 deployment sequence (data model → records → permission sets → Apex with tests → UX). Final full deploy of all 14 components: `sf project deploy start -o ProntoApp -d force-app/late_delivery_make_good -d force-app/main/default --test-level RunSpecifiedTests --tests LateDeliveryRefundServiceTest`, Deploy ID `0AfWs00001fILlsKAG`, status Succeeded, tests 19/19 passing. Test run `707Ws00001fyjvl` (`sf apex run test --class-names LateDeliveryRefundServiceTest --code-coverage`): 19 pass, 0 fail; coverage `LateDeliveryRefundService` 100%, `DropEvtTrigger` 100%.

Differences from the spec as written (each also noted in place):

| # | Where | Spec said | As built | Why |
| --- | --- | --- | --- | --- |
| 1 | Section 4, UX — `Mrch_Site_Record_Page` | Dynamic Related List filtered on `Rsn__c = Late` | Deployed **without** the filter; filter to be added in App Builder before activation | Every `adminFilters` value tried failed deploy with an internal error; the format could not be confirmed from the official docs |
| 2 | Section 4, UX — `Mrch_Site_Record_Page` | Template "header and two columns" | `flexipage:recordHomeTemplateDesktop` (header, main, sidebar); `relatedListComponentOverride` dropped from the list component | Generator default; that property is invalid on `lst:dynamicRelatedList` |
| 3 | Section 6 — field access | New `Site__c` fields grant access to no existing permission set | `sfdc_a360_sfcrm_data_extract` got Read on both automatically | Observed after deploy (`FieldPermissions`) |
| 4 | Section 4/7 — tests | Fixture DML mode not specified | Fixture DML runs `as system`; tests run as dedicated users with the new permission sets; T16 assigns `SalesforceAPIIntegrationPsl` | At API 69.0, plain DML in the test class ran in user mode |
| 5 | Section 8 — decision 1 | Open, recommended default | Resolved by the user: migrated = `Migr_Btch__c` not blank | User answer |
| 6 | Section 7 — tests | T1–T19 | T20 (Hub copy bulk with a repeated order) and T21 (real custom metadata tiers) added; fixtures moved to `LateDeliveryTestData` | Verification, below |

### Verification (2026-12-10)

Run against `ProntoApp`. Behavior of `LateDeliveryRefundService` is unchanged; it was split into smaller methods.

| Check | Command | Before | After |
| --- | --- | --- | --- |
| Apex tests + coverage | `sf apex run test --class-names LateDeliveryRefundServiceTest --code-coverage --result-format human --wait 30 --target-org ProntoApp` | 19/19 pass; 100% / 100% | 21/21 pass (run `707Ws00001fyi8W`); `LateDeliveryRefundService` 100%, `DropEvtTrigger` 100% |
| Code Analyzer (Recommended rules: pmd, cpd, regex) | `sf code-analyzer run --workspace force-app/late_delivery_make_good --view table` | 18 violations (3 Moderate, 15 Low) | 0 violations |
| ApexGuru (static) | `.claude/skills/dx-apexguru-scan/scripts/scan.sh force-app/late_delivery_make_good --org ProntoApp` | 3 Minor (T18 query: no WHERE/LIMIT, unused fields) | 0 violations |

Findings:
- **Untested production path.** No test ran `Late_Refund_Tier__mdt.getAll()`: every test set `tiersOverride`. Coverage showed 100% only because the ternary sat on one line; after formatting it showed 99%. T21 now runs it.
- **Bulk Hub load (T20).** Passed on the first run. To check it can fail, a mutant where the last drop-off per order wins was validated with `sf project deploy start --dry-run ... --test-level RunSpecifiedTests` (nothing saved to the org): T20 and T8 failed (`Expected: {10.00=99, 5.00=100}, Actual: {10.00=100, 5.00=99}`), the other 19 passed.
- **Code Analyzer.** `handleDropOffs` complexity (cognitive 20, cyclomatic 17, NCSS 56) fixed by splitting it into `firstEligibleByOrder`, `existingLateRefunds`, `insertRefunds`, `fillStorefronts`; ApexDoc added; test fixtures moved to `LateDeliveryTestData` (test class total cyclomatic complexity was 40, limit < 40).

## 11. Review fixes (2026-12-10)

Three reviewer findings plus one found by hand. For each: a check that failed before the fix, then the fix. All fixes are in `force-app/late_delivery_make_good/`; no existing org component was changed. Deployed with `sf project deploy start -o ProntoApp -d force-app/late_delivery_make_good --test-level RunSpecifiedTests --tests LateDeliveryRefundServiceTest` (Deploy ID `0AfWs00001fISP7KAO`, Succeeded, 24/24). Test run `707Ws00001fyyPP`: 24/24 pass; `LateDeliveryRefundService` 100%, `DropEvtTrigger` 100%, `LateDeliveryRefundWriter` 97% (the uncovered line is the "another unique field exists" branch; see finding 2). `lateDeliveryRefunds` Jest: 4/4 pass.

| # | Finding | Check added (failed before the fix) | Fix | Status |
| --- | --- | --- | --- | --- |
| 1 | CRITICAL: "Late Delivery Refunds" on `Mrch_Site_Record_Page` has no `Rsn__c = Late` filter | Code Analyzer regex rule `StorefrontRefundListUnfiltered` (`code-analyzer.yml`): 1 Critical violation on the flexipage | New LWC `lateDeliveryRefunds` (UI API `getRelatedListRecords`, `where: { Rsn__c: { eq: "Late" } }`) replaces `lst:dynamicRelatedList` in the sidebar; Jest test asserts the filter | Fixed. Rule passes; deployed page retrieved from the org has no Dynamic Related List |
| 2 | MODERATE: two concurrent saves for one order can both create a `Late` refund | Apex test T24 (`simulateConcurrentSave`): `Expected: 1, Actual: 2` | New `Refnd_Req__c.Late_Ord_Key__c` (Text 255, unique, case-insensitive, External ID), set to the trimmed, lower-cased order number on automatic refunds. The loser's insert gets `DUPLICATE_VALUE` and is treated as already created | Fixed for automatic vs automatic. See residual gap below |
| 3 | MODERATE: dedupe query on `Refnd_Req__c.Ord_Ref__c` is non-selective at volume | Code Analyzer regex rule `RefundQueryByUnindexedOrderRef`: 1 Moderate violation on the service | **Not fixable in scope.** Proposal P6 below | Open. The rule stays red until P6 is applied |
| 4 | Admin's drop-off saves fail: `No such column 'Site__c' on entity 'Refnd_Req__c'` | Apex tests T22, T23 (user with only `Pronto_Ops_Data`): both failed with that `QueryException` | The dedupe query selects `Site__c`, and the fill runs, only when the saver can read `Refnd_Req__c.Site__c` | Fixed. Saves work; storefront fill skipped for such users (P7) |

**Finding 1 details.** Ten `adminFilters` formats (JSON keys `fieldName`/`fieldApiName`/`field`, operators `Equals`/`EQUALS`/`e`/`equals`, quoted and unquoted values, object-qualified field name, filter field also shown as a column) all failed check-only deploy with the same internal error `(347377438)`. So did a control on `Gst_Fdbk_Site__r`, which the deploying admin can fully read. A single `value` gave "Value is not allowed for Array attribute type", so `adminFilters` is a list property, but no item format was accepted. The UI API filter syntax was confirmed against the org: `POST /ui-api/related-list-records/{siteId}/Gst_Fdbk_Site__r` with the same `where`/`sortBy` shape returned records. For `Refnd_Req_Site__r` the admin gets `INVALID_TYPE` "does not support this related list", because the admin has no Read on `Refnd_Req__c.Site__c`. Ops users hold `Late_Delivery_Make_Good_Ops`, which grants it. **Not verified:** the component rendering in Lightning for an ops user (no ops user exists; manual check M1 still applies, minus the App Builder step).

**Finding 2 details.** The key is written only by the service, in system mode. The saver needs no access to it. `Database.Error.getFields()` is empty and the message says `<unknown>` for a user who can't read the field, so the field can't be read from the error. The writer therefore treats `DUPLICATE_VALUE` as "already created" only while `Late_Ord_Key__c` is the only unique field on `Refnd_Req__c` (describe check; verified in the org that no other field is unique or an External ID). If one is added, the duplicate becomes ambiguous and fails loud. **Residual gap:** a diner-filed `Late` refund racing an automatic one is not caught, because diner-filed refunds don't carry the key. Setting the key on every `Late` refund would also block a second diner-filed one, which Section 8 rejected for duplicate rules.

**Finding 3 details.** On `Refnd_Req__c` only `Id`, `OwnerId`, `IsDeleted`, `Name`, `CreatedDate`, `SystemModstamp`, and `Site__c` are indexed (Tooling `FieldDefinition.IsIndexed`, _verified by org query_). A selective filter needs an indexed field that every `Late` refund carries, including diner-filed ones, and that the saver can read in user mode. `Pronto_Ops_Data` holders can read only existing fields, and none of the indexed ones identifies an order. A new indexed field would hit the same field-access gap as finding 4. `Refnd_Req__c` has 0 rows today.

**Proposals (changes to existing org components; not made):**

- **P6 — index `Refnd_Req__c.Ord_Ref__c`.** Mark it External ID (not unique) in Setup, or ask Salesforce Support for a custom index. It is an existing field shared with manual entry and the Hub copy. Marking it External ID changes no values and adds no uniqueness. After it is applied, confirm with the Query Plan tool (`/query?explain=` on the dedupe query) that the leading operation is `Index`. Then delete the `RefundQueryByUnindexedOrderRef` rule from `code-analyzer.yml`.
- **P7 — grant Read on `Refnd_Req__c.Site__c` in `Pronto_Ops_Data`.** Then manual saves by its holders also fill blank storefronts, and they can see "Late Delivery Refunds" on the storefront page. Alternative without touching `Pronto_Ops_Data`: assign `Late_Delivery_Make_Good_Ops` to those users (open decision 4).
- **P8 — harness rule.** `AGENTS.md`'s "All SOQL in Apex runs `WITH USER_MODE`" can't be followed literally in dynamic SOQL: the platform rejects `WITH USER_MODE` together with an `AccessLevel` argument (`SecurityException`). Proposed wording: "All SOQL runs in user mode: `WITH USER_MODE` in static SOQL, `AccessLevel.USER_MODE` in dynamic SOQL."

**Other changes in this pass.** `LateDeliveryRefundWriter` holds the system-mode writes and failure reporting, split out so `LateDeliveryRefundService` stays under the PMD class complexity limit (total cyclomatic complexity was 52). `code-analyzer.yml` sets `eslint.auto_discover_eslint_config: true`, so Code Analyzer uses the repo's `eslint.config.js` and its test-file overrides. Code Analyzer after the fixes: 1 violation, `RefundQueryByUnindexedOrderRef` (finding 3, expected until P6).
