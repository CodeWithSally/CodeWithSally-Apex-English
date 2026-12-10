/**
 * @description Tests for LateDeliveryRefundService and DropEvtTrigger.
 * Case numbers (T1–T21) match Section 7 of docs/specs/late-delivery-make-good-spec.md.
 *
 * The trigger's dedupe query runs WITH USER_MODE, so every drop-off save runs as a
 * test user that holds Late_Delivery_Make_Good_Hub_Sync (and _Ops, to read results).
 *
 * Fixtures live in LateDeliveryTestData. Fixture DML is explicitly `as system`: at
 * API 69.0 plain DML in test code runs in user mode, and the Hub user's own right to
 * write drop-off fields is outside this feature. The trigger still runs as the runAs
 * user, so its WITH USER_MODE query is tested against the real permission sets.
 */
@IsTest
private class LateDeliveryRefundServiceTest {
  @TestSetup
  static void setup() {
    LateDeliveryTestData.createRunnerAndSites();
  }

  // ---------- T1–T15: behavior ----------

  @IsTest
  static void t1InsertCreatesApprovedProntoPaidRefund() {
    LateDeliveryTestData.useStandardTiers();
    System.runAs(LateDeliveryTestData.runner()) {
      Id site = LateDeliveryTestData.siteId(LateDeliveryTestData.SITE_A);
      Drop_Evt__c d = LateDeliveryTestData.dropOff('A-1', 21);
      d.Site__c = site;
      insert as system d;

      List<Refnd_Req__c> refunds = LateDeliveryTestData.lateRefunds();
      Assert.areEqual(1, refunds.size(), 'One late refund');
      Refnd_Req__c r = refunds[0];
      Assert.areEqual('Late', r.Rsn__c);
      Assert.areEqual(5.00, r.Amt__c);
      Assert.isTrue(r.Appr__c, 'Approved on creation');
      Assert.isFalse(r.Chrg_Back_Site__c, 'Pronto pays');
      Assert.areEqual('A-1', r.Ord_Ref__c);
      Assert.areEqual(site, r.Site__c);
      Assert.areEqual('Late delivery A-1', r.Name);
    }
  }

  @IsTest
  static void t2TierBoundaries() {
    LateDeliveryTestData.useStandardTiers();
    System.runAs(LateDeliveryTestData.runner()) {
      insert as system new List<Drop_Evt__c>{
        LateDeliveryTestData.dropOff('O-20', 20),
        LateDeliveryTestData.dropOff('O-40', 40),
        LateDeliveryTestData.dropOff('O-41', 41),
        LateDeliveryTestData.dropOff('O-0', 0),
        LateDeliveryTestData.dropOff('O-neg', -5),
        LateDeliveryTestData.dropOff('O-blank', null)
      };
      Map<String, Decimal> amounts = LateDeliveryTestData.lateAmountsByOrder();
      Assert.areEqual(
        new Set<String>{ 'O-40', 'O-41' },
        amounts.keySet(),
        'Only >20 qualifies'
      );
      Assert.areEqual(5.00, amounts.get('O-40'));
      Assert.areEqual(10.00, amounts.get('O-41'));
    }
  }

  @IsTest
  static void t3BlankOrderNumberSkipped() {
    LateDeliveryTestData.useStandardTiers();
    System.runAs(LateDeliveryTestData.runner()) {
      insert as system new List<Drop_Evt__c>{
        LateDeliveryTestData.dropOff(null, 45),
        LateDeliveryTestData.dropOff('   ', 45)
      };
      Assert.areEqual(0, LateDeliveryTestData.lateRefunds().size());
    }
  }

  @IsTest
  static void t4ArchivedSkipped() {
    LateDeliveryTestData.useStandardTiers();
    System.runAs(LateDeliveryTestData.runner()) {
      Drop_Evt__c d = LateDeliveryTestData.dropOff('A-1', 45);
      d.Is_Arch__c = true;
      insert as system d;
      Assert.areEqual(0, LateDeliveryTestData.lateRefunds().size());
    }
  }

