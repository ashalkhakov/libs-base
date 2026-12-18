/*
 * general.m - NSCalendar and NSDateComponents as they were before 10.9:
 * days measured across daylight saving changes, components and their
 * differences, nanoseconds, ordinality, calendar identifiers, copies,
 * and the validity and equality of components.
 *
 * Every expected value is what macOS 15 returns for the same call, with the
 * same calendar (Gregorian, first weekday Sunday, one day in the first
 * week) and time zone.  Sao Paulo's clocks skipped midnight on 2017-10-15
 * and repeated 23:00 on 2018-02-17; Havana's repeated midnight on
 * 2023-11-05; New York skipped 02:00-03:00 on 2024-03-10 and repeated
 * 01:00-02:00 on 2024-11-03.
 */
#import <Foundation/Foundation.h>
#import "Testing.h"

#if	defined(GS_USE_ICU)
#define	NSCALENDAR_SUPPORTED	GS_USE_ICU
#else
#define	NSCALENDAR_SUPPORTED	1 /* Assume Apple support */
#endif

#define	X	NSDateComponentUndefined
#define	NONE	(-1.0e300)

static NSCalendar	*cal = nil;

static void
setup(NSString *zone, NSString *locale)
{
  RELEASE(cal);
  cal = [[NSCalendar alloc]
    initWithCalendarIdentifier: NSCalendarIdentifierGregorian];
  [cal setLocale: AUTORELEASE([[NSLocale alloc]
    initWithLocaleIdentifier: locale])];
  [cal setTimeZone: [NSTimeZone timeZoneWithName: zone]];
  [cal setFirstWeekday: 1];
  [cal setMinimumDaysInFirstWeek: 1];
}

static NSDate *
D(NSTimeInterval t)
{
  return [NSDate dateWithTimeIntervalSince1970: t];
}

static BOOL
is(NSDate *date, NSTimeInterval t)
{
  if (t == NONE)
    {
      return date == nil;
    }
  return date != nil && [date timeIntervalSince1970] == t;
}

static NSDateComponents *
YMD(NSInteger y, NSInteger mo, NSInteger d, NSInteger h, NSInteger mi,
  NSInteger s)
{
  NSDateComponents	*c = AUTORELEASE([NSDateComponents new]);

  [c setYear: y];
  [c setMonth: mo];
  [c setDay: d];
  [c setHour: h];
  [c setMinute: mi];
  [c setSecond: s];
  return c;
}

/* Whether c has exactly the values given for units, and no others. */
static BOOL
has(NSDateComponents *c, NSCalendarUnit units, const NSInteger *values)
{
  NSCalendarUnit	u;
  int			i = 0;

  if (c == nil)
    {
      return NO;
    }
  for (u = NSCalendarUnitEra; u <= NSCalendarUnitNanosecond; u <<= 1)
    {
      if (u == NSWeekCalendarUnit)
	{
	  continue;
	}
      if (units & u)
	{
	  if ([c valueForComponent: u] != values[i++])
	    {
	      return NO;
	    }
	}
      else if ([c valueForComponent: u] != X)
	{
	  return NO;
	}
    }
  return YES;
}

typedef struct {
  NSCalendarUnit	smaller;
  NSCalendarUnit	larger;
  NSUInteger		ordinality;
} Ordinality;

