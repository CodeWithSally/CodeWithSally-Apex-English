# Implementation spec — Late Delivery Make-Good

> When a courier drops off an order more than 20 minutes late, create one approved, Pronto-paid refund for the order automatically, and show late-delivery refunds on the storefront's record page for Pronto ops users.

_Based on the requirement, metadata grounding results, and read-only org queries where noted. Assumptions and missing evidence are identified below. Specification only — nothing is implemented or deployed._

---

## 1. The requirement

When a `Drop_Evt__c` (drop-off) is saved with `Late_Min__c` above an ops-editable threshold, create one `Refnd_Req__c` (refund) with `Rsn__c = 'Late'` for that order number, with a tiered amount, approved and paid by Pronto. Ops see these refunds on the `Mrch_Site__c` (storefront) record page. The user's answers fixed the scope (*user decision*): "restaurant" means `Mrch_Site__c`; $5 for 21 to 40 minutes late and $10 for more than 40, with amounts and threshold changeable without a deployment; `Appr__c = true`; `Chrg_Back_Site__c = false`; the nightly Hub copy sends the storefront for each drop-off; at most one `Late` refund per order number; archived and migrated drop-offs never get a refund. The request contained no deploy, data-change, or credential instruction.

| # | Responsibility | Trigger | Where it lives |
| --- | --- | --- | --- |
| 1 | Hold the threshold and refund amounts so ops can change them without a deployment | Read on every drop-off save | `Late_Refund_Tier__mdt` and its records `Late_Refund_Tier.Over_20_Min`, `Late_Refund_Tier.Over_40_Min` |
| 2 | Record which storefront each drop-off came from | Nightly Hub copy writes the drop-off | `Drop_Evt__c.Site__c` (set by the Hub copy) |
| 3 | Create one approved, Pronto-paid `Late` refund for each qualifying drop-off, skipping archived and migrated drop-offs and orders that already have a `Late` refund | After insert and after update of `Drop_Evt__c` | `DropEvtTrigger` → `LateDeliveryRefundService` |
| 4 | Link each late refund to its storefront | Same transaction as responsibility 3 | `Refnd_Req__c.Site__c`, set by `LateDeliveryRefundService` |
| 5 | Show late-delivery refunds on the storefront record page | Ops user opens a `Mrch_Site__c` record | `Mrch_Site_Record_Page` (Dynamic Related List filtered on `Rsn__c = Late`) |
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
  2. **Eligibility.** Keep a candidate only if `Late_Min__c` is not blank; `Ord_Ref__c` is not blank after trimming; `Is_Arch__c = false`; `Migr_Btch__c` is blank (`Conditional:` on open decision 1); and `Late_Min__c` is greater than the lowest `Over_Min__c`. If there are no tier records, nothing is created.
  3. **Tier.** Amount = `Amt__c` of the tier with the highest `Over_Min__c` that `Late_Min__c` exceeds. With the delivered records: 20 or less → none; 21–40 → 5.00; 41 or more → 10.00.
  4. **Dedupe.** One query: `SELECT Id, Ord_Ref__c, Site__c FROM Refnd_Req__c WHERE Rsn__c = 'Late' AND Ord_Ref__c IN :orderRefs WITH USER_MODE`. Order numbers are compared trimmed and case-insensitively (SOQL text comparison is case-insensitive; the in-memory key is lower-cased to match). Any existing `Late` refund for the order, archived or not, blocks creation (*user decision*). Within the chunk, the first eligible drop-off per order number wins.
  5. **Create.** For each remaining drop-off: `Name` = "Late delivery " + `Ord_Ref__c`, cut to 80 characters; `Ord_Ref__c` = the drop-off's trimmed `Ord_Ref__c`; `Rsn__c = 'Late'`; `Amt__c` = tier amount; `Appr__c = true`; `Chrg_Back_Site__c = false`; `Site__c` = drop-off `Site__c` (may be blank). No other field is set; migration and sync fields are left blank.
  6. **Fill storefront.** For an existing `Late` refund on the order whose `Site__c` is blank, when the drop-off has `Site__c`, set the refund's `Site__c`. A non-blank `Site__c` is never overwritten.
  7. **Write and report.** `Database.insert(refunds, false, AccessLevel.SYSTEM_MODE)` and `Database.update(fills, false, AccessLevel.SYSTEM_MODE)`. Each failed row calls `addError` on its source drop-off with the database error message, so the Hub copy rejects and reports that drop-off and keeps the others. Errors are never swallowed.
  8. **Testability.** A `@TestVisible private static List<Late_Refund_Tier__mdt> tiersOverride` lets tests supply tiers, so tests do not depend on the values ops set in production.
  - Limits per 200-record chunk: 1 SOQL query, 0 queries for tiers, at most 2 DML statements.