  @IsTest
  static void t5MigratedSkipped() {
    LateDeliveryTestData.useStandardTiers();
    System.runAs(LateDeliveryTestData.runner()) {
      Drop_Evt__c d = LateDeliveryTestData.dropOff('A-1', 45);
      d.Migr_Btch__c = 'B1';
      insert as system d;
      Assert.areEqual(0, LateDeliveryTestData.lateRefunds().size());
    }
  }

  @IsTest
  static void t6ExistingLateRefundBlocksTrimmedCaseInsensitive() {
    LateDeliveryTestData.useStandardTiers();
    System.runAs(LateDeliveryTestData.runner()) {
      Refnd_Req__c archived = LateDeliveryTestData.refund('B-1', 'Late', null);
      archived.Is_Arch__c = true;
      insert as system new List<Refnd_Req__c>{
        LateDeliveryTestData.refund('A-1', 'Late', null),
        archived
      };

      insert as system new List<Drop_Evt__c>{
        LateDeliveryTestData.dropOff('a-1 ', 30),
        LateDeliveryTestData.dropOff('B-1', 30)
      };
      Assert.areEqual(
        2,
        LateDeliveryTestData.lateRefunds().size(),
        'No new refunds'
      );
    }
  }

  @IsTest
  static void t7OtherReasonDoesNotBlock() {
    LateDeliveryTestData.useStandardTiers();
    System.runAs(LateDeliveryTestData.runner()) {
      insert as system LateDeliveryTestData.refund('A-1', 'Cold', null);
      insert as system LateDeliveryTestData.dropOff('A-1', 30);
      Assert.areEqual(1, LateDeliveryTestData.lateRefunds().size());
    }
  }

  @IsTest
  static void t8DuplicateOrderInOneChunkFirstWins() {
    LateDeliveryTestData.useStandardTiers();
    System.runAs(LateDeliveryTestData.runner()) {
      insert as system new List<Drop_Evt__c>{
        LateDeliveryTestData.dropOff('A-1', 30),
        LateDeliveryTestData.dropOff('A-1', 50)
      };
      List<Refnd_Req__c> refunds = LateDeliveryTestData.lateRefunds();
      Assert.areEqual(1, refunds.size());
      Assert.areEqual(5.00, refunds[0].Amt__c, 'Amount from the first record');
    }
  }

  @IsTest
  static void t9UpdateCreatesOnceThenNeverAgain() {
    LateDeliveryTestData.useStandardTiers();
    System.runAs(LateDeliveryTestData.runner()) {
      Drop_Evt__c d = LateDeliveryTestData.dropOff('A-1', null);
      insert as system d;
      Assert.areEqual(0, LateDeliveryTestData.lateRefunds().size());

      d.Late_Min__c = 30;
      update as system d;
      Assert.areEqual(
        5.00,
        LateDeliveryTestData.lateAmountsByOrder().get('A-1')
      );

      d.Late_Min__c = 50;
      update as system d;
      List<Refnd_Req__c> refunds = LateDeliveryTestData.lateRefunds();
      Assert.areEqual(1, refunds.size(), 'One per order');
      Assert.areEqual(5.00, refunds[0].Amt__c, 'Amount unchanged');
    }
  }

  @IsTest
  static void t10UnarchiveCreatesRefund() {
    LateDeliveryTestData.useStandardTiers();
    System.runAs(LateDeliveryTestData.runner()) {
      Drop_Evt__c d = LateDeliveryTestData.dropOff('A-1', 30);
      d.Is_Arch__c = true;
      insert as system d;
      Assert.areEqual(0, LateDeliveryTestData.lateRefunds().size());

      d.Is_Arch__c = false;
      update as system d;
      Assert.areEqual(1, LateDeliveryTestData.lateRefunds().size());
    }
  }