/* For Friday 2024-03-15 10:45:30 EDT. */
static Ordinality	ordinalities[] = {
  { NSCalendarUnitDay, NSCalendarUnitMonth, 15 },
  { NSCalendarUnitDay, NSCalendarUnitYear, 75 },
  { NSCalendarUnitDay, NSCalendarUnitWeekOfYear, 6 },
  { NSCalendarUnitDay, NSCalendarUnitWeekOfMonth, 6 },
  { NSCalendarUnitWeekday, NSCalendarUnitWeekOfYear, 6 },
  { NSCalendarUnitWeekday, NSCalendarUnitMonth, 3 },
  { NSCalendarUnitWeekdayOrdinal, NSCalendarUnitMonth, 3 },
  { NSCalendarUnitHour, NSCalendarUnitDay, 11 },
  { NSCalendarUnitHour, NSCalendarUnitYear, 1787 },
  { NSCalendarUnitHour, NSCalendarUnitWeekOfYear, 131 },
  { NSCalendarUnitMinute, NSCalendarUnitHour, 46 },
  { NSCalendarUnitSecond, NSCalendarUnitMinute, 31 },
  { NSCalendarUnitMonth, NSCalendarUnitYear, 3 },
  { NSCalendarUnitMonth, NSCalendarUnitQuarter, 3 },
  { NSCalendarUnitQuarter, NSCalendarUnitYear, 1 },
  { NSCalendarUnitWeekOfYear, NSCalendarUnitYear, 11 },
  { NSCalendarUnitWeekOfMonth, NSCalendarUnitMonth, 3 },
  { NSCalendarUnitYear, NSCalendarUnitEra, 2024 },
  { NSCalendarUnitDay, NSCalendarUnitDay, NSNotFound },
  { NSCalendarUnitYear, NSCalendarUnitMonth, NSNotFound },
  { NSCalendarUnitWeekOfYear, NSCalendarUnitMonth, NSNotFound },
};

