/**
 * @description Fixtures for LateDeliveryRefundServiceTest: test users with the feature's
 * permission sets, storefronts, drop-offs, refunds, and readers for the refunds created.
 *
 * Fixture DML is explicitly `as system`: at API 69.0 plain DML in test code runs in
 * user mode, and the Hub user's own right to write drop-off fields is outside this
 * feature. Reads run WITH USER_MODE as the calling (runAs) user.
 */
@IsTest
public class LateDeliveryTestData {
  public static final String SITE_A = 'LDMG Site A';
  public static final String SITE_B = 'LDMG Site B';
  public static final String HUB_PS = 'Late_Delivery_Make_Good_Hub_Sync';
  public static final String OPS_PS = 'Late_Delivery_Make_Good_Ops';
  /** Existing org permission set held by the people who save drop-offs today. */
  public static final String PRONTO_OPS_DATA_PS = 'Pronto_Ops_Data';
  public static final String PROFILE_SALESFORCE = 'Minimum Access - Salesforce';
  private static final String PROFILE_INTEGRATION = 'Minimum Access - API Only Integrations';
  private static final String INTEGRATION_PSL = 'SalesforceAPIIntegrationPsl';

  private static String runnerUsername() {
    return 'ldmg.runner@' + UserInfo.getOrganizationId() + '.test';
  }

  /**
   * @description For @TestSetup: the runner user (Hub Sync + Ops) and storefronts SITE_A, SITE_B.
   */
  public static void createRunnerAndSites() {
    System.runAs(new User(Id = UserInfo.getUserId())) {
      User runner = newUser('ldmgrun', runnerUsername(), PROFILE_SALESFORCE);
      insert as system runner;
      assignPermissionSets(runner.Id, new List<String>{ HUB_PS, OPS_PS });
    }
    insert as system new List<Mrch_Site__c>{
      new Mrch_Site__c(Name = SITE_A),
      new Mrch_Site__c(Name = SITE_B)
    };
  }

  /**
   * @description The runner user created by createRunnerAndSites.
   * @return User holding Late_Delivery_Make_Good_Hub_Sync and Late_Delivery_Make_Good_Ops
   */
  public static User runner() {
    String username = runnerUsername();
    return [SELECT Id FROM User WHERE Username = :username WITH USER_MODE];
  }

  /**
   * @description An unsaved user with the given profile.
   * @param alias User alias, also used in the last name
   * @param username Unique username
   * @param profileName Profile name
   * @return Unsaved User
   */
  public static User newUser(
    String alias,
    String username,
    String profileName
  ) {
    Profile p = [
      SELECT Id
      FROM Profile
      WHERE Name = :profileName
      WITH USER_MODE
    ];
    return new User(
      Alias = alias,
      Username = username,
      Email = 'ldmg@example.com',
      LastName = 'LDMG ' + alias,
      ProfileId = p.Id,
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US',
      LocaleSidKey = 'en_US',
      TimeZoneSidKey = 'America/Los_Angeles'
    );
  }

  /**
   * @description Assigns permission sets by name; fails if any is missing from the org.
   * @param userId Assignee
   * @param names Permission set API names
   */
  public static void assignPermissionSets(Id userId, List<String> names) {
    List<PermissionSetAssignment> assignments = new List<PermissionSetAssignment>();
    for (PermissionSet ps : [
      SELECT Id
      FROM PermissionSet
      WHERE Name IN :names
      WITH USER_MODE
    ]) {
      assignments.add(
        new PermissionSetAssignment(
          AssigneeId = userId,
          PermissionSetId = ps.Id
        )
      );
    }
    Assert.areEqual(
      names.size(),
      assignments.size(),
      'All permission sets must exist in the org'
    );
    insert as system assignments;
  }

  /**
   * @description A user set up like the people who save drop-offs today: Pronto_Ops_Data
   * only, none of this feature's permission sets.
   * @return Saved User
   */
  public static User prontoOpsDataUser() {
    User u = newUser(
      'ldmgpod',
      'ldmg.pod@' + UserInfo.getOrganizationId() + '.test',
      PROFILE_SALESFORCE
    );
    System.runAs(new User(Id = UserInfo.getUserId())) {
      insert as system u;
      assignPermissionSets(u.Id, new List<String>{ PRONTO_OPS_DATA_PS });
    }
    return u;
  }