  @IsTest
  static void t11FillsBlankStorefrontOnExistingRefund() {
    LateDeliveryTestData.useStandardTiers();
    System.runAs(LateDeliveryTestData.runner()) {
      Id site = LateDeliveryTestData.siteId(LateDeliveryTestData.SITE_A);
      insert as system LateDeliveryTestData.refund('A-1', 'Late', null);
      Drop_Evt__c d = LateDeliveryTestData.dropOff('A-1', 30);
      insert as system d;

      d.Site__c = site;
      update as system d;
      List<Refnd_Req__c> refunds = LateDeliveryTestData.lateRefunds();
      Assert.areEqual(1, refunds.size(), 'No new refund');
      Assert.areEqual(site, refunds[0].Site__c, 'Storefront filled');
    }
  }

  @IsTest
  static void t12NeverOverwritesStorefront() {
    LateDeliveryTestData.useStandardTiers();
    System.runAs(LateDeliveryTestData.runner()) {
      Id siteA = LateDeliveryTestData.siteId(LateDeliveryTestData.SITE_A);
      insert as system LateDeliveryTestData.refund('A-1', 'Late', siteA);
      Drop_Evt__c d = LateDeliveryTestData.dropOff('A-1', 30);
      d.Site__c = LateDeliveryTestData.siteId(LateDeliveryTestData.SITE_B);
      insert as system d;

      List<Refnd_Req__c> refunds = LateDeliveryTestData.lateRefunds();
      Assert.areEqual(1, refunds.size());
      Assert.areEqual(siteA, refunds[0].Site__c, 'Storefront A kept');
    }
  }

  @IsTest
  static void t13IrrelevantUpdateRunsNoQuery() {
    LateDeliveryTestData.useStandardTiers();
    System.runAs(LateDeliveryTestData.runner()) {
      Drop_Evt__c d = LateDeliveryTestData.dropOff('A-1', 30);
      insert as system d;

      Integer before = Limits.getQueries();
      d.Pf_Phot__c = 'https://example.com/proof.jpg';
      update as system d;
      Assert.areEqual(
        before,
        Limits.getQueries(),
        'No query for a non-candidate change'
      );
    }
  }

  @IsTest
  static void t14BulkTwoHundredUsesOneQuery() {
    LateDeliveryTestData.useStandardTiers();
    System.runAs(LateDeliveryTestData.runner()) {
      List<Drop_Evt__c> drops = new List<Drop_Evt__c>();
      for (Integer i = 0; i < 200; i++) {
        drops.add(LateDeliveryTestData.dropOff('BULK-' + i, i < 100 ? 30 : 50));
      }
      Test.startTest();
      insert as system drops;
      Assert.areEqual(
        1,
        Limits.getQueries(),
        'Handler uses one SOQL query per chunk'
      );
      Test.stopTest();

      Assert.areEqual(
        new Map<String, Integer>{ '5.00' => 100, '10.00' => 100 },
        LateDeliveryTestData.lateCountsByAmount()
      );
    }
  }

  @IsTest
  static void t15NoTiersCreatesNothing() {
    LateDeliveryRefundService.tiersOverride = new List<Late_Refund_Tier__mdt>();
    System.runAs(LateDeliveryTestData.runner()) {
      insert as system LateDeliveryTestData.dropOff('A-1', 90);
      Assert.areEqual(0, LateDeliveryTestData.lateRefunds().size());
    }
  }

  // ---------- T16–T18: permission sets ----------

  @IsTest
  static void t16HubSyncUserCreatesRefund() {
    LateDeliveryTestData.useStandardTiers();
    User hub = LateDeliveryTestData.hubSyncUser();
    System.runAs(hub) {
      insert as system LateDeliveryTestData.dropOff('A-1', 30);
    }
    System.runAs(LateDeliveryTestData.runner()) {
      Assert.areEqual(1, LateDeliveryTestData.lateRefunds().size());
    }
  }

