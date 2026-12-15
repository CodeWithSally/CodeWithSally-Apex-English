/**
 * @description Business-day date arithmetic. A business day is any date that is
 * not a Saturday, not a Sunday and not in the supplied holiday set. Uses no org
 * data, SOQL or configuration.
 *
 * Behavior common to both methods:
 * - A null `holidays` set means there are no holidays.
 * - Holidays that fall on a weekend have no extra effect.
 * - A null date or day count throws BusinessDaysException.
 * - No date range is enforced. Salesforce limits the dates a field can store,
 *   so check a result before saving it if the inputs can be that extreme.
 * - Dates are walked one at a time, so CPU time grows with the size of the span.
 */
public with sharing class BusinessDays {
    /** @description Thrown when an argument is null or unsupported. */
    public class BusinessDaysException extends Exception {
    }

    // 1900-01-06 was a Saturday. Used to find the weekday independently of locale.
    private static final Date KNOWN_SATURDAY = Date.newInstance(1900, 1, 6);

    // The most negative Integer has no positive counterpart, so Math.abs fails on it.
    private static final Integer SMALLEST_INTEGER = -2147483647 - 1;

    /**
     * @description Returns the date that is `days` business days from `start`.
     * - Positive `days` moves forward, negative `days` moves backward.
     * - `start` is never counted, whether or not it is a business day. For
     *   example, Saturday plus 1 is Monday, and Saturday minus 1 is Friday.
     * - A non-zero `days` always returns a business day.
     * - `days` = 0 returns `start` unchanged, even on a weekend or holiday.
     * - `days` = -2147483648 throws BusinessDaysException.
     * - A very large `days` can exceed the CPU limit, which cannot be caught.
     * @param start Date to count from
     * @param days Number of business days to move, may be negative
     * @param holidays Non-working dates in addition to weekends, may be null
     * @return The resulting date
     */
    public static Date addBusinessDays(Date start, Integer days, Set<Date> holidays) {
        if (start == null || days == null) {
            throw new BusinessDaysException('start and days are required');
        }
        if (days == SMALLEST_INTEGER) {
            throw new BusinessDaysException('days is out of range');
        }
        Integer direction = days < 0 ? -1 : 1;
        Integer remaining = Math.abs(days);
        Date current = start;
        while (remaining > 0) {
            current = current.addDays(direction);
            if (isBusinessDay(current, holidays)) {
                remaining--;
            }
        }
        return current;
    }

    /**
     * @description Returns the signed number of business days from `a` to `b`.
     * - `a` is excluded and `b` is included. Monday to Tuesday is 1.
     * - The same date for both returns 0.
     * - If `b` is before `a` the result is zero or negative, counted walking
     *   backward from `a`, still excluding `a` and including `b`.
     * - This matches addBusinessDays: for any `n` where the add succeeds,
     *   businessDaysBetween(d, addBusinessDays(d, n, h), h) equals `n`.
     * - Because the end date counts and the start date does not, swapping the
     *   arguments does not always just flip the sign. Friday to Saturday is 0,
     *   while Saturday to Friday is -1.
     * @param a Date to count from (excluded)
     * @param b Date to count to (included)
     * @param holidays Non-working dates in addition to weekends, may be null
     * @return Signed count of business days
     */
    public static Integer businessDaysBetween(Date a, Date b, Set<Date> holidays) {
        if (a == null || b == null) {
            throw new BusinessDaysException('a and b are required');
        }
        Integer direction = b < a ? -1 : 1;
        Integer count = 0;
        Date current = a;
        while (current != b) {
            current = current.addDays(direction);
            if (isBusinessDay(current, holidays)) {
                count += direction;
            }
        }
        return count;
    }

    private static Boolean isBusinessDay(Date day, Set<Date> holidays) {
        // 0 = Saturday, 1 = Sunday. The extra +7 handles dates before the anchor.
        Integer weekday = Math.mod(Math.mod(KNOWN_SATURDAY.daysBetween(day), 7) + 7, 7);
        return weekday > 1 && (holidays == null || !holidays.contains(day));
    }
}
