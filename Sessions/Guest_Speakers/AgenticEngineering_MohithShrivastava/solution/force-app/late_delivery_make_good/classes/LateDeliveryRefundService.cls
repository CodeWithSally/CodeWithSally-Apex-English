/**
 * @description Late Delivery Make-Good: creates one approved, Pronto-paid 'Late' refund
 * (Refnd_Req__c) per order number when a drop-off (Drop_Evt__c) is saved more
 * than the threshold number of minutes late. Tiers and threshold come from
 * Late_Refund_Tier__mdt. Spec: docs/specs/late-delivery-make-good-spec.md.
 *
 * Called only from DropEvtTrigger (after insert, after update).
 */
public with sharing class LateDeliveryRefundService {
  @TestVisible
  private static final String REASON_LATE = 'Late';
  private static final String NAME_PREFIX = 'Late delivery ';
  private static final Integer NAME_MAX_LENGTH = 80;

  /**
   * Existing Late refunds for the orders; {0} is the field list. Filters only on fields that
   * the people who save drop-offs today (Pronto_Ops_Data) can read. Runs in user mode through
   * AccessLevel.USER_MODE: a dynamic query cannot also carry a WITH USER_MODE clause.
   */
  private static final String EXISTING_LATE_REFUNDS_QUERY = 'SELECT {0} FROM Refnd_Req__c WHERE Rsn__c = :reason AND Ord_Ref__c IN :orderRefs';

  /** Fields whose change on update can make a drop-off newly qualify or fill a storefront. */
  private static final List<Schema.SObjectField> CANDIDATE_FIELDS = new List<Schema.SObjectField>{
    Drop_Evt__c.Late_Min__c,
    Drop_Evt__c.Ord_Ref__c,
    Drop_Evt__c.Is_Arch__c,
    Drop_Evt__c.Migr_Btch__c,
    Drop_Evt__c.Site__c
  };

  /** Lets tests supply tiers so they do not depend on the values ops set in Setup. */
  @TestVisible
  private static List<Late_Refund_Tier__mdt> tiersOverride;

  /**
   * Lets a test stand in for two saves running at once: the existing-refund check sees
   * nothing, as if another transaction committed its refund after this one read.
   */
  @TestVisible
  private static Boolean simulateConcurrentSave = false;

  /**
   * @description Creates missing Late refunds for late drop-offs and fills a blank
   * storefront on existing ones. One SOQL query and at most two DML statements per call.
   * @param newRecords Trigger.new
   * @param oldMap Trigger.oldMap (null on insert)
   */
  public static void handleDropOffs(
    List<Drop_Evt__c> newRecords,
    Map<Id, Drop_Evt__c> oldMap
  ) {
    List<Late_Refund_Tier__mdt> tiers = tiersOverride != null
      ? tiersOverride
      : Late_Refund_Tier__mdt.getAll().values();
    if (tiers.isEmpty()) {
      return;
    }
    Map<String, Drop_Evt__c> dropOffByOrder = firstEligibleByOrder(
      newRecords,
      oldMap,
      lowestThreshold(tiers)
    );
    if (dropOffByOrder.isEmpty()) {
      return;
    }
    // A saver who cannot read Refnd_Req__c.Site__c cannot tell whether a storefront is blank,
    // so their save creates refunds but fills no storefront (spec Section 11, finding 4).
    Boolean canReadStorefront = Schema.SObjectType.Refnd_Req__c.fields.Site__c.isAccessible();
    List<Refnd_Req__c> existing = existingLateRefunds(
      dropOffByOrder.values(),
      canReadStorefront
    );

    // System mode: amount, approval, and payer are Pronto's automated decision,
    // so the saving user needs no Create on refunds (spec Section 6).
    insertRefunds(dropOffByOrder, existing, tiers);
    if (canReadStorefront) {
      fillStorefronts(dropOffByOrder, existing);
    }
  }

  /**
   * @description Eligible drop-offs keyed by order; the first one per order number wins
   * (one Late refund per order).
   * @param newRecords Trigger.new
   * @param oldMap Trigger.oldMap (null on insert)
   * @param threshold Lowest tier Over_Min__c
   * @return Drop-off per orderKey
   */
  private static Map<String, Drop_Evt__c> firstEligibleByOrder(
    List<Drop_Evt__c> newRecords,
    Map<Id, Drop_Evt__c> oldMap,
    Decimal threshold
  ) {
    Map<String, Drop_Evt__c> dropOffByOrder = new Map<String, Drop_Evt__c>();
    for (Drop_Evt__c dropOff : newRecords) {
      if (isCandidate(dropOff, oldMap) && isEligible(dropOff, threshold)) {
        String key = orderKey(dropOff.Ord_Ref__c);
        if (!dropOffByOrder.containsKey(key)) {
          dropOffByOrder.put(key, dropOff);
        }
      }
    }
    return dropOffByOrder;
  }

  /**
   * @description Existing Late refunds (archived or not) for the drop-offs' orders.
   * @param dropOffs Eligible drop-offs
   * @param withStorefront Also select Site__c (the running user can read it)
   * @return Matching Refnd_Req__c rows
   */
  private static List<Refnd_Req__c> existingLateRefunds(
    List<Drop_Evt__c> dropOffs,
    Boolean withStorefront
  ) {
    if (simulateConcurrentSave) {
      return new List<Refnd_Req__c>();
    }
    Set<String> orderRefs = new Set<String>();
    for (Drop_Evt__c dropOff : dropOffs) {
      orderRefs.add(dropOff.Ord_Ref__c.trim());
    }
    String fields = withStorefront
      ? 'Id, Ord_Ref__c, Site__c'
      : 'Id, Ord_Ref__c';
    return Database.queryWithBinds(
      String.format(EXISTING_LATE_REFUNDS_QUERY, new List<String>{ fields }),
      new Map<String, Object>{
        'reason' => REASON_LATE,
        'orderRefs' => orderRefs
      },
      AccessLevel.USER_MODE
    );
  }

  /**
   * @description Inserts one approved, Pronto-paid Late refund, in system mode, for each order
   * that has no Late refund yet; any existing one blocks creation.
   * @param dropOffByOrder Eligible drop-off per orderKey
   * @param existing Existing Late refunds
   * @param tiers Refund tiers
   */
  private static void insertRefunds(
    Map<String, Drop_Evt__c> dropOffByOrder,
    List<Refnd_Req__c> existing,
    List<Late_Refund_Tier__mdt> tiers
  ) {
    Map<String, Drop_Evt__c> remaining = dropOffByOrder.clone();
    for (Refnd_Req__c refund : existing) {
      remaining.remove(orderKey(refund.Ord_Ref__c));
    }
    List<Drop_Evt__c> sources = remaining.values();
    if (sources.isEmpty()) {
      return;
    }
    List<Refnd_Req__c> refunds = new List<Refnd_Req__c>();
    for (Drop_Evt__c dropOff : sources) {
      refunds.add(buildRefund(dropOff, amountFor(dropOff.Late_Min__c, tiers)));
    }
    LateDeliveryRefundWriter.insertRefunds(refunds, sources);
  }

  /**
   * @description Fills a blank storefront on existing Late refunds, in system mode; never overwrites one.
   * @param dropOffByOrder Eligible drop-off per orderKey
   * @param existing Existing Late refunds
   */
  private static void fillStorefronts(
    Map<String, Drop_Evt__c> dropOffByOrder,
    List<Refnd_Req__c> existing
  ) {
    List<Refnd_Req__c> fills = new List<Refnd_Req__c>();
    List<Drop_Evt__c> sources = new List<Drop_Evt__c>();
    for (Refnd_Req__c refund : existing) {
      Drop_Evt__c source = dropOffByOrder.get(orderKey(refund.Ord_Ref__c));
      if (source != null && refund.Site__c == null && source.Site__c != null) {
        fills.add(new Refnd_Req__c(Id = refund.Id, Site__c = source.Site__c));
        sources.add(source);
      }
    }
    if (!fills.isEmpty()) {
      LateDeliveryRefundWriter.updateRefunds(fills, sources);
    }
  }

  private static Boolean isCandidate(
    Drop_Evt__c dropOff,
    Map<Id, Drop_Evt__c> oldMap
  ) {
    if (oldMap == null) {
      return true;
    }
    Drop_Evt__c old = oldMap.get(dropOff.Id);
    for (Schema.SObjectField field : CANDIDATE_FIELDS) {
      if (dropOff.get(field) != old.get(field)) {
        return true;
      }
    }
    return false;
  }

  /**
   * @description Late beyond the threshold, has an order number, not archived, not migrated.
   * Migrated means Migr_Btch__c is not blank (ontology.yaml "migrated record").
   * @param dropOff Drop-off to check
   * @param threshold Lowest tier Over_Min__c
   * @return True when the drop-off qualifies for a Late refund
   */
  private static Boolean isEligible(Drop_Evt__c dropOff, Decimal threshold) {
    return dropOff.Late_Min__c != null &&
      dropOff.Late_Min__c > threshold &&
      String.isNotBlank(dropOff.Ord_Ref__c) &&
      !dropOff.Is_Arch__c &&
      String.isBlank(dropOff.Migr_Btch__c);
  }

  private static Decimal lowestThreshold(List<Late_Refund_Tier__mdt> tiers) {
    Decimal lowest = tiers[0].Over_Min__c;
    for (Late_Refund_Tier__mdt tier : tiers) {
      lowest = Math.min(lowest, tier.Over_Min__c);
    }
    return lowest;
  }

  /**
   * @description Amount of the tier with the highest Over_Min__c that lateMinutes exceeds.
   * @param lateMinutes Drop_Evt__c.Late_Min__c, already above the lowest threshold
   * @param tiers Refund tiers
   * @return Refund amount
   */
  private static Decimal amountFor(
    Decimal lateMinutes,
    List<Late_Refund_Tier__mdt> tiers
  ) {
    Late_Refund_Tier__mdt match;
    for (Late_Refund_Tier__mdt tier : tiers) {
      if (
        lateMinutes > tier.Over_Min__c &&
        (match == null ||
        tier.Over_Min__c > match.Over_Min__c)
      ) {
        match = tier;
      }
    }
    return match.Amt__c;
  }

  private static Refnd_Req__c buildRefund(Drop_Evt__c dropOff, Decimal amount) {
    String orderRef = dropOff.Ord_Ref__c.trim();
    return new Refnd_Req__c(
      Name = (NAME_PREFIX + orderRef).left(NAME_MAX_LENGTH),
      Ord_Ref__c = orderRef,
      Rsn__c = REASON_LATE,
      Amt__c = amount,
      Appr__c = true,
      Chrg_Back_Site__c = false,
      Site__c = dropOff.Site__c,
      // Unique: the database rejects a second automatic Late refund for the order.
      Late_Ord_Key__c = orderKey(orderRef)
    );
  }

  /**
   * @description Trimmed, lower-cased order number; matches SOQL's case-insensitive text comparison.
   * @param orderRef Ord_Ref__c value
   * @return Map key for the order
   */
  private static String orderKey(String orderRef) {
    return orderRef.trim().toLowerCase();
  }
}
