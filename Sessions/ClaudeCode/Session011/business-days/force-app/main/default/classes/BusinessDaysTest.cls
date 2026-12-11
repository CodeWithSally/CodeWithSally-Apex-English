/** @description Tests for BusinessDays. All dates are fixed and no org data is used. */
@IsTest
private class BusinessDaysTest {
    // December 2026
    private static final Date MON = Date.newInstance(2026, 12, 7);
    private static final Date TUE = Date.newInstance(2026, 12, 8);
    private static final Date WED = Date.newInstance(2026, 12, 9);
    private static final Date THU = Date.newInstance(2026, 12, 10);
    private static final Date FRI = Date.newInstance(2026, 12, 11);
    private static final Date SAT = Date.newInstance(2026, 12, 12);
    private static final Date SUN = Date.newInstance(2026, 12, 13);
    private static final Date NEXT_MON = Date.newInstance(2026, 12, 14);

    @IsTest
    static void addsForwardAcrossWeekend() {
        Assert.areEqual(TUE, BusinessDays.addBusinessDays(MON, 1, null));
        Assert.areEqual(NEXT_MON, BusinessDays.addBusinessDays(FRI, 1, null));
        Assert.areEqual(NEXT_MON, BusinessDays.addBusinessDays(MON, 5, new Set<Date>()));
    }

    @IsTest
    static void subtractsAcrossWeekend() {
        Assert.areEqual(FRI, BusinessDays.addBusinessDays(NEXT_MON, -1, null));
        Assert.areEqual(MON, BusinessDays.addBusinessDays(NEXT_MON, -5, null));
    }

    @IsTest
    static void startsOnWeekend() {
        Assert.areEqual(NEXT_MON, BusinessDays.addBusinessDays(SAT, 1, null));
        Assert.areEqual(NEXT_MON, BusinessDays.addBusinessDays(SUN, 1, null));
        Assert.areEqual(FRI, BusinessDays.addBusinessDays(SUN, -1, null));
    }

    @IsTest
    static void addingZeroReturnsStart() {
        Assert.areEqual(SAT, BusinessDays.addBusinessDays(SAT, 0, null));
        Assert.areEqual(MON, BusinessDays.addBusinessDays(MON, 0, new Set<Date>{ MON }));
    }

    @IsTest
    static void skipsHolidays() {
        Set<Date> holidays = new Set<Date>{ TUE, WED, SAT };
        Assert.areEqual(THU, BusinessDays.addBusinessDays(MON, 1, holidays));
        Assert.areEqual(MON, BusinessDays.addBusinessDays(THU, -1, holidays));
        Assert.areEqual(2, BusinessDays.businessDaysBetween(MON, FRI, holidays));
    }

    @IsTest
    static void weekendHolidayHasNoExtraEffect() {
        Set<Date> holidays = new Set<Date>{ SAT };
        Assert.areEqual(NEXT_MON, BusinessDays.addBusinessDays(FRI, 1, holidays));
        Assert.areEqual(1, BusinessDays.businessDaysBetween(FRI, NEXT_MON, holidays));
        Assert.areEqual(-1, BusinessDays.businessDaysBetween(NEXT_MON, FRI, holidays));
    }

    @IsTest
    static void doesNotCountHolidayDestination() {
        Set<Date> holidays = new Set<Date>{ TUE };
        Assert.areEqual(0, BusinessDays.businessDaysBetween(MON, TUE, holidays));
        Assert.areEqual(0, BusinessDays.businessDaysBetween(WED, TUE, holidays));
    }

    @IsTest
    static void countsLeapDay() {
        // 2028-02-28 is a Monday
        Date feb28 = Date.newInstance(2028, 2, 28);
        Date feb29 = Date.newInstance(2028, 2, 29);
        Date mar1 = Date.newInstance(2028, 3, 1);
        Assert.areEqual(feb29, BusinessDays.addBusinessDays(feb28, 1, null));
        Assert.areEqual(feb29, BusinessDays.addBusinessDays(mar1, -1, null));
        Assert.areEqual(2, BusinessDays.businessDaysBetween(feb28, mar1, null));
    }

    @IsTest
    static void rejectsSmallestInteger() {
        assertAddThrows(MON, -2147483647 - 1, 'days is out of range');
    }

    @IsTest
    static void doesNotLimitResultsToFieldDateRange() {
        // 4000-12-29 and 1700-01-01 are both Fridays
        Assert.areEqual(
            Date.newInstance(4001, 1, 1),
            BusinessDays.addBusinessDays(Date.newInstance(4000, 12, 29), 1, null)
        );
        Assert.areEqual(
            Date.newInstance(1699, 12, 31),
            BusinessDays.addBusinessDays(Date.newInstance(1700, 1, 1), -1, null)
        );
    }

    @IsTest
    static void countsExcludingStartAndIncludingEnd() {
        Assert.areEqual(0, BusinessDays.businessDaysBetween(MON, MON, null));
        Assert.areEqual(1, BusinessDays.businessDaysBetween(MON, TUE, null));
        Assert.areEqual(5, BusinessDays.businessDaysBetween(MON, NEXT_MON, null));
        Assert.areEqual(0, BusinessDays.businessDaysBetween(SAT, SUN, null));
    }

    @IsTest
    static void countsBackwardAsNegative() {
        Assert.areEqual(-5, BusinessDays.businessDaysBetween(NEXT_MON, MON, null));
        Assert.areEqual(0, BusinessDays.businessDaysBetween(FRI, SAT, null));
        Assert.areEqual(-1, BusinessDays.businessDaysBetween(SAT, FRI, null));
    }

    @IsTest
    static void betweenIsTheInverseOfAdd() {
        Set<Date> holidays = new Set<Date>{ WED, NEXT_MON };
        for (Integer offset = 0; offset < 7; offset++) {
            Date start = MON.addDays(offset);
            for (Integer days = -10; days <= 10; days++) {
                Date result = BusinessDays.addBusinessDays(start, days, holidays);
                Assert.areEqual(
                    days,
                    BusinessDays.businessDaysBetween(start, result, holidays),
                    'start ' + start + ', days ' + days
                );
            }
        }
    }

    @IsTest
    static void handlesDatesBeforeWeekdayAnchor() {
        // 1899-12-29 was a Friday and 1900-01-01 a Monday
        Assert.areEqual(
            Date.newInstance(1900, 1, 1),
            BusinessDays.addBusinessDays(Date.newInstance(1899, 12, 29), 1, null)
        );
    }

    @IsTest
    static void rejectsNullArguments() {
        assertAddThrows(null, 1, 'start and days are required');
        assertAddThrows(MON, null, 'start and days are required');
        assertBetweenThrows(null, MON);
        assertBetweenThrows(MON, null);
    }

    private static void assertAddThrows(Date start, Integer days, String message) {
        try {
            BusinessDays.addBusinessDays(start, days, null);
            Assert.fail('Expected BusinessDaysException');
        } catch (BusinessDays.BusinessDaysException e) {
            Assert.areEqual(message, e.getMessage());
        }
    }

    private static void assertBetweenThrows(Date a, Date b) {
        try {
            BusinessDays.businessDaysBetween(a, b, null);
            Assert.fail('Expected BusinessDaysException');
        } catch (BusinessDays.BusinessDaysException e) {
            Assert.areEqual('a and b are required', e.getMessage());
        }
    }
}