  /**
   * @description An API-only integration user with no feature access.
   * Uses the org's single Salesforce Integration license, so call it once per test method.
   * @return Saved User
   */
  public static User integrationUser() {
    User u = newUser(
      'ldmgint',
      'ldmg.int@' + UserInfo.getOrganizationId() + '.test',
      PROFILE_INTEGRATION
    );
    System.runAs(new User(Id = UserInfo.getUserId())) {
      insert as system u;
    }
    return u;
  }

  /**
   * @description An API-only integration user set up like the one that runs the nightly
   * Hub copy: SalesforceAPIIntegrationPsl and Late_Delivery_Make_Good_Hub_Sync only.
   * Uses the org's single Salesforce Integration license, so call it once per test method.
   * @return Saved User
   */
  public static User hubSyncUser() {
    User u = integrationUser();
    System.runAs(new User(Id = UserInfo.getUserId())) {
      PermissionSetLicense psl = [
        SELECT Id
        FROM PermissionSetLicense
        WHERE DeveloperName = :INTEGRATION_PSL
        WITH USER_MODE
      ];
      insert as system new PermissionSetLicenseAssign(
        AssigneeId = u.Id,
        PermissionSetLicenseId = psl.Id
      );
      assignPermissionSets(u.Id, new List<String>{ HUB_PS });
    }
    return u;
  }

  /**
   * @description Sets the service's tiers to > 20 min → 5.00 and > 40 min → 10.00, independent of Setup.
   */
  public static void useStandardTiers() {
    LateDeliveryRefundService.tiersOverride = new List<Late_Refund_Tier__mdt>{
      new Late_Refund_Tier__mdt(Over_Min__c = 20, Amt__c = 5.00),
      new Late_Refund_Tier__mdt(Over_Min__c = 40, Amt__c = 10.00)
    };
  }

  /**
   * @description Id of a storefront created by createRunnerAndSites.
   * @param name SITE_A or SITE_B
   * @return Mrch_Site__c Id
   */
  public static Id siteId(String name) {
    return [SELECT Id FROM Mrch_Site__c WHERE Name = :name WITH USER_MODE].Id;
  }

  /**
   * @description An unsaved drop-off.
   * @param orderRef Ord_Ref__c
   * @param lateMinutes Late_Min__c
   * @return Unsaved Drop_Evt__c
   */
  public static Drop_Evt__c dropOff(String orderRef, Decimal lateMinutes) {
    return new Drop_Evt__c(
      Name = 'Drop ' + orderRef,
      Ord_Ref__c = orderRef,
      Late_Min__c = lateMinutes
    );
  }

  /**
   * @description An unsaved, unapproved refund of 1.00.
   * @param orderRef Ord_Ref__c
   * @param reason Rsn__c
   * @param site Site__c (may be null)
   * @return Unsaved Refnd_Req__c
   */
  public static Refnd_Req__c refund(String orderRef, String reason, Id site) {
    return new Refnd_Req__c(
      Name = 'Existing ' + orderRef,
      Ord_Ref__c = orderRef,
      Rsn__c = reason,
      Amt__c = 1,
      Site__c = site
    );
  }

  /**
   * @description All Late refunds, ordered by order number.
   * @return Refnd_Req__c rows with Rsn__c = 'Late'
   */
  public static List<Refnd_Req__c> lateRefunds() {
    return [
      SELECT
        Id,
        Name,
        Ord_Ref__c,
        Rsn__c,
        Amt__c,
        Appr__c,
        Chrg_Back_Site__c,
        Site__c
      FROM Refnd_Req__c
      WHERE Rsn__c = 'Late'
      WITH USER_MODE
      ORDER BY Ord_Ref__c
    ];
  }

  /**
   * @description Late refund amount per order number.
   * @return Amt__c by Ord_Ref__c
   */
  public static Map<String, Decimal> lateAmountsByOrder() {
    Map<String, Decimal> amounts = new Map<String, Decimal>();
    for (Refnd_Req__c r : lateRefunds()) {
      amounts.put(r.Ord_Ref__c, r.Amt__c);
    }
    return amounts;
  }

  /**
   * @description Number of Late refunds per amount.
   * @return Count keyed by the amount at scale 2 (for example '5.00')
   */
  public static Map<String, Integer> lateCountsByAmount() {
    Map<String, Integer> counts = new Map<String, Integer>();
    for (Refnd_Req__c r : lateRefunds()) {
      String key = String.valueOf(r.Amt__c.setScale(2));
      Integer count = counts.get(key);
      counts.put(key, count == null ? 1 : count + 1);
    }
    return counts;
  }
}
