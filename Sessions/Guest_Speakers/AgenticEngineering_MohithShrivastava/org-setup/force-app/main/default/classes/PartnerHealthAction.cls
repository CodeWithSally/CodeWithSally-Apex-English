/**
 * Invocable Action that answers "how is this partner doing, and what should I worry about?"
 * for one storefront. It reads published guest feedback, disputes, the business licence,
 * the latest hygiene inspection, invoices, and the signed contract, and turns them into a
 * status plus a short, ordered list of things that need attention.
 *
 * Read only. Queries run in user mode, so the caller sees only what their permissions allow.
 */
global with sharing class PartnerHealthAction {
  private static final String HIGH = 'High';
  private static final String MEDIUM = 'Medium';
  private static final String LOW = 'Low';
  private static final String STATUS_AT_RISK = 'At risk';
  private static final String STATUS_ATTENTION = 'Needs attention';
  private static final String STATUS_HEALTHY = 'Healthy';

  // Thresholds that decide severity. Kept together so the rules are easy to read and change.
  private static final Integer LOW_STARS_MAX = 2;
  private static final Integer UNANSWERED_HIGH_COUNT = 3;
  private static final Integer MIN_REVIEWS_FOR_RATING_FLAG = 5;
  private static final Decimal LOW_AVERAGE_RATING = 3.5;
  private static final Integer OPEN_DISPUTES_HIGH_COUNT = 2;
  private static final Integer LICENCE_WARNING_DAYS = 30;
  private static final Integer INVOICE_HIGH_DAYS_LATE = 30;
  private static final String RESOLVED = 'Resolved';
  private static final String WAITING_ON_PARTNER = 'Waiting on partner';
  private static final String GRADE_C = 'C';
  private static final String GRADE_PENDING = 'Pending';

  /**
   * Summarizes the health of one partner
   * @param inputs List of request objects containing the partner (storefront) name
   * @return List of response objects containing the health summary
   */
  @InvocableMethod(
    label='Get Partner Health'
    description='Summarizes a partner storefront: status, what needs attention, reviews, disputes, licence, hygiene, invoices and contract'
    category='Partner Health'
  )
  global static List<Output> getPartnerHealth(List<Input> inputs) {
    List<Output> responses = new List<Output>();

    for (Input request : inputs) {
      Output response = new Output();
      try {
        response.result = summarize(request.partnerName);
        response.isSuccess = true;
        response.message = 'Partner health for ' + response.result.partnerName + ': ' + response.result.statusLabel;
      } catch (Exception e) {
        response.isSuccess = false;
        response.message = 'Error getting partner health: ' + e.getMessage();
        response.result = null;
      }

      responses.add(response);
    }

    return responses;
  }

  private static PartnerHealth summarize(String partnerName) {
    Mrch_Site__c site = resolveSite(partnerName);
    Date today = Date.today();
    List<Flag> flags = new List<Flag>();

    PartnerHealth health = new PartnerHealth();
    health.partnerName = site.Name;
    health.subtitle = String.join(
      new List<String>{ String.isBlank(site.Cty__c) ? 'City not set' : site.Cty__c, site.Is_Live__c ? 'Live' : 'Paused' },
      ' · '
    );
    health.ratingLabel = reviewsSection(site.Id, flags);
    health.disputesLabel = disputesSection(site.Id, flags);
    health.licenceLabel = licenceSection(site.Id, today, flags);
    health.hygieneLabel = hygieneSection(site.Id, today, flags);
    health.invoicesLabel = invoicesSection(site.Id, today, flags);
    health.contractLabel = contractSection(site.Id, flags);

    health.flags = bySeverity(flags);
    health.statusLabel = statusFor(health.flags);
    health.summary = summaryFor(health.flags);
    health.attentionTitle = health.flags.isEmpty() ? '' : 'Needs your attention';
    health.allClear = health.flags.isEmpty() ? 'Nothing needs attention right now.' : '';
    return health;
  }

  /**
   * The partner may be typed loosely ("ballard seafood"), so match exactly first and then by
   * containment. More than one match is an error: guessing the wrong partner is worse than asking.
   */
  private static Mrch_Site__c resolveSite(String partnerName) {
    if (String.isBlank(partnerName)) {
      throw new IllegalArgumentException('partnerName is required');
    }
    String exact = partnerName.trim();
    String pattern = '%' + exact.replace('%', '').replace('_', '') + '%';
    List<Mrch_Site__c> matches = [
      SELECT Id, Name, Cty__c, Is_Live__c
      FROM Mrch_Site__c
      WHERE (Name = :exact OR Name LIKE :pattern) AND Is_Arch__c = FALSE
      WITH USER_MODE
      ORDER BY Name
      LIMIT 5
    ];
    for (Mrch_Site__c candidate : matches) {
      if (candidate.Name.equalsIgnoreCase(exact)) {
        return candidate;
      }
    }
    if (matches.isEmpty()) {
      throw new IllegalArgumentException('No partner storefront matches "' + exact + '"');
    }
    if (matches.size() > 1) {
      List<String> names = new List<String>();
      for (Mrch_Site__c candidate : matches) {
        names.add(candidate.Name);
      }
      throw new IllegalArgumentException('Several storefronts match "' + exact + '": ' + String.join(names, ', ') + '. Ask which one.');
    }
    return matches[0];
  }

  private static String reviewsSection(Id siteId, List<Flag> flags) {
    // Is_Pub__c: approved by moderation. Unmoderated feedback is never counted or quoted.
    List<Gst_Fdbk__c> reviews = [
      SELECT Stars__c, Cmnt__c, Resp_Txt__c
      FROM Gst_Fdbk__c
      WHERE Site__c = :siteId AND Is_Pub__c = TRUE AND Is_Arch__c = FALSE
      WITH USER_MODE
      ORDER BY CreatedDate DESC
    ];
    if (reviews.isEmpty()) {
      return 'No published reviews';
    }

    Decimal starTotal = 0;
    List<Gst_Fdbk__c> unanswered = new List<Gst_Fdbk__c>();
    for (Gst_Fdbk__c review : reviews) {
      Decimal stars = review.Stars__c == null ? 0 : review.Stars__c;
      starTotal += stars;
      if (stars <= LOW_STARS_MAX && String.isBlank(review.Resp_Txt__c)) {
        unanswered.add(review);
      }
    }
    Decimal average = starTotal / reviews.size();

    if (!unanswered.isEmpty()) {
      String quote = String.isBlank(unanswered[0].Cmnt__c) ? 'No comment left' : '"' + unanswered[0].Cmnt__c.abbreviate(90) + '"';
      flags.add(
        new Flag(
          unanswered.size() >= UNANSWERED_HIGH_COUNT ? HIGH : MEDIUM,
          unanswered.size() + (unanswered.size() == 1 ? ' unanswered low-rated review' : ' unanswered low-rated reviews'),
          'Latest: ' + quote
        )
      );
    }
    if (reviews.size() >= MIN_REVIEWS_FOR_RATING_FLAG && average < LOW_AVERAGE_RATING) {
      flags.add(new Flag(MEDIUM, 'Average rating is ' + average.setScale(1), 'Across ' + reviews.size() + ' published reviews'));
    }
    return '★ ' + average.setScale(1) + ' · ' + reviews.size() + (reviews.size() == 1 ? ' review' : ' reviews');
  }

  private static String disputesSection(Id siteId, List<Flag> flags) {
    Integer open = 0;
    Integer waiting = 0;
    for (Disp_Cs__c dispute : [
      SELECT Sts__c
      FROM Disp_Cs__c
      WHERE Site__c = :siteId AND Sts__c != :RESOLVED AND Is_Arch__c = FALSE
      WITH USER_MODE
    ]) {
      open++;
      if (dispute.Sts__c == WAITING_ON_PARTNER) {
        waiting++;
      }
    }
    if (open == 0) {
      return 'None open';
    }
    flags.add(
      new Flag(
        open >= OPEN_DISPUTES_HIGH_COUNT ? HIGH : MEDIUM,
        open + (open == 1 ? ' open dispute' : ' open disputes'),
        waiting == 0 ? 'Support is working on it' : waiting + ' waiting on the partner'
      )
    );
    return open + ' open' + (waiting == 0 ? '' : ' · ' + waiting + ' waiting on partner');
  }

  private static String licenceSection(Id siteId, Date today, List<Flag> flags) {
    List<Lic_Doc__c> licences = [
      SELECT Exp__c, Vrfd__c
      FROM Lic_Doc__c
      WHERE Site__c = :siteId AND Is_Arch__c = FALSE
      WITH USER_MODE
      ORDER BY Exp__c DESC NULLS LAST
      LIMIT 1
    ];
    if (licences.isEmpty()) {
      flags.add(new Flag(HIGH, 'No business licence on file', 'A partner must keep a licence on file to stay live'));
      return 'None on file';
    }
    Lic_Doc__c licence = licences[0];
    if (licence.Exp__c != null && licence.Exp__c < today) {
      flags.add(new Flag(HIGH, 'Business licence expired', 'Expired on ' + formatDate(licence.Exp__c)));
    } else if (licence.Exp__c != null && today.daysBetween(licence.Exp__c) <= LICENCE_WARNING_DAYS) {
      Integer days = today.daysBetween(licence.Exp__c);
      flags.add(new Flag(MEDIUM, 'Business licence expires in ' + days + (days == 1 ? ' day' : ' days'), 'Expires on ' + formatDate(licence.Exp__c)));
    }
    if (!licence.Vrfd__c) {
      flags.add(new Flag(MEDIUM, 'Business licence not verified', 'Compliance has not checked the document yet'));
    }
    String expiry = licence.Exp__c == null ? 'No expiry date' : (licence.Exp__c < today ? 'Expired ' : 'Valid until ') + formatDate(licence.Exp__c);
    return expiry + (licence.Vrfd__c ? ' · Verified' : ' · Not verified');
  }

  private static String hygieneSection(Id siteId, Date today, List<Flag> flags) {
    List<Hyg_Insp__c> inspections = [
      SELECT Grade__c, Insp_Dt__c, Nxt_Due__c
      FROM Hyg_Insp__c
      WHERE Site__c = :siteId AND Is_Arch__c = FALSE
      WITH USER_MODE
      ORDER BY Insp_Dt__c DESC NULLS LAST
      LIMIT 1
    ];
    if (inspections.isEmpty()) {
      flags.add(new Flag(MEDIUM, 'No hygiene inspection on file', 'The latest grade is shown to diners'));
      return 'None on file';
    }
    Hyg_Insp__c inspection = inspections[0];
    if (inspection.Grade__c == GRADE_C) {
      flags.add(new Flag(HIGH, 'Hygiene grade C', 'This grade is shown to diners'));
    } else if (inspection.Grade__c == GRADE_PENDING) {
      flags.add(new Flag(MEDIUM, 'Hygiene grade is pending', 'Diners see no grade yet'));
    }
    if (inspection.Nxt_Due__c != null && inspection.Nxt_Due__c < today) {
      flags.add(new Flag(MEDIUM, 'Hygiene inspection overdue', 'Was due on ' + formatDate(inspection.Nxt_Due__c)));
    }
    return 'Grade ' + inspection.Grade__c + (inspection.Insp_Dt__c == null ? '' : ' · inspected ' + formatDate(inspection.Insp_Dt__c));
  }

  private static String invoicesSection(Id siteId, Date today, List<Flag> flags) {
    Integer unpaid = 0;
    Integer overdue = 0;
    Integer oldestDaysLate = 0;
    Decimal overdueTotal = 0;
    for (Inv_Hdr__c invoice : [
      SELECT Due__c, Tot__c
      FROM Inv_Hdr__c
      WHERE Site__c = :siteId AND Is_Pd__c = FALSE AND Is_Arch__c = FALSE
      WITH USER_MODE
    ]) {
      unpaid++;
      if (invoice.Due__c != null && invoice.Due__c < today) {
        overdue++;
        overdueTotal += invoice.Tot__c == null ? 0 : invoice.Tot__c;
        oldestDaysLate = Math.max(oldestDaysLate, invoice.Due__c.daysBetween(today));
      }
    }
    if (overdue > 0) {
      flags.add(
        new Flag(
          oldestDaysLate > INVOICE_HIGH_DAYS_LATE ? HIGH : MEDIUM,
          overdue + (overdue == 1 ? ' overdue invoice' : ' overdue invoices'),
          formatMoney(overdueTotal) + ' outstanding, oldest ' + oldestDaysLate + ' days late'
        )
      );
      return overdue + ' overdue · ' + formatMoney(overdueTotal);
    }
    return unpaid == 0 ? 'All paid' : unpaid + ' unpaid, none overdue';
  }

  private static String contractSection(Id siteId, List<Flag> flags) {
    List<Ctrct_Trm__c> contracts = [
      SELECT Sgn_Dt__c, Ntc_Days__c, Excl__c
      FROM Ctrct_Trm__c
      WHERE Site__c = :siteId AND Is_Arch__c = FALSE
      WITH USER_MODE
      ORDER BY Sgn_Dt__c DESC NULLS LAST
      LIMIT 1
    ];
    if (contracts.isEmpty()) {
      flags.add(new Flag(LOW, 'No signed contract on file', 'Check with the partner team'));
      return 'None on file';
    }
    Ctrct_Trm__c contract = contracts[0];
    List<String> parts = new List<String>();
    parts.add(contract.Sgn_Dt__c == null ? 'Signed' : 'Signed ' + formatDate(contract.Sgn_Dt__c));
    if (contract.Ntc_Days__c != null) {
      parts.add(contract.Ntc_Days__c.intValue() + '-day notice');
    }
    if (contract.Excl__c) {
      parts.add('Exclusive');
    }
    return String.join(parts, ' · ');
  }

  private static List<Flag> bySeverity(List<Flag> flags) {
    List<Flag> ordered = new List<Flag>();
    for (String severity : new List<String>{ HIGH, MEDIUM, LOW }) {
      for (Flag flag : flags) {
        if (flag.severityLabel == severity) {
          ordered.add(flag);
        }
      }
    }
    return ordered;
  }

  private static String statusFor(List<Flag> flags) {
    String status = STATUS_HEALTHY;
    for (Flag flag : flags) {
      if (flag.severityLabel == HIGH) {
        return STATUS_AT_RISK;
      }
      if (flag.severityLabel == MEDIUM) {
        status = STATUS_ATTENTION;
      }
    }
    return status;
  }

  private static String summaryFor(List<Flag> flags) {
    if (flags.isEmpty()) {
      return 'Reviews, disputes, compliance, invoices and contract all look fine.';
    }
    Integer highCount = 0;
    for (Flag flag : flags) {
      if (flag.severityLabel == HIGH) {
        highCount++;
      }
    }
    return flags.size() +
      (flags.size() == 1 ? ' thing' : ' things') +
      ' to look at before your call' +
      (highCount == 0 ? '.' : ', ' + highCount + ' high priority.');
  }

  private static String formatDate(Date d) {
    return Datetime.newInstance(d, Time.newInstance(0, 0, 0, 0)).format('MMM d, yyyy');
  }

  private static String formatMoney(Decimal amount) {
    // Decimal.format() drops trailing zeros ($1,240.5), so format dollars and cents separately.
    Decimal rounded = amount.setScale(2);
    Long dollars = rounded.longValue();
    Integer cents = Math.abs(((rounded - dollars) * 100).intValue());
    return '$' + dollars.format() + '.' + String.valueOf(cents).leftPad(2, '0');
  }

  /**
   * Input parameters for the invocable action
   */
  global class Input {
    @InvocableVariable(
      label='Partner Name'
      description='Name of the partner storefront, for example Ballard Seafood Shack. Ask the user which partner if they have not said.'
      required=true
    )
    public String partnerName;
  }

  /**
   * Response from the invocable action
   */
  global class Output {
    @InvocableVariable(label='Success' description='Whether the operation was successful')
    public Boolean isSuccess;

    @InvocableVariable(label='Message' description='Success or error message')
    public String message;

    @InvocableVariable(label='Partner Health' description='Health summary for the partner')
    public PartnerHealth result;
  }

  global class PartnerHealth {
    @InvocableVariable
    public String partnerName;
    @InvocableVariable
    public String subtitle;
    @InvocableVariable
    public String statusLabel;
    @InvocableVariable
    public String summary;
    @InvocableVariable
    public String attentionTitle;
    @InvocableVariable
    public String allClear;
    @InvocableVariable
    public List<Flag> flags;
    @InvocableVariable
    public String ratingLabel;
    @InvocableVariable
    public String disputesLabel;
    @InvocableVariable
    public String licenceLabel;
    @InvocableVariable
    public String hygieneLabel;
    @InvocableVariable
    public String invoicesLabel;
    @InvocableVariable
    public String contractLabel;
  }

  global class Flag {
    public Flag() {
    }
    public Flag(String severityLabel, String title, String detail) {
      this.severityLabel = severityLabel;
      this.title = title;
      this.detail = detail;
    }

    @InvocableVariable
    public String severityLabel;
    @InvocableVariable
    public String title;
    @InvocableVariable
    public String detail;
  }
}