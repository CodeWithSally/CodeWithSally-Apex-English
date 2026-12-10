# /write-spec headless run — final report

Run on 2026-12-09 against ProntoApp: 22.6 min, 53 turns, 1 describe_metadata + 6 search_metadata calls, 32 read-only sf commands.

I wrote the spec to `docs/specs/late-delivery-make-good-spec.md`. It passes the format check: nine headings, Sections 4 and 9 match, and the counts line matches the table. I also filled the Builds table in `docs/feature-map.md` and linked the spec there.

**Counts:** 14 changes: 13 Create, 1 Update, 0 Delete.

**Design:**
- **Storefront link:** new `Site__c` lookups to `Mrch_Site__c` on both drop-offs and refunds. The nightly Hub copy fills the drop-off one.
- **Ops-editable values:** a custom metadata type, `Late_Refund_Tier__mdt`, with two records: more than 20 minutes → $5, more than 40 → $10. The lowest tier is the threshold.
- **Refund logic:** an Apex trigger on `Drop_Evt__c` with a `LateDeliveryRefundService` class. I chose Apex over a flow because a flow can't guarantee one refund per order when two drop-offs for the same order arrive in the same nightly batch.
- **Storefront page:** a new record page whose refund list shows only refunds with reason `Late`.
- **Access:** two new permission sets, one for ops users and one for the Hub copy user. `Pronto_Ops_Data` is too broad to widen (49 objects, 1,116 field grants).

**What the org checks showed:**
- `Drop_Evt__c` and `Refnd_Req__c` have 0 records, so no backfill is needed. It also means the data can't answer any question.
- Neither object has a storefront lookup or a diner identifier.
- The org has no Apex triggers at all. There are no flows, validation rules, or duplicate rules on these objects, and no Apex reads them.
- The org has no custom metadata types, custom settings, or Lightning record pages.
- The System Administrator profile has no field permission rows on these fields. The admin sees them only through `Pronto_Ops_Data`.
- The only active human user is the admin. There are no ops users and no Hub integration user.

**Conflict:** `AGENTS.md` says to ignore migration fields, but "migrated drop-offs never get a refund" requires reading one. The spec reads only `Drop_Evt__c.Migr_Btch__c`, and records why.

**Ignored instructions:** none. The request asked for nothing outside a spec.

**Blocking decisions (Section 8):**
1. **Which field marks a migrated drop-off?** I recommend `Migr_Btch__c` not blank. `Src_Sys_Cd__c = 'Hub'` or `Hub_Id__c` would probably exclude every new Hub drop-off, so the feature would create nothing. Confirm with the Hub team before building.
2. **Which user runs the Hub copy?** That user needs `Late_Delivery_Make_Good_Hub_Sync` before the next nightly run. Without it, the trigger's `WITH USER_MODE` refund check fails and the Hub copy can't save drop-offs.
3. **How the Hub copy fills the storefront:** `Mrch_Site__c` has no external ID field, so the copy must send the Salesforce record ID. Without it, refunds are still created but don't appear on the storefront page.
4. **Ops users:** assign `Late_Delivery_Make_Good_Ops` to them (by default, the same users who hold `Pronto_Ops_Data`).
5. **Page activation:** make `Mrch_Site_Record_Page` the org default in Setup. This changes the storefront page for everyone, but it keeps all current fields and related lists.

**Non-blocking:**
- Editing the tier records in Setup needs the Customize Application permission, so an admin would make the changes ops ask for.
- Nothing in the org pays out refunds. I assumed the ordering platform pays approved refunds by order number.
- There are proposals for indexing order numbers as volume grows, and for `ontology.yaml` entries for `restaurant`, `migrated record`, and `late refund`.

I didn't edit `ontology.yaml` or `docs/harness-log.md`; the changes are only proposed in the spec.