  @IsTest
  static void t17MissingPermissionFailsLoud() {
    LateDeliveryTestData.useStandardTiers();
    User hub = LateDeliveryTestData.integrationUser();
    System.runAs(hub) {
      try {
        insert as system LateDeliveryTestData.dropOff('A-1', 30);
        Assert.fail(
          'Expected the WITH USER_MODE refund check to fail without the permission set'
        );
      } catch (DmlException e) {
        Assert.isTrue(
          e.getMessage().contains('QueryException'),
          'Unexpected error: ' + e.getMessage()
        );
      }
    }
    System.runAs(LateDeliveryTestData.runner()) {
      Assert.areEqual(
        0,
        LateDeliveryTestData.lateRefunds().size(),
        'Nothing saved'
      );
    }
  }

  @IsTest
  static void t18OpsUserReadsLateRefunds() {
    Id site;
    System.runAs(LateDeliveryTestData.runner()) {
      site = LateDeliveryTestData.siteId(LateDeliveryTestData.SITE_A);
      insert as system LateDeliveryTestData.refund('A-1', 'Late', site);
    }
    User ops = LateDeliveryTestData.newUser(
      'ldmgops',
      'ldmg.ops@' + UserInfo.getOrganizationId() + '.test',
      LateDeliveryTestData.PROFILE_SALESFORCE
    );
    System.runAs(new User(Id = UserInfo.getUserId())) {
      insert as system ops;
      LateDeliveryTestData.assignPermissionSets(
        ops.Id,
        new List<String>{ LateDeliveryTestData.OPS_PS }
      );
    }
    System.runAs(ops) {
      List<Refnd_Req__c> rows = [
        SELECT Site__c, Ord_Ref__c, Rsn__c, Amt__c, Appr__c, Chrg_Back_Site__c
        FROM Refnd_Req__c
        WHERE Ord_Ref__c = 'A-1'
        WITH USER_MODE
      ];
      // WITH USER_MODE throws if any selected field is unreadable; the values prove the read.
      Assert.areEqual(1, rows.size());
      Assert.areEqual(site, rows[0].Site__c);
      Assert.areEqual('A-1', rows[0].Ord_Ref__c);
      Assert.areEqual('Late', rows[0].Rsn__c);
      Assert.areEqual(1, rows[0].Amt__c);
      Assert.isFalse(rows[0].Appr__c);
      Assert.isFalse(rows[0].Chrg_Back_Site__c);
    }
  }

  // ---------- T19: partial failure ----------

  @IsTest
  static void t19FailedRefundRejectsOnlyItsDropOff() {
    LateDeliveryRefundService.tiersOverride = new List<Late_Refund_Tier__mdt>{
      new Late_Refund_Tier__mdt(Over_Min__c = 20, Amt__c = 5.00),
      new Late_Refund_Tier__mdt(Over_Min__c = 40, Amt__c = 1000000000000000.00)
    };
    System.runAs(LateDeliveryTestData.runner()) {
      List<Database.SaveResult> results = Database.insert(
        new List<Drop_Evt__c>{
          LateDeliveryTestData.dropOff('OK-1', 30),
          LateDeliveryTestData.dropOff('BAD-1', 50)
        },
        false,
        AccessLevel.SYSTEM_MODE
      );
      Assert.isTrue(results[0].isSuccess(), 'Valid drop-off saved');
      Assert.isFalse(
        results[1].isSuccess(),
        'Drop-off whose refund failed is rejected'
      );
      Assert.isTrue(
        results[1].getErrors()[0]
          .getMessage()
          .startsWith('Late delivery refund could not be saved'),
        'Database error reported: ' + results[1].getErrors()[0].getMessage()
      );
      Map<String, Decimal> amounts = LateDeliveryTestData.lateAmountsByOrder();
      Assert.areEqual(new Set<String>{ 'OK-1' }, amounts.keySet());
      Assert.areEqual(5.00, amounts.get('OK-1'));
    }
  }

  // ---------- T20: nightly Hub copy shape ----------

