@IsTest
private class PartnerHealthActionTest {
  @TestSetup
  static void makeData() {
    Mrch_Site__c healthy = new Mrch_Site__c(Name = 'Healthy Hotpot', Cty__c = 'Seattle', Is_Live__c = true);
    Mrch_Site__c risky = new Mrch_Site__c(Name = 'Risky Ribs', Cty__c = 'Seattle', Is_Live__c = true);
    Mrch_Site__c bare = new Mrch_Site__c(Name = 'Bare Bistro', Cty__c = 'Seattle', Is_Live__c = false);
    Mrch_Site__c twinOne = new Mrch_Site__c(Name = 'Twin Tacos North', Cty__c = 'Seattle', Is_Live__c = true);
    Mrch_Site__c twinTwo = new Mrch_Site__c(Name = 'Twin Tacos South', Cty__c = 'Seattle', Is_Live__c = true);
    insert new List<Mrch_Site__c>{ healthy, risky, bare, twinOne, twinTwo };

    Date today = Date.today();

    // Healthy: valid verified licence, grade A, paid invoice, contract, answered reviews, no disputes.
    insert new Lic_Doc__c(Site__c = healthy.Id, Exp__c = today.addDays(200), Vrfd__c = true);
    insert new Hyg_Insp__c(Site__c = healthy.Id, Grade__c = 'A', Insp_Dt__c = today.addDays(-30), Nxt_Due__c = today.addDays(300));
    insert new Inv_Hdr__c(Site__c = healthy.Id, Due__c = today.addDays(-20), Is_Pd__c = true, Tot__c = 500);
    insert new Ctrct_Trm__c(Site__c = healthy.Id, Sgn_Dt__c = today.addDays(-400), Ntc_Days__c = 60, Excl__c = true);
    insert new List<Gst_Fdbk__c>{
      new Gst_Fdbk__c(Site__c = healthy.Id, Stars__c = 5, Cmnt__c = 'Lovely', Is_Pub__c = true),
      new Gst_Fdbk__c(Site__c = healthy.Id, Stars__c = 4, Cmnt__c = 'Good', Is_Pub__c = true)
    };

    // Risky: three unanswered low reviews, two open disputes, licence expiring soon and unverified,
    // grade C, an invoice 45 days late.
    insert new Lic_Doc__c(Site__c = risky.Id, Exp__c = today.addDays(10), Vrfd__c = false);
    insert new Hyg_Insp__c(Site__c = risky.Id, Grade__c = 'C', Insp_Dt__c = today.addDays(-90), Nxt_Due__c = today.addDays(-5));
    insert new List<Inv_Hdr__c>{
      new Inv_Hdr__c(Site__c = risky.Id, Due__c = today.addDays(-45), Is_Pd__c = false, Tot__c = 1000),
      new Inv_Hdr__c(Site__c = risky.Id, Due__c = today.addDays(-10), Is_Pd__c = false, Tot__c = 240.5)
    };
    insert new List<Disp_Cs__c>{
      new Disp_Cs__c(Site__c = risky.Id, Sts__c = 'Open'),
      new Disp_Cs__c(Site__c = risky.Id, Sts__c = 'Waiting on partner'),
      new Disp_Cs__c(Site__c = risky.Id, Sts__c = 'Resolved')
    };
    insert new List<Gst_Fdbk__c>{
      new Gst_Fdbk__c(Site__c = risky.Id, Stars__c = 1, Cmnt__c = 'Cold food', Is_Pub__c = true),
      new Gst_Fdbk__c(Site__c = risky.Id, Stars__c = 2, Cmnt__c = 'Wrong order', Is_Pub__c = true),
      new Gst_Fdbk__c(Site__c = risky.Id, Stars__c = 2, Cmnt__c = 'Late', Is_Pub__c = true),
      new Gst_Fdbk__c(Site__c = risky.Id, Stars__c = 2, Cmnt__c = 'Answered already', Resp_Txt__c = 'Sorry!', Is_Pub__c = true),
      new Gst_Fdbk__c(Site__c = risky.Id, Stars__c = 1, Cmnt__c = 'Not moderated', Is_Pub__c = false)
    };
  }

  @IsTest
  static void healthyPartnerHasNoFlags() {
    PartnerHealthAction.PartnerHealth health = run('Healthy Hotpot').result;

    Assert.areEqual('Healthy', health.statusLabel);
    Assert.areEqual(0, health.flags.size());
    Assert.areEqual('', health.attentionTitle);
    Assert.areEqual('Nothing needs attention right now.', health.allClear);
    Assert.areEqual('Seattle · Live', health.subtitle);
    Assert.areEqual('★ 4.5 · 2 reviews', health.ratingLabel);
    Assert.areEqual('None open', health.disputesLabel);
    Assert.areEqual('All paid', health.invoicesLabel);
    Assert.isTrue(health.contractLabel.contains('60-day notice'), health.contractLabel);
    Assert.isTrue(health.contractLabel.contains('Exclusive'), health.contractLabel);
    Assert.isTrue(health.licenceLabel.endsWith('Verified'), health.licenceLabel);
    Assert.isTrue(health.hygieneLabel.startsWith('Grade A'), health.hygieneLabel);
  }