**Automation**

- **Create `DropEvtTrigger`** — ApexTrigger on `Drop_Evt__c`, events `after insert`, `after update`. One line: `LateDeliveryRefundService.handleDropOffs(Trigger.new, Trigger.oldMap);` No other logic.

**Tests**

- **Create `LateDeliveryRefundServiceTest`** — ApexClass (`@IsTest`). Covers the cases in Section 7, including a 200-record bulk insert and `System.runAs` checks for both permission sets.

**UX**

- **Create `Mrch_Site_Record_Page`** — FlexiPage, type `RecordPage`, `sobjectType` `Mrch_Site__c`, label "Merchant Site Record Page". Template: header and two columns. Components: Highlights Panel; Record Detail (renders `Mrch_Site__c-Merchant Site Layout`, so current fields are unchanged); Related Lists (renders the layout's current related lists); and one Dynamic Related List – Single titled "Late Delivery Refunds" on `Refnd_Req_Site__r` with filter `Rsn__c` equals `Late`, columns `Name`, `Ord_Ref__c`, `Amt__c`, `Appr__c`, `CreatedDate`, sorted by `CreatedDate` descending, showing 10 rows with "View All". Activation as the org default for `Mrch_Site__c` (desktop) is a Setup step (Section 8, open decision 5).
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
- A person who edits a drop-off by hand (today only `Pronto_Ops_Data` holders can) needs the same Read grants. `Pronto_Ops_Data` already grants Read on `Refnd_Req__c.Ord_Ref__c` and `Refnd_Req__c.Rsn__c` but not on the new `Refnd_Req__c.Site__c` (_verified by org query_ for existing fields; new fields are granted only by the new permission sets). So that person also needs `Late_Delivery_Make_Good_Ops` or `Late_Delivery_Make_Good_Hub_Sync`, or their drop-off edits fail. See Section 8, open decision 4.

**Field-level security from FieldPermissions rows** (_verified by org query_, complete for the business fields of the three objects):

- `Pronto_Ops_Data`: Read/Edit on `Refnd_Req__c.Amt__c`, `Appr__c`, `Chrg_Back_Site__c`, `Ord_Ref__c`, `Rsn__c` and on the business fields of `Drop_Evt__c` and `Mrch_Site__c`.
- `sfdc_a360_sfcrm_data_extract`: Read on the same fields.
- `Partner_Health_Access`, `Restaurant_Finder_Access`: Read on a few `Mrch_Site__c` fields only; no access to refunds.
- System Administrator profile: **no rows** on these fields. View All Data and Modify All Data do not grant field access, *assumption (documented platform behavior)*. The admin sees refund fields only through the `Pronto_Ops_Data` assignment.
- Deploying `Drop_Evt__c.Site__c` and `Refnd_Req__c.Site__c` grants no field access to any profile or existing permission set, *assumption (documented platform behavior)*. Only `Late_Delivery_Make_Good_Ops` (Read on `Refnd_Req__c.Site__c`) and `Late_Delivery_Make_Good_Hub_Sync` (Read/Edit on `Drop_Evt__c.Site__c`, Read on `Refnd_Req__c.Site__c`) grant it.
- A user without Read on `Refnd_Req__c.Site__c` does not see the "Late Delivery Refunds" list on the storefront page, *assumption (documented platform behavior)*. Users who see the new page but lack refund access (`Partner_Health_Access`, `Restaurant_Finder_Access` holders) see the rest of the page as today.

**Who can change money values.** Editing `Late_Refund_Tier__mdt` records in Setup requires the Customize Application permission, *assumption (documented platform behavior)*. Today only the System Administrator has it. Setup changes to custom metadata records are recorded in the Setup Audit Trail, *assumption (documented platform behavior)*. See Section 8, open decision 6.

**Data exposure.** Refunds hold no diner personal data: there is no email or contact field on `Refnd_Req__c` (_verified by org query_). The ops permission set is read-only. Hard-coded record IDs: none; the only configuration is custom metadata (`AGENTS.md` hard rule).

## 7. Testing strategy

All cases are in `LateDeliveryRefundServiceTest` unless they are labelled recommended verification. Tests create their own `Mrch_Site__c` and `Drop_Evt__c` records and set `LateDeliveryRefundService.tiersOverride` to two tiers (`Over_Min__c` 20 → 5.00, 40 → 10.00), so they do not depend on production values.

| # | Case | Expected |
| --- | --- | --- |
| T1 | Insert drop-off, `Late_Min__c = 21`, `Site__c` set, `Ord_Ref__c = 'A-1'` | One `Refnd_Req__c`: `Rsn__c = 'Late'`, `Amt__c = 5.00`, `Appr__c = true`, `Chrg_Back_Site__c = false`, `Ord_Ref__c = 'A-1'`, `Site__c` = the storefront, `Name = 'Late delivery A-1'` |
| T2 | Boundaries: `Late_Min__c` = 20, 40, 41, 0, -5, blank | 20 → none; 40 → 5.00; 41 → 10.00; 0, -5, blank → none |
| T3 | `Ord_Ref__c` blank or spaces only | No refund |
| T4 | `Is_Arch__c = true`, `Late_Min__c = 45` | No refund |
| T5 | `Migr_Btch__c = 'B1'`, `Late_Min__c = 45` (load-bearing: open decision 1) | No refund |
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
| T18 | `System.runAs` a user with `Late_Delivery_Make_Good_Ops`: `SELECT Site__c, Ord_Ref__c, Rsn__c, Amt__c, Appr__c, Chrg_Back_Site__c FROM Refnd_Req__c WITH USER_MODE` | Query succeeds and returns the refund |
| T19 | Refund insert fails for one record: tiers override sets the `Over_Min__c = 40` tier amount to `1000000000000000` (exceeds `Amt__c` Currency(16,2)); drop-offs at 30 and 50 minutes inserted with `Database.insert(list, false)` | The failing drop-off returns the database error (`addError`); the other drop-off and its refund are saved |

Recommended verification (manual, in a sandbox):

- **M1 — page.** Activate `Mrch_Site_Record_Page`. As a user with `Pronto_Ops_Data` and `Late_Delivery_Make_Good_Ops`, open a storefront that has one `Late` and one `Cold` refund linked by `Site__c`. Only the `Late` refund shows in "Late Delivery Refunds". Existing fields and related lists still show.
- **M2 — no-deploy change.** In Setup, change `Late_Refund_Tier.Over_20_Min` to `Over_Min__c = 25`, `Amt__c = 6.00`. A new drop-off at 24 minutes creates nothing; at 26 minutes creates 6.00.
- **M3 — Hub copy end to end.** Run one nightly Hub copy into the sandbox as the Hub user with `Late_Delivery_Make_Good_Hub_Sync`. Check that `Drop_Evt__c.Site__c` is filled and that refunds are created only for late, non-archived, non-migrated drop-offs.
- **M4 — migrated marker (blocking check for open decision 1).** Confirm with the Hub team which field marks the 2021 migration and what new nightly copies put in `Migr_Btch__c`, `Src_Sys_Cd__c`, and `Hub_Id__c`.

No Flow Tests: the change has no flows. Tests are written, not run; nothing in this spec claims they pass.

## 8. Open decisions

### Open

1. **Which field marks a migrated drop-off? (blocking for delivery).** The user said migrated drop-offs never get a refund, but no field says "migrated". Candidates on `Drop_Evt__c` (_verified by org query_):
   - `Migr_Btch__c` — "Migration batch that loaded these hand-offs into Salesforce."
   - `Src_Sys_Cd__c` — "System that first created these hand-offs." (values `Hub`, `Salesforce`, `Order platform`, `Spreadsheet`)
   - `Hub_Id__c` — "Record ID in the old Hub system, kept so these hand-offs can be traced back after the 2021 migration."

   The nightly Hub copy probably also sets `Src_Sys_Cd__c = 'Hub'` and `Hub_Id__c`, so using either would exclude every new drop-off and the feature would create nothing (*assumption*). `Drop_Evt__c` has 0 records, so the data cannot settle it. **Recommended default:** migrated means `Migr_Btch__c` is not blank. The `Migr_Btch__c` check in `LateDeliveryRefundService` and test T5 are `Conditional:` on this decision. This reads a field that `AGENTS.md` says to ignore; the user's "migrated drop-offs never get a refund" makes this one read part of the task (see Resolved). Confirm with check M4 before build.
2. **Which user runs the nightly Hub copy? (blocking for delivery).** No user dedicated to the Hub copy exists in the org (_verified by org query_). Assign `Late_Delivery_Make_Good_Hub_Sync` to `<Hub nightly copy user>` in Setup (Users → Permission Set Assignments). Without it, the `WITH USER_MODE` query fails and every drop-off save from the Hub fails. If the Hub copy runs as the System Administrator, assign it to that user.
3. **How does the Hub copy fill `Drop_Evt__c.Site__c`? (blocking for delivery of responsibility 5; non-blocking for refunds).** The user said the Hub copy can send the storefront (*user decision*). `Mrch_Site__c` has no external ID field (_verified by org query_), so the copy must send the Salesforce record ID of the `Mrch_Site__c`. **Recommended default:** the Hub team maps its site ID to the Salesforce ID with a lookup on `Mrch_Site__c.Hub_Id__c` before the load. Alternative proposal: mark `Mrch_Site__c.Hub_Id__c` as an External ID so the copy can upsert by relationship. That changes a Hub migration field and is out of scope here. If `Site__c` is blank, the refund is still created, but it does not show on the storefront page until a later update fills it (step 6 in Section 4).
4. **Who are the Pronto ops users? (blocking for delivery).** The only in-org candidate is `Pronto_Ops_Data` ("Read and edit access to Pronto operations data migrated from the Hub system."), assigned to 1 user, the System Administrator (_verified by org query_). **Default:** assign `Late_Delivery_Make_Good_Ops` in Setup to every user who holds `Pronto_Ops_Data` (`<Pronto ops users>`). This also lets them edit drop-offs by hand without failing the `WITH USER_MODE` check (Section 6).
5. **Activate `Mrch_Site_Record_Page` (blocking for delivery).** Delivered by Setup step: Lightning App Builder → Activation → Assign as Org Default, desktop. This replaces the system default storefront page for everyone who opens a storefront: the System Administrator and holders of `Pronto_Ops_Data`, `Partner_Health_Access`, and `Restaurant_Finder_Access`. The page keeps the layout's fields and related lists, so nothing is removed. Page activation cannot be read with the allowed commands, but no record page exists today (_verified by org query_).
6. **Who edits the threshold and amounts? (non-blocking).** "Ops must be able to change the amounts and the threshold without a deployment" (*user decision*). Custom metadata records meet "without a deployment". Editing them requires Customize Application, which no ops user has, and no ops users exist yet. **Recommended default:** a Pronto admin edits `Late_Refund_Tier__mdt` records in Setup when ops ask. Alternative, if ops must edit the values themselves: replace the custom metadata type with a custom object that ops can edit through a permission set. That alternative adds an object, tab, layout, and permission set rows.
7. **How does the diner get paid? (non-blocking).** `Refnd_Req__c` has no diner field (`ontology.yaml`: diners are identified by `Gst_Email__c`, which neither object has), and nothing in the org reads `Refnd_Req__c` (_verified by org query_: no Apex, flows, triggers, or dependencies). **Assumption:** the ordering platform pays approved refunds by `Ord_Ref__c`. If it needs more, that is a separate change.
8. **Drop-offs that stop qualifying (non-blocking, proposal).** If `Late_Min__c` drops below the threshold or the drop-off is archived after a refund exists, the refund stays. Reversing an approved payment is a business process the requirement does not ask for.
9. **Dedupe query selectivity (non-blocking, proposal).** `Refnd_Req__c.Ord_Ref__c` and `Refnd_Req__c.Rsn__c` are not indexed (_verified by org query_: not unique, not external ID). Above about 200,000 `Refnd_Req__c` rows, a non-selective query in a trigger fails, *assumption (documented platform behavior)*. The object has 0 rows today. Proposal: mark `Refnd_Req__c.Ord_Ref__c` as an External ID (non-unique) to index it before volume grows.
10. **Concurrent saves (non-blocking, proposal).** Two transactions that save drop-offs for the same order at the same moment could each create a refund. The nightly copy is one job, so this is unlikely. Stronger guard (proposal): a unique text field on `Refnd_Req__c` set to the order number for `Late` refunds.
11. **Other proposals (non-blocking).** P1: tabs for `Mrch_Site__c` and `Refnd_Req__c` and a Pronto Ops Lightning app; none exist (_verified by org query_), and users reach storefronts today only through links and URLs. P2: place `Drop_Evt__c.Site__c` on `Drop_Evt__c-Drop Evt Layout` for ops. P3: an ops notification for large refund volumes. P4: integration-only `Drop_Evt__c.Site__c` gets no layout placement in this spec. P5: grant Read on the two new `Site__c` fields to `sfdc_a360_sfcrm_data_extract` if analytics needs them (an integration grant no responsibility needs).
12. **Harness proposals (non-blocking).** Update `ontology.yaml`: set `restaurant` to `meaning: "storefront"`, `sf: "Mrch_Site__c"` (*user decision*, this spec); add `migrated record: "Drop_Evt__c.Migr_Btch__c is not blank"` once open decision 1 is answered; add `late refund: "Refnd_Req__c with Rsn__c = 'Late'. One per order number (Ord_Ref__c)."`. Add to `AGENTS.md`: "The migration-field rule does not apply when the user's rule depends on migration status; then read only the field the ontology names."

**Deployment sequence.**

1. Data model: `Drop_Evt__c.Site__c`, `Refnd_Req__c.Site__c`, `Late_Refund_Tier__mdt`, `Late_Refund_Tier__mdt.Over_Min__c`, `Late_Refund_Tier__mdt.Amt__c`.
2. Records: `Late_Refund_Tier.Over_20_Min`, `Late_Refund_Tier.Over_40_Min`.
3. Permission sets: `Late_Delivery_Make_Good_Ops`, `Late_Delivery_Make_Good_Hub_Sync`.
4. Apex: `LateDeliveryRefundService`, `LateDeliveryRefundServiceTest`, `DropEvtTrigger` (run `LateDeliveryRefundServiceTest`). The trigger is live as soon as it deploys.
5. UX: retrieve `Refnd_Req__c-Refnd Req Layout`, update it, then deploy it with `Mrch_Site_Record_Page`.
6. Setup steps (blocking for delivery): assign `Late_Delivery_Make_Good_Hub_Sync` to the Hub user (decision 2) **before the next nightly copy**; assign `Late_Delivery_Make_Good_Ops` to ops users (decision 4); activate the page (decision 5).
7. External: the Hub team adds the storefront ID to the nightly copy (decision 3).

Backfill: none. `Drop_Evt__c` and `Refnd_Req__c` have 0 records (_verified by org query_).

### Resolved

- **User decisions:** "restaurant" = `Mrch_Site__c`; `Restaurant__c` is not used. $5 for 21–40 minutes late, $10 for more than 40; amounts and threshold changeable without deployment. `Appr__c = true` on creation. `Chrg_Back_Site__c = false`. The nightly Hub copy sends the storefront for each drop-off. One `Late` refund per order number; if one exists, create nothing. Archived and migrated drop-offs never get a refund.
- **"More than 20 minutes late"** means `Late_Min__c > 20`. `Late_Min__c` has scale 0, so 21 is the first qualifying value (*assumption*, from field definition _verified by org query_).
- **Answers to the feature-map open questions:** 1 → `Mrch_Site__c` (*user decision*). 2 → new `Refnd_Req__c.Site__c` copied from new `Drop_Evt__c.Site__c` (*user decision* that Hub sends it; field design *assumption*). 3 → open decision 7. 4 → tiered via custom metadata (*user decision*). 5 → approved (*user decision*). 6 → Pronto pays (*user decision*). 7 → dedupe by `Ord_Ref__c` + `Rsn__c = 'Late'`, so no link to `Drop_Evt__c` is needed (*user decision*). 8 → after insert and after update on relevant field changes; arrival by nightly Hub copy (_verified by org query_ `Hub_Sync_Dt__c` description); volume Not specified, designed for 200-record chunks (*assumption*). 9 → archived and migrated excluded (*user decision*); blank `Late_Min__c` or `Ord_Ref__c` skipped (*assumption*). 10 → custom metadata; no existing setting (_verified by org query_). 11 → new record page; new permission sets.
- **No existing reuse candidate** for the threshold (no custom metadata types, custom settings, or matching labels), for a storefront link on drop-offs or refunds, or for a storefront record page (_verified by org query_).
- **`Pronto_Ops_Data` is not widened:** 49 object and 1,116 field permission rows (_verified by org query_). New dedicated permission sets instead (design rule).
- **Duplicate rule rejected** as the dedupe mechanism: it would also block a second diner-filed `Late` refund, which changes behavior for manual writers. It cannot dedupe within one batch either.
- **Record-triggered flow rejected:** cannot guarantee one refund per order inside one batch (Section 3, point 2).
- **Custom LWC rejected:** the standard Dynamic Related List filters by `Rsn__c` without code.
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
| 11 | Create | FlexiPage | `Mrch_Site_Record_Page` | force-app/late_delivery_make_good/flexipages | Storefront page with a list filtered to `Late` refunds |
| 12 | Update | Layout | `Refnd_Req__c-Refnd Req Layout` | force-app/main/default/layouts | Show the storefront on the refund record |
| 13 | Create | PermissionSet | `Late_Delivery_Make_Good_Ops` | force-app/late_delivery_make_good/permissionsets | Ops read access to late refunds and the new `Site__c` field |
| 14 | Create | PermissionSet | `Late_Delivery_Make_Good_Hub_Sync` | force-app/late_delivery_make_good/permissionsets | Hub copy user sets `Site__c` and passes the `WITH USER_MODE` refund check |

The nightly Hub copy sets a new storefront lookup on each drop-off. An Apex trigger reads tiers from custom metadata and creates one approved, Pronto-paid `Late` refund per order, linked to the storefront. A new storefront record page lists those refunds for ops.

Total: 14 · Create: 13 · Update: 1 · Delete: 0
