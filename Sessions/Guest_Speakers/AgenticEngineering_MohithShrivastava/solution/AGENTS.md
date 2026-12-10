# Agent instructions — Pronto

Pronto is a food delivery company. This repo holds the Salesforce side of its
operations: storefronts, couriers, drop-offs, refunds. The org (`ProntoApp`) has
years of metadata created in Setup that is **not** in this repo.

## Ground before you build
- Before naming, reusing, or creating any object, field, flow, or permission,
  look it up in the org with the `salesforce-metadata-grounding` MCP server
  (`describe_metadata` → `search_metadata` → `query_metadata`). Follow the
  `platform-metadata-grounding-get` skill. Never propose a new object or field
  until a search says no match was found in the org catalog.
- Check `ontology.yaml` before mapping a business term to a Salesforce object.
  If a term is missing or ambiguous, stop and ask. Don't guess.
- API names here are abbreviated legacy names (`Mrch_Site__c`, `Drop_Evt__c`).
  The meaning is in the descriptions, not the names. Quote the description
  when you cite an object or field.

## Where things live
- Features live in `force-app/<feature>/`. Update `docs/feature-map.md` in the
  same change.
- Metadata you depend on but don't own (retrieved from the org) goes in
  `force-app/main/default/`.
- Existing features to copy patterns from: `restaurant_finder`, `partner_health`
  (see `docs/feature-map.md`).

## Spec before you build
- A feature that spans several metadata types or sessions gets a spec first:
  run `/write-spec`. Specs live in `docs/specs/`. Skip it for bug fixes and
  one-file changes.
- Specs are anchored: when behavior changes, update the spec in the same change.

## Improve the harness
- When a human corrects you, propose the harness change that would have
  prevented it (an `ontology.yaml` term, a rule here, a test, a check) and add
  a row to `docs/harness-log.md`.

## Hard rules
- All SOQL in Apex runs `WITH USER_MODE`.
- Every test-only override (an injected stub, a fake setting, a substitute
  record) needs at least one test that runs without it.
- Never hardcode record IDs. Use Custom Metadata, Custom Labels, or Custom Settings.
- Don't use the migration and sync fields on every object (`Hub_*`, `Dq_*`,
  `Ext_Ref_*`, `Migr_Btch__c`, `Lgcy_Sts_Cd__c`, `Bi_Exp__c`, `Pii_Cls__c`, etc.)
  in business logic, unless the requirement depends on migration or sync
  status. Then read only the field `ontology.yaml` names for it.