int main()
{
  START_SET("NSCalendar general")
    NSDateComponents	*c;
    NSDate		*d;
    NSDate		*start;
    NSTimeInterval	length;
    NSInteger		e, y, m, dd;
    unsigned		i;
    BOOL		ok;

    if (!NSCALENDAR_SUPPORTED)
      SKIP("NSCalendar not supported\nThe ICU library was not available when GNUstep-base was built")

    setup(@"America/Sao_Paulo", @"pt_BR");
    start = nil;
    length = 0;
    ok = [cal rangeOfUnit: NSCalendarUnitDay startDate: &start
      interval: &length forDate: D(1508068800.0)];
    PASS(ok && is(start, 1508036400.0) && length == 82800.0,
      "a day without midnight is 23 hours from its first moment");
    ok = [cal rangeOfUnit: NSCalendarUnitDay startDate: &start
      interval: &length forDate: D(1518868800.0)];
    PASS(ok && is(start, 1518832800.0) && length == 90000.0,
      "a day with a repeated hour is 25 hours");
    setup(@"America/Havana", @"es_CU");
    ok = [cal rangeOfUnit: NSCalendarUnitDay startDate: &start
      interval: &length forDate: D(1699185600.0)];
    PASS(ok && is(start, 1699156800.0) && length == 90000.0,
      "a day with two midnights starts at the first and is 25 hours");

    /* 2024-12-30 23:30:15.123456789Z is Tuesday 31 December in Berlin. */
    setup(@"Europe/Berlin", @"de_DE");
    d = D(1735601415.0 + 0.123456789);
    {
      NSCalendarUnit	units[] = { NSCalendarUnitEra, NSCalendarUnitYear,
	NSCalendarUnitMonth, NSCalendarUnitDay, NSCalendarUnitHour,
	NSCalendarUnitMinute, NSCalendarUnitSecond, NSCalendarUnitNanosecond,
	NSCalendarUnitWeekday, NSCalendarUnitWeekdayOrdinal,
	NSCalendarUnitQuarter, NSCalendarUnitWeekOfMonth,
	NSCalendarUnitWeekOfYear, NSCalendarUnitYearForWeekOfYear };
      NSInteger		values[] = { 1, 2024, 12, 31, 0, 30, 15, 123456716,
	3, 5, 4, 5, 1, 2025 };
      NSInteger		all[] = { 1, 2024, 12, 31, 0, 30, 15, 3, 5, 4, 5, 1,
	2025, 123456716 };
      NSInteger		tokyo[] = { 1, 2024, 12, 31, 8, 30, 15, 3, 5, 4, 5, 1,
	2025, 123456716 };
      NSInteger		day[] = { 31 };

      for (i = 0; i < sizeof(units) / sizeof(units[0]); i++)
	{
	  PASS([cal component: units[i] fromDate: d] == values[i],
	    "-component:fromDate: unit %lx", (unsigned long)units[i]);
	}
      c = [cal components: NSCalendarUnitEra | NSCalendarUnitYear
	| NSCalendarUnitMonth | NSCalendarUnitDay | NSCalendarUnitHour
	| NSCalendarUnitMinute | NSCalendarUnitSecond | NSCalendarUnitWeekday
	| NSCalendarUnitWeekdayOrdinal | NSCalendarUnitQuarter
	| NSCalendarUnitWeekOfMonth | NSCalendarUnitWeekOfYear
	| NSCalendarUnitYearForWeekOfYear | NSCalendarUnitNanosecond
		 fromDate: d];
      PASS(has(c, NSCalendarUnitEra | NSCalendarUnitYear | NSCalendarUnitMonth
	| NSCalendarUnitDay | NSCalendarUnitHour | NSCalendarUnitMinute
	| NSCalendarUnitSecond | NSCalendarUnitWeekday
	| NSCalendarUnitWeekdayOrdinal | NSCalendarUnitQuarter
	| NSCalendarUnitWeekOfMonth | NSCalendarUnitWeekOfYear
	| NSCalendarUnitYearForWeekOfYear | NSCalendarUnitNanosecond, all),
	"-components:fromDate: gives nanoseconds, not milliseconds");
      c = [cal components: NSCalendarUnitCalendar | NSCalendarUnitTimeZone
	| NSCalendarUnitDay fromDate: d];
      PASS(has(c, NSCalendarUnitDay, day)
	&& [[[c calendar] calendarIdentifier] isEqual: @"gregorian"]
	&& [[[c timeZone] name] isEqual: @"Europe/Berlin"],
	"-components:fromDate: sets the calendar and time zone asked for");
      PASS([cal component: NSCalendarUnitNanosecond fromDate: D(-0.25)]
	== 750000000
	&& [cal component: NSCalendarUnitSecond fromDate: D(-0.25)] == 59,
	"-component:fromDate: before 1970 counts nanoseconds up from the second");

      e = y = m = dd = -1;
      [cal getEra: &e year: &y month: &m day: &dd fromDate: d];
      PASS(e == 1 && y == 2024 && m == 12 && dd == 31,
	"-getEra:year:month:day:fromDate:");
      e = y = m = dd = -1;
      [cal getEra: &e yearForWeekOfYear: &y weekOfYear: &m weekday: &dd
	fromDate: d];
      PASS(e == 1 && y == 2025 && m == 1 && dd == 3,
	"-getEra:yearForWeekOfYear:weekOfYear:weekday:fromDate:");
      e = y = m = dd = -1;
      [cal getHour: &e minute: &y second: &m nanosecond: &dd fromDate: d];
      PASS(e == 0 && y == 30 && m == 15 && dd == 123456716,
	"-getHour:minute:second:nanosecond:fromDate:");
      [cal getHour: NULL minute: NULL second: NULL nanosecond: &dd
	fromDate: D(0.5)];
      PASS(dd == 500000000,
	"-getHour:minute:second:nanosecond:fromDate: half a second is"
	" 500000000 nanoseconds");
    }

    setup(@"America/New_York", @"en_US");
    {
      NSInteger	ymd[] = { 0, 1, 1 };
      NSInteger	md[] = { -1, -1 };
      NSInteger	dh[] = { 1, 0 };
      NSInteger	h[] = { 23 };
      NSInteger	wd[] = { 5, 2 };
      NSInteger	sns[] = { 2, 750000000 };
      NSInteger	ey[] = { 0, 24 };
      NSInteger	w[] = { 19 };
      NSInteger	day[] = { 19 };

      PASS(has([cal components: NSCalendarUnitYear | NSCalendarUnitMonth
	| NSCalendarUnitDay fromDate: D(1706720400.0) toDate: D(1709312400.0)
	options: 0], NSCalendarUnitYear | NSCalendarUnitMonth
	| NSCalendarUnitDay, ymd),
	"-components:fromDate:toDate:options: 31 January to 1 March");
      PASS(has([cal components: NSCalendarUnitMonth | NSCalendarUnitDay
	fromDate: D(1709312400.0) toDate: D(1706720400.0) options: 0],
	NSCalendarUnitMonth | NSCalendarUnitDay, md),
	"-components:fromDate:toDate:options: backwards");
      PASS(has([cal components: NSCalendarUnitDay | NSCalendarUnitHour
	fromDate: D(1710003600.0) toDate: D(1710086400.0) options: 0],
	NSCalendarUnitDay | NSCalendarUnitHour, dh),
	"-components:fromDate:toDate:options: a day of 23 hours is a day");
      PASS(has([cal components: NSCalendarUnitHour
	fromDate: D(1710003600.0) toDate: D(1710086400.0) options: 0],
	NSCalendarUnitHour, h),
	"-components:fromDate:toDate:options: a day of 23 hours in hours");
      PASS(has([cal components: NSCalendarUnitWeekOfYear | NSCalendarUnitDay
	fromDate: D(1709312400.0) toDate: D(1710954000.0) options: 0],
	NSCalendarUnitDay | NSCalendarUnitWeekOfYear, wd),
	"-components:fromDate:toDate:options: weeks and days");
      PASS(has([cal components: NSCalendarUnitSecond | NSCalendarUnitNanosecond
	fromDate: D(1709312400.0) toDate: D(1709312402.75) options: 0],
	NSCalendarUnitSecond | NSCalendarUnitNanosecond, sns),
	"-components:fromDate:toDate:options: nanoseconds");
      PASS(has([cal components: NSCalendarUnitEra | NSCalendarUnitYear
	fromDate: D(947955600.0) toDate: D(1732122000.0) options: 0],
	NSCalendarUnitEra | NSCalendarUnitYear, ey),
	"-components:fromDate:toDate:options: era and year");
      PASS(has([cal components: NSCalendarUnitWeekday
	fromDate: D(1709312400.0) toDate: D(1710954000.0) options: 0],
	NSCalendarUnitWeekday, w),
	"-components:fromDate:toDate:options: weekdays count days");
      c = [cal components: NSCalendarUnitCalendar | NSCalendarUnitDay
	fromDate: D(1709312400.0) toDate: D(1710954000.0) options: 0];
      PASS(has(c, NSCalendarUnitDay, day) && [c calendar] != nil,
	"-components:fromDate:toDate:options: sets the calendar asked for");
    }

    setup(@"America/New_York", @"en_US");
    d = D(1710513930.0);	/* Friday 2024-03-15 10:45:30 EDT */
    for (i = 0; i < sizeof(ordinalities) / sizeof(ordinalities[0]); i++)
      {
	PASS([cal ordinalityOfUnit: ordinalities[i].smaller
			    inUnit: ordinalities[i].larger
			   forDate: d] == ordinalities[i].ordinality,
	  "-ordinalityOfUnit:inUnit:forDate: %lx in %lx",
	  (unsigned long)ordinalities[i].smaller,
	  (unsigned long)ordinalities[i].larger);
      }
    PASS([cal ordinalityOfUnit: NSCalendarUnitHour inUnit: NSCalendarUnitDay
      forDate: D(1710055800.0)] == 4,
      "-ordinalityOfUnit:inUnit:forDate: 03:30 after a gap is in hour 4");
    PASS([cal ordinalityOfUnit: NSCalendarUnitHour inUnit: NSCalendarUnitDay
      forDate: D(1730615400.0)] == 2,
      "-ordinalityOfUnit:inUnit:forDate: the second 01:30 is in hour 2");

    PASS_EQUAL(NSCalendarIdentifierISO8601, @"iso8601",
      "NSCalendarIdentifierISO8601 is ICU's name");
    PASS_EQUAL(NSCalendarIdentifierEthiopicAmeteMihret, @"ethiopic",
      "NSCalendarIdentifierEthiopicAmeteMihret is ICU's name");
    PASS_EQUAL(NSCalendarIdentifierIslamicTabular, @"islamic-tbla",
      "NSCalendarIdentifierIslamicTabular is ICU's name");
    PASS_EQUAL(NSCalendarIdentifierIslamicUmmAlQura, @"islamic-umalqura",
      "NSCalendarIdentifierIslamicUmmAlQura is ICU's name");
    {
      NSString	*known[] = { NSCalendarIdentifierGregorian,
	NSCalendarIdentifierISO8601, NSCalendarIdentifierHebrew,
	NSCalendarIdentifierIslamicUmmAlQura, NSCalendarIdentifierJapanese,
	NSCalendarIdentifierChinese };
      NSCalendar	*iso;

      for (i = 0; i < sizeof(known) / sizeof(known[0]); i++)
	{
	  PASS_EQUAL([[NSCalendar calendarWithIdentifier: known[i]]
	    calendarIdentifier], known[i],
	    "+calendarWithIdentifier: %s", [known[i] UTF8String]);
	}
      PASS([NSCalendar calendarWithIdentifier: @"bogus"] == nil,
	"+calendarWithIdentifier: an unknown identifier");
      PASS([NSCalendar calendarWithIdentifier: @"gregory"] == nil,
	"+calendarWithIdentifier: the BCP 47 name is not an identifier");
      iso = [NSCalendar calendarWithIdentifier: NSCalendarIdentifierISO8601];
      PASS([iso firstWeekday] == 2 && [iso minimumDaysInFirstWeek] == 4,
	"the ISO 8601 calendar's weeks start on Monday with four days");
    }

    setup(@"UTC", @"en_US");
    c = YMD(2024, 2, 30, X, X, X);
    PASS(![c isValidDate], "-isValidDate without a calendar");
    PASS(![c isValidDateInCalendar: cal], "-isValidDateInCalendar: 30 February");
    [c setCalendar: cal];
    PASS(![c isValidDate], "-isValidDate 30 February");
    PASS(is([c date], 1709251200.0), "-date of 30 February is 1 March");
    PASS([YMD(2024, 2, 29, X, X, X) isValidDateInCalendar: cal],
      "-isValidDateInCalendar: 29 February 2024");
    PASS(![YMD(2023, 2, 29, X, X, X) isValidDateInCalendar: cal],
      "-isValidDateInCalendar: 29 February 2023");
    PASS(![YMD(2024, 1, 1, 24, 0, 0) isValidDateInCalendar: cal],
      "-isValidDateInCalendar: 24:00");
    PASS(![YMD(2024, 1, 1, 23, 60, 0) isValidDateInCalendar: cal],
      "-isValidDateInCalendar: 23:60");
    PASS(![YMD(X, 13, X, X, X, X) isValidDateInCalendar: cal],
      "-isValidDateInCalendar: month 13");
    PASS([YMD(X, 12, X, X, X, X) isValidDateInCalendar: cal],
      "-isValidDateInCalendar: month 12");
    PASS([YMD(X, X, 31, X, X, X) isValidDateInCalendar: cal],
      "-isValidDateInCalendar: day 31");
    PASS(![YMD(X, 2, 31, X, X, X) isValidDateInCalendar: cal],
      "-isValidDateInCalendar: 31 February");
    PASS([YMD(X, X, X, X, X, X) isValidDateInCalendar: cal],
      "-isValidDateInCalendar: no components");
    c = YMD(2024, 1, 1, X, X, X);
    [c setWeekday: 2];
    PASS([c isValidDateInCalendar: cal],
      "-isValidDateInCalendar: 1 January 2024 is a Monday");
    [c setWeekday: 3];
    PASS(![c isValidDateInCalendar: cal],
      "-isValidDateInCalendar: 1 January 2024 is not a Tuesday");
    c = YMD(2024, 1, 1, X, X, X);
    [c setNanosecond: 999999999];
    PASS([c isValidDateInCalendar: cal],
      "-isValidDateInCalendar: nanosecond 999999999");
    [c setNanosecond: 1000000000];
    PASS(![c isValidDateInCalendar: cal],
      "-isValidDateInCalendar: nanosecond 1000000000");
    c = YMD(2024, 3, 10, 2, 30, 0);
    [c setTimeZone: [NSTimeZone timeZoneWithName: @"America/New_York"]];
    PASS(![c isValidDateInCalendar: cal],
      "-isValidDateInCalendar: a time skipped in the components' time zone");
    c = YMD(2024, 1, 1, X, X, X);
    [c setQuarter: 2];
    PASS(![c isValidDateInCalendar: cal],
      "-isValidDateInCalendar: a quarter the date is not in");

    c = YMD(X, X, X, X, X, X);
    PASS([c valueForComponent: NSCalendarUnitDay] == X,
      "-valueForComponent: a unit not set");
    PASS([c valueForComponent: NSCalendarUnitCalendar] == X,
      "-valueForComponent: the calendar unit");
    PASS([c valueForComponent: NSCalendarUnitDay | NSCalendarUnitMonth] == X,
      "-valueForComponent: two units");
    [c setValue: 5 forComponent: NSCalendarUnitDay | NSCalendarUnitMonth];
    PASS([c day] == X && [c month] == X,
      "-setValue:forComponent: two units sets nothing");
    [c setValue: 7 forComponent: NSCalendarUnitWeekOfYear];
    PASS([c weekOfYear] == 7, "-setValue:forComponent: week of year");

    c = YMD(2024, 1, 1, 10, X, X);
    [c setCalendar: cal];
    [c setTimeZone: [NSTimeZone timeZoneWithName: @"Asia/Tokyo"]];
    PASS(is([c date], 1704070800.0), "-date uses the components' time zone");
    PASS([YMD(2024, 1, 1, 10, X, X) date] == nil, "-date without a calendar");
    PASS_EQUAL(YMD(2024, 1, 1, 10, X, X), YMD(2024, 1, 1, 10, X, X),
      "-isEqual: the same components");
    PASS(![YMD(2024, 1, 1, 10, X, X) isEqual: YMD(2024, 1, 1, 11, X, X)],
      "-isEqual: different components");
    PASS([YMD(2024, 1, 1, 10, X, X) hash] == [YMD(2024, 1, 1, 10, X, X) hash],
      "-hash of equal components");
    c = YMD(2024, 1, 1, 10, X, X);
    [c setCalendar: cal];
    PASS([c calendar] != cal, "-setCalendar: copies the calendar");
    [cal setTimeZone: [NSTimeZone timeZoneWithName: @"Asia/Tokyo"]];
    PASS([[[c calendar] timeZone] isEqual: [NSTimeZone timeZoneWithName: @"UTC"]],
      "a calendar set in components is not changed with the original");
    PASS([cal copy] != cal, "-copy of a calendar is a new calendar");
    [cal setFirstWeekday: 3];
    PASS([AUTORELEASE([cal copy]) firstWeekday] == 3,
      "-copy keeps the first weekday");
    c = [cal components: NSCalendarUnitMonth fromDate: D(1710513930.0)];
    PASS([c isLeapMonth] == NO, "-isLeapMonth");

    RELEASE(cal);
  END_SET("NSCalendar general")
  return 0;
}
