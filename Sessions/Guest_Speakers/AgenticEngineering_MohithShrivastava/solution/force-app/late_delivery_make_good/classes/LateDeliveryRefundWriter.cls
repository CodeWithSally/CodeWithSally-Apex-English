/**
 * @description Saves late-delivery refunds (Refnd_Req__c) in system mode and maps each failed
 * row back to the drop-off (Drop_Evt__c) that caused it. Used only by LateDeliveryRefundService.
 * Spec: docs/specs/late-delivery-make-good-spec.md, Sections 4 and 11.
 */
public with sharing class LateDeliveryRefundWriter {
  private static final String ORDER_KEY_FIELD = 'Late_Ord_Key__c';

  /** Cached describe result; see orderKeyIsOnlyUniqueField. */
  private static Boolean orderKeyIsOnlyUnique;

  /**
   * @description Inserts refunds in system mode; reports failures on their drop-offs.
   * @param refunds New refunds
   * @param sources Drop-off that caused each refund, same order
   */
  public static void insertRefunds(
    List<Refnd_Req__c> refunds,
    List<Drop_Evt__c> sources
  ) {
    reportFailures(
      Database.insert(refunds, false, AccessLevel.SYSTEM_MODE),
      sources
    );
  }

  /**
   * @description Updates refunds in system mode; reports failures on their drop-offs.
   * @param refunds Refunds to update
   * @param sources Drop-off that caused each update, same order
   */
  public static void updateRefunds(
    List<Refnd_Req__c> refunds,
    List<Drop_Evt__c> sources
  ) {
    reportFailures(
      Database.update(refunds, false, AccessLevel.SYSTEM_MODE),
      sources
    );
  }

  /**
   * @description Fail loud: each failed row rejects its source drop-off with the database error.
   * The one exception is a refund that another transaction already created for the order.
   * @param results Save results, in the same order as sources
   * @param sources Drop-off that caused each saved row
   */
  private static void reportFailures(
    List<Database.SaveResult> results,
    List<Drop_Evt__c> sources
  ) {
    for (Integer i = 0; i < results.size(); i++) {
      if (!results[i].isSuccess() && !isAlreadyCreated(results[i])) {
        List<String> messages = new List<String>();
        for (Database.Error error : results[i].getErrors()) {
          messages.add(error.getMessage());
        }
        sources[i]
          .addError(
            'Late delivery refund could not be saved: ' +
            String.join(messages, '; ')
          );
      }
    }
  }

  /**
   * @description True only when every error is DUPLICATE_VALUE and Late_Ord_Key__c is the only
   * unique field on Refnd_Req__c: another transaction committed this order's automatic Late
   * refund after this one checked. Any other error is a real failure.
   * @param result Failed save result
   * @return True when the refund already exists
   */
  private static Boolean isAlreadyCreated(Database.SaveResult result) {
    for (Database.Error error : result.getErrors()) {
      if (
        error.getStatusCode() != StatusCode.DUPLICATE_VALUE ||
        !orderKeyIsOnlyUniqueField()
      ) {
        return false;
      }
    }
    return true;
  }

  /**
   * @description The platform hides the field name of a DUPLICATE_VALUE error (getFields() is
   * empty, the message says "<unknown>") from a user who cannot read the field. So the
   * duplicate is attributed to Late_Ord_Key__c only while no other field on Refnd_Req__c is
   * unique. If one is added, duplicates become ambiguous and fail loud.
   * @return True when Late_Ord_Key__c is the only unique field on Refnd_Req__c
   */
  private static Boolean orderKeyIsOnlyUniqueField() {
    if (orderKeyIsOnlyUnique == null) {
      orderKeyIsOnlyUnique = true;
      for (
        Schema.SObjectField field : Schema.SObjectType.Refnd_Req__c.fields.getMap()
          .values()
      ) {
        Schema.DescribeFieldResult describe = field.getDescribe();
        if (describe.isUnique() && describe.getName() != ORDER_KEY_FIELD) {
          orderKeyIsOnlyUnique = false;
        }
      }
    }
    return orderKeyIsOnlyUnique;
  }
}