  @IsTest
  static void riskyPartnerIsAtRiskWithFlagsOrderedBySeverity() {
    PartnerHealthAction.Output output = run('Risky Ribs');
    PartnerHealthAction.PartnerHealth health = output.result;

    Assert.isTrue(output.isSuccess, output.message);
    Assert.areEqual('At risk', health.statusLabel);
    Assert.areEqual('Seattle · Live', health.subtitle);

    Map<String, PartnerHealthAction.Flag> byTitle = new Map<String, PartnerHealthAction.Flag>();
    for (PartnerHealthAction.Flag flag : health.flags) {
      byTitle.put(flag.title, flag);
    }
    Assert.areEqual('High', byTitle.get('3 unanswered low-rated reviews').severityLabel);
    Assert.areEqual('High', byTitle.get('2 open disputes').severityLabel);
    Assert.areEqual('1 waiting on the partner', byTitle.get('2 open disputes').detail);
    Assert.areEqual('High', byTitle.get('Hygiene grade C').severityLabel);
    Assert.areEqual('High', byTitle.get('2 overdue invoices').severityLabel, 'oldest is 45 days late');
    Assert.isTrue(byTitle.get('2 overdue invoices').detail.startsWith('$1,240.50 outstanding'), byTitle.get('2 overdue invoices').detail);
    Assert.areEqual('Medium', byTitle.get('Business licence expires in 10 days').severityLabel);
    Assert.areEqual('Medium', byTitle.get('Business licence not verified').severityLabel);
    Assert.areEqual('Medium', byTitle.get('Hygiene inspection overdue').severityLabel);

    // High first, then Medium: never a Medium before a High.
    Boolean seenMedium = false;
    for (PartnerHealthAction.Flag flag : health.flags) {
      if (flag.severityLabel == 'Medium') {
        seenMedium = true;
      }
      Assert.isFalse(seenMedium && flag.severityLabel == 'High', 'flags must be ordered by severity');
    }
    Assert.areEqual('Needs your attention', health.attentionTitle);
    Assert.areEqual('', health.allClear);
  }

  @IsTest
  static void unmoderatedAndAnsweredReviewsDoNotCountAsUnanswered() {
    PartnerHealthAction.PartnerHealth health = run('Risky Ribs').result;

    // 4 published reviews (1, 2, 2, 2 stars). The unmoderated 1-star review is excluded, and the
    // answered 2-star review is not unanswered.
    Assert.areEqual('★ 1.8 · 4 reviews', health.ratingLabel);
    for (PartnerHealthAction.Flag flag : health.flags) {
      Assert.isFalse((flag.detail == null ? '' : flag.detail).contains('Not moderated'), 'unmoderated feedback must never be quoted');
    }
  }

  @IsTest
  static void partnerWithNoRecordsIsFlaggedNotHidden() {
    PartnerHealthAction.PartnerHealth health = run('Bare Bistro').result;

    Assert.areEqual('At risk', health.statusLabel);
    Assert.areEqual('Seattle · Paused', health.subtitle);
    Assert.areEqual('No published reviews', health.ratingLabel);
    Assert.areEqual('None on file', health.licenceLabel);
    Set<String> titles = new Set<String>();
    for (PartnerHealthAction.Flag flag : health.flags) {
      titles.add(flag.title);
    }
    Assert.isTrue(titles.contains('No business licence on file'));
    Assert.isTrue(titles.contains('No hygiene inspection on file'));
    Assert.isTrue(titles.contains('No signed contract on file'));
  }

  @IsTest
  static void partnerNameCanBeTypedLoosely() {
    Assert.areEqual('Healthy Hotpot', run('hotpot').result.partnerName);
    Assert.areEqual('Healthy Hotpot', run('  healthy hotpot ').result.partnerName);
  }

  @IsTest
  static void ambiguousNameFailsAndListsTheCandidates() {
    PartnerHealthAction.Output output = run('Twin Tacos');

    Assert.isFalse(output.isSuccess);
    Assert.isTrue(output.message.contains('Twin Tacos North'), output.message);
    Assert.isTrue(output.message.contains('Twin Tacos South'), output.message);
    Assert.isNull(output.result);
  }

  @IsTest
  static void unknownOrBlankPartnerFailsLoudly() {
    PartnerHealthAction.Output unknown = run('Nonexistent Noodles');
    Assert.isFalse(unknown.isSuccess);
    Assert.isTrue(unknown.message.contains('No partner storefront matches'), unknown.message);

    PartnerHealthAction.Output blank = run('  ');
    Assert.isFalse(blank.isSuccess);
    Assert.isTrue(blank.message.contains('partnerName is required'), blank.message);
  }

  @IsTest
  static void partnerNameIsTreatedAsDataNotQuery() {
    PartnerHealthAction.Output output = run('x\' OR Name != \'');

    Assert.isFalse(output.isSuccess);
    Assert.isTrue(output.message.contains('No partner storefront matches'), output.message);
  }

  private static PartnerHealthAction.Output run(String partnerName) {
    PartnerHealthAction.Input input = new PartnerHealthAction.Input();
    input.partnerName = partnerName;
    return PartnerHealthAction.getPartnerHealth(new List<PartnerHealthAction.Input>{ input })[0];
  }
}