  /**
   * @description The nightly Hub copy runs as an API-only integration user holding only
   * Late_Delivery_Make_Good_Hub_Sync, sends the storefront on every drop-off, and saves
   * with partial success (allOrNone = false), so 200 rows arrive as one trigger chunk.
   * Drop_Evt__c has no external ID, so the copy inserts rather than upserts.
   * Row 199 repeats row 0's order later in the same load, with more minutes and a
   * different storefront: the first row must win on both.
   */
  @IsTest
  static void t20HubNightlyCopyBulkWithRepeatedOrder() {
    LateDeliveryTestData.useStandardTiers();
    User hub = LateDeliveryTestData.hubSyncUser();
    Id siteA;
    Id siteB;
    System.runAs(LateDeliveryTestData.runner()) {
      siteA = LateDeliveryTestData.siteId(LateDeliveryTestData.SITE_A);
      siteB = LateDeliveryTestData.siteId(LateDeliveryTestData.SITE_B);
    }
    List<Drop_Evt__c> drops = new List<Drop_Evt__c>();
    for (Integer i = 0; i < 199; i++) {
      Drop_Evt__c d = LateDeliveryTestData.dropOff(
        'HUB-' + i,
        i < 100 ? 30 : 50
      );
      d.Site__c = Math.mod(i, 2) == 0 ? siteA : siteB;
      drops.add(d);
    }
    Drop_Evt__c repeat = LateDeliveryTestData.dropOff('HUB-0', 50);
    repeat.Site__c = siteB;
    drops.add(repeat);

    List<Database.SaveResult> results;
    System.runAs(hub) {
      Test.startTest();
      results = Database.insert(drops, false, AccessLevel.SYSTEM_MODE);
      Assert.areEqual(
        1,
        Limits.getQueries(),
        'Handler uses one SOQL query for the 200-row chunk'
      );
      Assert.areEqual(
        2,
        Limits.getDmlStatements(),
        'Drop-off insert plus one refund insert, no fills'
      );
      Test.stopTest();
    }

    Assert.areEqual(200, results.size());
    for (Database.SaveResult result : results) {
      Assert.isTrue(
        result.isSuccess(),
        'Drop-off rejected: ' + result.getErrors()
      );
    }

    System.runAs(LateDeliveryTestData.runner()) {
      Assert.areEqual(
        new Map<String, Integer>{ '5.00' => 100, '10.00' => 99 },
        LateDeliveryTestData.lateCountsByAmount()
      );
      Map<String, Refnd_Req__c> byOrder = new Map<String, Refnd_Req__c>();
      for (Refnd_Req__c r : LateDeliveryTestData.lateRefunds()) {
        Assert.isNull(
          byOrder.put(r.Ord_Ref__c, r),
          'One Late refund per order: ' + r.Ord_Ref__c
        );
      }
      Assert.areEqual(199, byOrder.size(), '199 distinct orders');
      Assert.areEqual(
        5.00,
        byOrder.get('HUB-0').Amt__c,
        'Repeated order keeps the first row amount'
      );
      Assert.areEqual(
        siteA,
        byOrder.get('HUB-0').Site__c,
        'Repeated order keeps the first row storefront'
      );
      Assert.areEqual(
        siteB,
        byOrder.get('HUB-1').Site__c,
        'Storefront copied from each drop-off'
      );
      Assert.areEqual(10.00, byOrder.get('HUB-198').Amt__c);
      Assert.isTrue(byOrder.get('HUB-150').Appr__c, 'Approved on creation');
      Assert.isFalse(byOrder.get('HUB-150').Chrg_Back_Site__c, 'Pronto pays');
    }
  }

  // ---------- T22–T24: review fixes (spec Section 11) ----------

  /**
   * @description People who save drop-offs today hold only Pronto_Ops_Data, which has no
   * access to this feature's new fields. Their saves must still work and create the refund.
   */
  @IsTest
  static void t22ProntoOpsDataUserSavesLateDropOff() {
    LateDeliveryTestData.useStandardTiers();
    Id site;
    System.runAs(LateDeliveryTestData.runner()) {
      site = LateDeliveryTestData.siteId(LateDeliveryTestData.SITE_A);
    }
    Drop_Evt__c d = LateDeliveryTestData.dropOff('POD-1', 30);
    d.Site__c = site;
    System.runAs(LateDeliveryTestData.prontoOpsDataUser()) {
      insert as system d;
    }
    System.runAs(LateDeliveryTestData.runner()) {
      List<Refnd_Req__c> refunds = LateDeliveryTestData.lateRefunds();
      Assert.areEqual(1, refunds.size(), 'One late refund');
      Assert.areEqual(5.00, refunds[0].Amt__c);
      Assert.areEqual(site, refunds[0].Site__c, 'Storefront copied on insert');
    }
  }

  /**
   * @description A Pronto_Ops_Data-only user cannot read Refnd_Req__c.Site__c, so the
   * service cannot tell whether an existing refund's storefront is blank. The save still
   * succeeds and the storefront is left as it is (never overwritten).
   */
  @IsTest
  static void t23ProntoOpsDataUserUpdateSkipsStorefrontFill() {
    LateDeliveryTestData.useStandardTiers();
    Id site;
    Drop_Evt__c d = LateDeliveryTestData.dropOff('POD-2', 30);
    System.runAs(LateDeliveryTestData.runner()) {
      site = LateDeliveryTestData.siteId(LateDeliveryTestData.SITE_A);
      insert as system LateDeliveryTestData.refund('POD-2', 'Late', null);
      insert as system d;
    }
    d.Site__c = site;
    System.runAs(LateDeliveryTestData.prontoOpsDataUser()) {
      update as system d;
    }
    System.runAs(LateDeliveryTestData.runner()) {
      List<Refnd_Req__c> refunds = LateDeliveryTestData.lateRefunds();
      Assert.areEqual(1, refunds.size(), 'No new refund');
      Assert.isNull(refunds[0].Site__c, 'Storefront not filled');
    }
  }

  /**
   * @description Two saves for the same order at the same time: the second one's
   * existing-refund check ran before the first committed. Uses simulateConcurrentSave;
   * T1–T23 run without it.
   */
  @IsTest
  static void t24ConcurrentSaveCreatesOneRefund() {
    LateDeliveryTestData.useStandardTiers();
    System.runAs(LateDeliveryTestData.runner()) {
      insert as system LateDeliveryTestData.dropOff('RACE-1', 30);

      LateDeliveryRefundService.simulateConcurrentSave = true;
      Database.SaveResult result = Database.insert(
        LateDeliveryTestData.dropOff('race-1 ', 50),
        false,
        AccessLevel.SYSTEM_MODE
      );
      Assert.isTrue(
        result.isSuccess(),
        'Second drop-off saved: ' + result.getErrors()
      );
      List<Refnd_Req__c> refunds = LateDeliveryTestData.lateRefunds();
      Assert.areEqual(1, refunds.size(), 'One Late refund per order');
      Assert.areEqual(5.00, refunds[0].Amt__c, 'First save wins');
    }
  }

  // ---------- T21: tiers from custom metadata ----------

  /**
   * @description No tiersOverride: the service reads Late_Refund_Tier__mdt. The expected
   * amount is read from the org's records, so ops changing amounts does not break this test.
   */
  @IsTest
  static void t21ReadsTiersFromCustomMetadata() {
    Late_Refund_Tier__mdt highest;
    for (Late_Refund_Tier__mdt tier : Late_Refund_Tier__mdt.getAll().values()) {
      if (highest == null || tier.Over_Min__c > highest.Over_Min__c) {
        highest = tier;
      }
    }
    Assert.isNotNull(
      highest,
      'Late_Refund_Tier__mdt records ship with the feature'
    );
    System.runAs(LateDeliveryTestData.runner()) {
      // 9999 is the largest Late_Min__c (precision 4), above every tier.
      insert as system LateDeliveryTestData.dropOff('CMDT-1', 9999);
      Assert.areEqual(
        highest.Amt__c,
        LateDeliveryTestData.lateAmountsByOrder().get('CMDT-1'),
        'Highest tier amount from custom metadata'
      );
    }
  }
}
