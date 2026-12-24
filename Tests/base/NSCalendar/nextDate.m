/*
 * nextDate.m - the 10.9 searches of NSCalendar: nextDateAfterDate:...,
 * enumerateDatesStartingAfterDate:..., dateBySettingUnit:...,
 * dateBySettingHour:... and date:matchesComponents:.
 *
 * Every expected date is what macOS 15 returns for the same call, with the
 * same calendar (Gregorian, first weekday Sunday, one day in the first
 * week) and time zone.  New York has a daylight saving gap on 2024-03-10
 * (02:00-03:00 missing) and a repeated hour on 2024-11-03 (01:00-02:00
 * twice); Sao Paulo's clocks skipped midnight on 2017-10-15 and repeated
 * 23:00 on 2018-02-17.
 */
#import <Foundation/Foundation.h>
#import "Testing.h"

#if	defined(GS_USE_ICU)
#define	NSCALENDAR_SUPPORTED	GS_USE_ICU
#else
#define	NSCALENDAR_SUPPORTED	1 /* Assume Apple support */
#endif

#ifndef __has_feature
#define __has_feature(x) 0
#endif

#define	X	NSDateComponentUndefined
#define	NONE	(-1.0e300)

static NSCalendar	*cal = nil;

static void
setup(NSString *zone)
{
  RELEASE(cal);
  cal = [[NSCalendar alloc]
    initWithCalendarIdentifier: NSCalendarIdentifierGregorian];
  [cal setLocale: AUTORELEASE([[NSLocale alloc]
    initWithLocaleIdentifier: @"en_US"])];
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

/* era, year, month, day, hour, minute, second, nanosecond, weekday,
 * weekdayOrdinal, weekOfMonth, weekOfYear, yearForWeekOfYear, quarter */
static NSDateComponents *
C(const NSInteger *f)
{
  NSDateComponents	*c = AUTORELEASE([NSDateComponents new]);

  [c setEra: f[0]];
  [c setYear: f[1]];
  [c setMonth: f[2]];
  [c setDay: f[3]];
  [c setHour: f[4]];
  [c setMinute: f[5]];
  [c setSecond: f[6]];
  [c setNanosecond: f[7]];
  [c setWeekday: f[8]];
  [c setWeekdayOrdinal: f[9]];
  [c setWeekOfMonth: f[10]];
  [c setWeekOfYear: f[11]];
  [c setYearForWeekOfYear: f[12]];
  [c setQuarter: f[13]];
  return c;
}

static NSDateComponents *
HMS(NSInteger d, NSInteger h, NSInteger m, NSInteger s)
{
  NSInteger	f[14] = { X, X, X, d, h, m, s, X, X, X, X, X, X, X };

  return C(f);
}

typedef struct {
  const char	*name;
  const char	*zone;
  double	after;
  NSInteger	fields[14];
  NSUInteger	options;
  double	expected;
} Search;

static Search searches[] = {
  { "hour 9, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, 9, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1710594000.0 /* 2024-03-16 13:00:00Z */ },
  { "hour 9, no options, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, 9, X, X, X, X, X, X, X, X, X },
    0,
    1710594000.0 /* 2024-03-16 13:00:00Z */ },
  { "hour 11, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, 11, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1710514800.0 /* 2024-03-15 15:00:00Z */ },
  { "hour 10, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, 10, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1710597600.0 /* 2024-03-16 14:00:00Z */ },
  { "hour 10 minute 45 second 30, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, 10, 45, 30, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1710600330.0 /* 2024-03-16 14:45:30Z */ },
  { "minute 30, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, X, 30, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1710516600.0 /* 2024-03-15 15:30:00Z */ },
  { "minute 50, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, X, 50, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1710514200.0 /* 2024-03-15 14:50:00Z */ },
  { "second 0, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, X, X, 0, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1710513960.0 /* 2024-03-15 14:46:00Z */ },
  { "day 1, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, 1, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1711944000.0 /* 2024-04-01 04:00:00Z */ },
  { "day 15, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, 15, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1713153600.0 /* 2024-04-15 04:00:00Z */ },
  { "day 31, strict, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, 31, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchStrictly,
    1711857600.0 /* 2024-03-31 04:00:00Z */ },
  { "day 31, strict, after 2024-04-15 14:00:00Z in New_York",
    "America/New_York", 1713189600.0 /* 2024-04-15 14:00:00Z */,
    { X, X, X, 31, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchStrictly,
    1717128000.0 /* 2024-05-31 04:00:00Z */ },
  { "day 31, next, after 2024-04-15 14:00:00Z in New_York",
    "America/New_York", 1713189600.0 /* 2024-04-15 14:00:00Z */,
    { X, X, X, 31, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1714536000.0 /* 2024-05-01 04:00:00Z */ },
  { "day 31, next preserving, after 2024-04-15 14:00:00Z in New_York",
    "America/New_York", 1713189600.0 /* 2024-04-15 14:00:00Z */,
    { X, X, X, 31, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTimePreservingSmallerUnits,
    1714572000.0 /* 2024-05-01 14:00:00Z */ },
  { "day 31, previous preserving, after 2024-04-15 14:00:00Z in New_York",
    "America/New_York", 1713189600.0 /* 2024-04-15 14:00:00Z */,
    { X, X, X, 31, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchPreviousTimePreservingSmallerUnits,
    1714485600.0 /* 2024-04-30 14:00:00Z */ },
  { "day 31 hour 10, next, after 2024-04-15 14:00:00Z in New_York",
    "America/New_York", 1713189600.0 /* 2024-04-15 14:00:00Z */,
    { X, X, X, 31, 10, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1714536000.0 /* 2024-05-01 04:00:00Z */ },
  { "day 31 hour 10, next preserving, after 2024-04-15 14:00:00Z in New_York",
    "America/New_York", 1713189600.0 /* 2024-04-15 14:00:00Z */,
    { X, X, X, 31, 10, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTimePreservingSmallerUnits,
    1714572000.0 /* 2024-05-01 14:00:00Z */ },
  { "day 31 hour 10, previous preserving, after 2024-04-15 14:00:00Z in New_York",
    "America/New_York", 1713189600.0 /* 2024-04-15 14:00:00Z */,
    { X, X, X, 31, 10, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchPreviousTimePreservingSmallerUnits,
    1714485600.0 /* 2024-04-30 14:00:00Z */ },
  { "month 2 day 29, strict, after 2024-03-01 14:00:00Z in New_York",
    "America/New_York", 1709301600.0 /* 2024-03-01 14:00:00Z */,
    { X, X, 2, 29, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchStrictly,
    1835413200.0 /* 2028-02-29 05:00:00Z */ },
  { "month 2 day 29, next, after 2024-03-01 14:00:00Z in New_York",
    "America/New_York", 1709301600.0 /* 2024-03-01 14:00:00Z */,
    { X, X, 2, 29, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1740805200.0 /* 2025-03-01 05:00:00Z */ },
  { "month 2 day 29, next preserving, after 2024-03-01 14:00:00Z in New_York",
    "America/New_York", 1709301600.0 /* 2024-03-01 14:00:00Z */,
    { X, X, 2, 29, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTimePreservingSmallerUnits,
    1740837600.0 /* 2025-03-01 14:00:00Z */ },
  { "month 2 day 29, previous preserving, after 2024-03-01 14:00:00Z in New_York",
    "America/New_York", 1709301600.0 /* 2024-03-01 14:00:00Z */,
    { X, X, 2, 29, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchPreviousTimePreservingSmallerUnits,
    1740751200.0 /* 2025-02-28 14:00:00Z */ },
  { "month 2 day 30, strict, after 2024-03-01 14:00:00Z in New_York",
    "America/New_York", 1709301600.0 /* 2024-03-01 14:00:00Z */,
    { X, X, 2, 30, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchStrictly,
    NONE },
  { "month 2 day 30, next, after 2024-03-01 14:00:00Z in New_York",
    "America/New_York", 1709301600.0 /* 2024-03-01 14:00:00Z */,
    { X, X, 2, 30, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1740805200.0 /* 2025-03-01 05:00:00Z */ },
  { "month 6, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, 6, X, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1717214400.0 /* 2024-06-01 04:00:00Z */ },
  { "month 3, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, 3, X, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1740805200.0 /* 2025-03-01 05:00:00Z */ },
  { "month 2 hour 9, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, 2, X, 9, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1738418400.0 /* 2025-02-01 14:00:00Z */ },
  { "year 2030, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, 2030, X, X, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1893474000.0 /* 2030-01-01 05:00:00Z */ },
  { "year 2024, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, 2024, X, X, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    NONE },
  { "year 2020, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, 2020, X, X, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    NONE },
  { "year 2020, next backwards, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, 2020, X, X, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime|NSCalendarSearchBackwards,
    1577854800.0 /* 2020-01-01 05:00:00Z */ },
  { "year 2030 month 7 day 4, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, 2030, 7, 4, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1909368000.0 /* 2030-07-04 04:00:00Z */ },
  { "year 2030 hour 6, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, 2030, X, X, 6, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1893495600.0 /* 2030-01-01 11:00:00Z */ },
  { "hour 9, next backwards, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, 9, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime|NSCalendarSearchBackwards,
    1710507600.0 /* 2024-03-15 13:00:00Z */ },
  { "hour 11, next backwards, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, 11, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime|NSCalendarSearchBackwards,
    1710428400.0 /* 2024-03-14 15:00:00Z */ },
  { "day 1, next backwards, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, 1, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime|NSCalendarSearchBackwards,
    1709269200.0 /* 2024-03-01 05:00:00Z */ },
  { "day 31, strict backwards, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, 31, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchStrictly|NSCalendarSearchBackwards,
    1706677200.0 /* 2024-01-31 05:00:00Z */ },
  { "month 2 day 29, strict backwards, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, 2, 29, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchStrictly|NSCalendarSearchBackwards,
    1709182800.0 /* 2024-02-29 05:00:00Z */ },
  { "weekday 1, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, X, X, X, X, 1, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1710648000.0 /* 2024-03-17 04:00:00Z */ },
  { "weekday 1, next backwards, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, X, X, X, X, 1, X, X, X, X, X },
    NSCalendarMatchNextTime|NSCalendarSearchBackwards,
    1710046800.0 /* 2024-03-10 05:00:00Z */ },
  { "weekday 6, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, X, X, X, X, 6, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1711080000.0 /* 2024-03-22 04:00:00Z */ },
  { "hour 9 weekday 2, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, 9, X, X, X, 2, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1710766800.0 /* 2024-03-18 13:00:00Z */ },
  { "weekday 5 weekdayOrdinal 4, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, X, X, X, X, 5, 4, X, X, X, X },
    NSCalendarMatchNextTime,
    1711598400.0 /* 2024-03-28 04:00:00Z */ },
  { "month 11 weekday 5 weekdayOrdinal 4, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, 11, X, X, X, X, X, 5, 4, X, X, X, X },
    NSCalendarMatchNextTime,
    1732770000.0 /* 2024-11-28 05:00:00Z */ },
  { "weekOfYear 20, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, X, X, X, X, X, X, X, 20, X, X },
    NSCalendarMatchNextTime,
    1715486400.0 /* 2024-05-12 04:00:00Z */ },
  { "weekOfMonth 1, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, X, X, X, X, X, X, 1, X, X, X },
    NSCalendarMatchNextTime,
    1711944000.0 /* 2024-04-01 04:00:00Z */ },
  { "quarter 3, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, X, X, X, X, X, X, X, X, X, 3 },
    NSCalendarMatchNextTime,
    1719806400.0 /* 2024-07-01 04:00:00Z */ },
  { "weekday 2 weekOfYear 1 yearForWeekOfYear 2026, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, X, X, X, X, 2, X, X, 1, 2026, X },
    NSCalendarMatchNextTime,
    1766984400.0 /* 2025-12-29 05:00:00Z */ },
  { "nanosecond 500000000, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, X, X, X, 500000000, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1710513930.5 /* 2024-03-15 14:45:30.5Z */ },
  { "day 15 hour 10 minute 45 second 30, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, 15, 10, 45, 30, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1713192330.0 /* 2024-04-15 14:45:30Z */ },
  { "era 0, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { 0, X, X, X, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    NONE },
  { "nothing, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    NONE },
  { "hour 2 minute 30, strict, after 2024-03-09 17:00:00Z in New_York",
    "America/New_York", 1710003600.0 /* 2024-03-09 17:00:00Z */,
    { X, X, X, X, 2, 30, X, X, X, X, X, X, X, X },
    NSCalendarMatchStrictly,
    1710138600.0 /* 2024-03-11 06:30:00Z */ },
  { "hour 2 minute 30, next, after 2024-03-09 17:00:00Z in New_York",
    "America/New_York", 1710003600.0 /* 2024-03-09 17:00:00Z */,
    { X, X, X, X, 2, 30, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1710054000.0 /* 2024-03-10 07:00:00Z */ },
  { "hour 2 minute 30, next preserving, after 2024-03-09 17:00:00Z in New_York",
    "America/New_York", 1710003600.0 /* 2024-03-09 17:00:00Z */,
    { X, X, X, X, 2, 30, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTimePreservingSmallerUnits,
    1710055800.0 /* 2024-03-10 07:30:00Z */ },
  { "hour 2 minute 30, previous preserving, after 2024-03-09 17:00:00Z in New_York",
    "America/New_York", 1710003600.0 /* 2024-03-09 17:00:00Z */,
    { X, X, X, X, 2, 30, X, X, X, X, X, X, X, X },
    NSCalendarMatchPreviousTimePreservingSmallerUnits,
    1710052200.0 /* 2024-03-10 06:30:00Z */ },
  { "hour 2, strict, after 2024-03-09 17:00:00Z in New_York",
    "America/New_York", 1710003600.0 /* 2024-03-09 17:00:00Z */,
    { X, X, X, X, 2, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchStrictly,
    1710136800.0 /* 2024-03-11 06:00:00Z */ },
  { "hour 2, next, after 2024-03-09 17:00:00Z in New_York",
    "America/New_York", 1710003600.0 /* 2024-03-09 17:00:00Z */,
    { X, X, X, X, 2, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1710054000.0 /* 2024-03-10 07:00:00Z */ },
  { "hour 2, next preserving, after 2024-03-09 17:00:00Z in New_York",
    "America/New_York", 1710003600.0 /* 2024-03-09 17:00:00Z */,
    { X, X, X, X, 2, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTimePreservingSmallerUnits,
    1710054000.0 /* 2024-03-10 07:00:00Z */ },
  { "hour 2, previous preserving, after 2024-03-09 17:00:00Z in New_York",
    "America/New_York", 1710003600.0 /* 2024-03-09 17:00:00Z */,
    { X, X, X, X, 2, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchPreviousTimePreservingSmallerUnits,
    1710050400.0 /* 2024-03-10 06:00:00Z */ },
  { "hour 1 minute 30, next, after 2024-11-02 16:00:00Z in New_York",
    "America/New_York", 1730563200.0 /* 2024-11-02 16:00:00Z */,
    { X, X, X, X, 1, 30, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1730611800.0 /* 2024-11-03 05:30:00Z */ },
  { "hour 1 minute 30, next first, after 2024-11-02 16:00:00Z in New_York",
    "America/New_York", 1730563200.0 /* 2024-11-02 16:00:00Z */,
    { X, X, X, X, 1, 30, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime|NSCalendarMatchFirst,
    1730611800.0 /* 2024-11-03 05:30:00Z */ },
  { "hour 1 minute 30, next last, after 2024-11-02 16:00:00Z in New_York",
    "America/New_York", 1730563200.0 /* 2024-11-02 16:00:00Z */,
    { X, X, X, X, 1, 30, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime|NSCalendarMatchLast,
    1730615400.0 /* 2024-11-03 06:30:00Z */ },
  { "hour 1 minute 30, strict, after 2024-11-02 16:00:00Z in New_York",
    "America/New_York", 1730563200.0 /* 2024-11-02 16:00:00Z */,
    { X, X, X, X, 1, 30, X, X, X, X, X, X, X, X },
    NSCalendarMatchStrictly,
    1730611800.0 /* 2024-11-03 05:30:00Z */ },
  { "hour 1 minute 30, next, after 2024-11-03 05:30:00Z in New_York",
    "America/New_York", 1730611800.0 /* 2024-11-03 05:30:00Z */,
    { X, X, X, X, 1, 30, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1730701800.0 /* 2024-11-04 06:30:00Z */ },
  { "minute 30, next, after 2024-11-03 05:00:00Z in New_York",
    "America/New_York", 1730610000.0 /* 2024-11-03 05:00:00Z */,
    { X, X, X, X, X, 30, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1730611800.0 /* 2024-11-03 05:30:00Z */ },
  { "minute 30, next, after 2024-11-03 05:45:00Z in New_York",
    "America/New_York", 1730612700.0 /* 2024-11-03 05:45:00Z */,
    { X, X, X, X, X, 30, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1730615400.0 /* 2024-11-03 06:30:00Z */ },
  { "hour 1, next, after 2024-11-03 05:00:00Z in New_York",
    "America/New_York", 1730610000.0 /* 2024-11-03 05:00:00Z */,
    { X, X, X, X, 1, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1730700000.0 /* 2024-11-04 06:00:00Z */ },
  { "hour 1, next last, after 2024-11-03 05:00:00Z in New_York",
    "America/New_York", 1730610000.0 /* 2024-11-03 05:00:00Z */,
    { X, X, X, X, 1, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime|NSCalendarMatchLast,
    1730613600.0 /* 2024-11-03 06:00:00Z */ },
  { "hour 0, next, after 2017-10-14 12:00:00Z in Sao_Paulo",
    "America/Sao_Paulo", 1507982400.0 /* 2017-10-14 12:00:00Z */,
    { X, X, X, X, 0, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1508036400.0 /* 2017-10-15 03:00:00Z */ },
  { "hour 0, strict, after 2017-10-14 12:00:00Z in Sao_Paulo",
    "America/Sao_Paulo", 1507982400.0 /* 2017-10-14 12:00:00Z */,
    { X, X, X, X, 0, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchStrictly,
    1508119200.0 /* 2017-10-16 02:00:00Z */ },
  { "day 15, next, after 2017-10-14 12:00:00Z in Sao_Paulo",
    "America/Sao_Paulo", 1507982400.0 /* 2017-10-14 12:00:00Z */,
    { X, X, X, 15, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1508036400.0 /* 2017-10-15 03:00:00Z */ },
  { "day 15, strict, after 2017-10-14 12:00:00Z in Sao_Paulo",
    "America/Sao_Paulo", 1507982400.0 /* 2017-10-14 12:00:00Z */,
    { X, X, X, 15, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchStrictly,
    1508036400.0 /* 2017-10-15 03:00:00Z */ },
  { "day 18, next, after 2018-02-17 12:00:00Z in Sao_Paulo",
    "America/Sao_Paulo", 1518868800.0 /* 2018-02-17 12:00:00Z */,
    { X, X, X, 18, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1518922800.0 /* 2018-02-18 03:00:00Z */ },
  { "hour 23, next, after 2018-02-17 12:00:00Z in Sao_Paulo",
    "America/Sao_Paulo", 1518868800.0 /* 2018-02-17 12:00:00Z */,
    { X, X, X, X, 23, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1518915600.0 /* 2018-02-18 01:00:00Z */ },
  { "hour 23, next last, after 2018-02-17 12:00:00Z in Sao_Paulo",
    "America/Sao_Paulo", 1518868800.0 /* 2018-02-17 12:00:00Z */,
    { X, X, X, X, 23, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime|NSCalendarMatchLast,
    1518919200.0 /* 2018-02-18 02:00:00Z */ },
  { "month 2 hour 9, next, after 2025-02-01 15:00:00Z in New_York",
    "America/New_York", 1738422000.0 /* 2025-02-01 15:00:00Z */,
    { X, X, 2, X, 9, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1769954400.0 /* 2026-02-01 14:00:00Z */ },
  { "month 3, next, after 2024-03-01 05:00:00Z in New_York",
    "America/New_York", 1709269200.0 /* 2024-03-01 05:00:00Z */,
    { X, X, 3, X, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1740805200.0 /* 2025-03-01 05:00:00Z */ },
  { "month 3, next, after 2024-03-01 04:59:59Z in New_York",
    "America/New_York", 1709269199.0 /* 2024-03-01 04:59:59Z */,
    { X, X, 3, X, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1709269200.0 /* 2024-03-01 05:00:00Z */ },
  { "weekday 2, next, after 2024-03-18 04:00:00Z in New_York",
    "America/New_York", 1710734400.0 /* 2024-03-18 04:00:00Z */,
    { X, X, X, X, X, X, X, X, 2, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1711339200.0 /* 2024-03-25 04:00:00Z */ },
  { "weekOfYear 20, next, after 2024-05-14 12:00:00Z in New_York",
    "America/New_York", 1715688000.0 /* 2024-05-14 12:00:00Z */,
    { X, X, X, X, X, X, X, X, X, X, X, 20, X, X },
    NSCalendarMatchNextTime,
    1746936000.0 /* 2025-05-11 04:00:00Z */ },
  { "minute 30, next, after 2024-03-15 14:30:00Z in New_York",
    "America/New_York", 1710513000.0 /* 2024-03-15 14:30:00Z */,
    { X, X, X, X, X, 30, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1710516600.0 /* 2024-03-15 15:30:00Z */ },
  { "hour 10, next backwards, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, 10, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime|NSCalendarSearchBackwards,
    1710511200.0 /* 2024-03-15 14:00:00Z */ },
  { "minute 45, next backwards, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, X, 45, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime|NSCalendarSearchBackwards,
    1710513900.0 /* 2024-03-15 14:45:00Z */ },
  { "minute 46, next backwards, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, X, 46, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime|NSCalendarSearchBackwards,
    1710510360.0 /* 2024-03-15 13:46:00Z */ },
  { "second 0, next backwards, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, X, X, 0, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime|NSCalendarSearchBackwards,
    1710513900.0 /* 2024-03-15 14:45:00Z */ },
  { "second 30, next backwards, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, X, X, 30, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime|NSCalendarSearchBackwards,
    1710513870.0 /* 2024-03-15 14:44:30Z */ },
  { "year 2030 weekday 2, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, 2030, X, X, X, X, X, X, 2, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1893992400.0 /* 2030-01-07 05:00:00Z */ },
  { "quarter 1, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, X, X, X, X, X, X, X, X, X, 1 },
    NSCalendarMatchNextTime,
    1735707600.0 /* 2025-01-01 05:00:00Z */ },
  { "month 4 day 31, next, after 2024-01-01 12:00:00Z in New_York",
    "America/New_York", 1704110400.0 /* 2024-01-01 12:00:00Z */,
    { X, X, 4, 31, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1714536000.0 /* 2024-05-01 04:00:00Z */ },
  { "month 4 day 31, strict, after 2024-01-01 12:00:00Z in New_York",
    "America/New_York", 1704110400.0 /* 2024-01-01 12:00:00Z */,
    { X, X, 4, 31, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchStrictly,
    NONE },
  { "weekday 2 weekdayOrdinal 5, next, after 2024-03-01 12:00:00Z in New_York",
    "America/New_York", 1709294400.0 /* 2024-03-01 12:00:00Z */,
    { X, X, X, X, X, X, X, X, 2, 5, X, X, X, X },
    NSCalendarMatchNextTime,
    1714363200.0 /* 2024-04-29 04:00:00Z */ },
  { "weekday 2 weekdayOrdinal 5, strict, after 2024-03-01 12:00:00Z in New_York",
    "America/New_York", 1709294400.0 /* 2024-03-01 12:00:00Z */,
    { X, X, X, X, X, X, X, X, 2, 5, X, X, X, X },
    NSCalendarMatchStrictly,
    1714363200.0 /* 2024-04-29 04:00:00Z */ },
  { "weekday 2 weekdayOrdinal 5, previous preserving, after 2024-03-01 12:00:00Z in New_York",
    "America/New_York", 1709294400.0 /* 2024-03-01 12:00:00Z */,
    { X, X, X, X, X, X, X, X, 2, 5, X, X, X, X },
    NSCalendarMatchPreviousTimePreservingSmallerUnits,
    1714363200.0 /* 2024-04-29 04:00:00Z */ },
  { "day 29, next, after 2023-02-10 17:00:00Z in New_York",
    "America/New_York", 1676048400.0 /* 2023-02-10 17:00:00Z */,
    { X, X, X, 29, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1677646800.0 /* 2023-03-01 05:00:00Z */ },
  { "second 30, next, after 2024-03-15 14:45:30.5Z in New_York",
    "America/New_York", 1710513930.5 /* 2024-03-15 14:45:30.5Z */,
    { X, X, X, X, X, X, 30, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1710513990.0 /* 2024-03-15 14:46:30Z */ },
  { "nanosecond 0, next, after 2024-03-15 14:45:30.5Z in New_York",
    "America/New_York", 1710513930.5 /* 2024-03-15 14:45:30.5Z */,
    { X, X, X, X, X, X, X, 0, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1710513931.0 /* 2024-03-15 14:45:31Z */ },
  { "hour 23, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, 23, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1710558000.0 /* 2024-03-16 03:00:00Z */ },
  { "month 2 day 29, next backwards, after 2025-06-01 12:00:00Z in New_York",
    "America/New_York", 1748779200.0 /* 2025-06-01 12:00:00Z */,
    { X, X, 2, 29, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime|NSCalendarSearchBackwards,
    1740805200.0 /* 2025-03-01 05:00:00Z */ },
  { "month 2 day 29, previous preserving backwards, after 2025-06-01 12:00:00Z in New_York",
    "America/New_York", 1748779200.0 /* 2025-06-01 12:00:00Z */,
    { X, X, 2, 29, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchPreviousTimePreservingSmallerUnits|NSCalendarSearchBackwards,
    1740747600.0 /* 2025-02-28 13:00:00Z */ },
  { "day 31, next backwards, after 2024-05-15 12:00:00Z in New_York",
    "America/New_York", 1715774400.0 /* 2024-05-15 12:00:00Z */,
    { X, X, X, 31, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime|NSCalendarSearchBackwards,
    1714536000.0 /* 2024-05-01 04:00:00Z */ },
  { "day 31, next backwards, after 2024-06-15 12:00:00Z in New_York",
    "America/New_York", 1718452800.0 /* 2024-06-15 12:00:00Z */,
    { X, X, X, 31, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime|NSCalendarSearchBackwards,
    1717128000.0 /* 2024-05-31 04:00:00Z */ },
  { "day 31, previous preserving backwards, after 2024-06-15 12:00:00Z in New_York",
    "America/New_York", 1718452800.0 /* 2024-06-15 12:00:00Z */,
    { X, X, X, 31, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchPreviousTimePreservingSmallerUnits|NSCalendarSearchBackwards,
    1717128000.0 /* 2024-05-31 04:00:00Z */ },
  { "hour 2 minute 30, next backwards, after 2024-03-10 16:00:00Z in New_York",
    "America/New_York", 1710086400.0 /* 2024-03-10 16:00:00Z */,
    { X, X, X, X, 2, 30, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime|NSCalendarSearchBackwards,
    1710054000.0 /* 2024-03-10 07:00:00Z */ },
  { "hour 2 minute 30, previous preserving backwards, after 2024-03-10 16:00:00Z in New_York",
    "America/New_York", 1710086400.0 /* 2024-03-10 16:00:00Z */,
    { X, X, X, X, 2, 30, X, X, X, X, X, X, X, X },
    NSCalendarMatchPreviousTimePreservingSmallerUnits|NSCalendarSearchBackwards,
    1710052200.0 /* 2024-03-10 06:30:00Z */ },
  { "hour 2 minute 30, strict backwards, after 2024-03-10 16:00:00Z in New_York",
    "America/New_York", 1710086400.0 /* 2024-03-10 16:00:00Z */,
    { X, X, X, X, 2, 30, X, X, X, X, X, X, X, X },
    NSCalendarMatchStrictly|NSCalendarSearchBackwards,
    1709969400.0 /* 2024-03-09 07:30:00Z */ },
  { "hour 1 minute 30, next backwards, after 2024-11-03 12:00:00Z in New_York",
    "America/New_York", 1730635200.0 /* 2024-11-03 12:00:00Z */,
    { X, X, X, X, 1, 30, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime|NSCalendarSearchBackwards,
    1730615400.0 /* 2024-11-03 06:30:00Z */ },
  { "hour 1 minute 30, next backwards last, after 2024-11-03 12:00:00Z in New_York",
    "America/New_York", 1730635200.0 /* 2024-11-03 12:00:00Z */,
    { X, X, X, X, 1, 30, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime|NSCalendarSearchBackwards|NSCalendarMatchLast,
    1730611800.0 /* 2024-11-03 05:30:00Z */ },
  { "day 1 hour 0, next, after 2024-03-31 12:00:00Z in New_York",
    "America/New_York", 1711886400.0 /* 2024-03-31 12:00:00Z */,
    { X, X, X, 1, 0, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1711944000.0 /* 2024-04-01 04:00:00Z */ },
  { "year 2024 month 3 day 15 hour 10, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, 2024, 3, 15, 10, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    NONE },
  { "year 2024 month 3 day 15 hour 11, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, 2024, 3, 15, 11, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1710514800.0 /* 2024-03-15 15:00:00Z */ },
  { "month 2 day 29, previous preserving, after 2023-01-10 17:00:00Z in New_York",
    "America/New_York", 1673370000.0 /* 2023-01-10 17:00:00Z */,
    { X, X, 2, 29, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchPreviousTimePreservingSmallerUnits,
    1677603600.0 /* 2023-02-28 17:00:00Z */ },
  { "day 30, next, after 2023-02-10 17:00:00Z in New_York",
    "America/New_York", 1676048400.0 /* 2023-02-10 17:00:00Z */,
    { X, X, X, 30, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1677646800.0 /* 2023-03-01 05:00:00Z */ },
  { "day 30 hour 5, next preserving, after 2023-02-10 17:00:00Z in New_York",
    "America/New_York", 1676048400.0 /* 2023-02-10 17:00:00Z */,
    { X, X, X, 30, 5, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTimePreservingSmallerUnits,
    1677664800.0 /* 2023-03-01 10:00:00Z */ },
  { "day 30 minute 5, next preserving, after 2023-02-10 17:20:30Z in New_York",
    "America/New_York", 1676049630.0 /* 2023-02-10 17:20:30Z */,
    { X, X, X, 30, X, 5, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTimePreservingSmallerUnits,
    1677690330.0 /* 2023-03-01 17:05:30Z */ },
  { "hour 9, next, after 2024-03-15 12:59:59.5Z in New_York",
    "America/New_York", 1710507599.5 /* 2024-03-15 12:59:59.5Z */,
    { X, X, X, X, 9, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1710507600.0 /* 2024-03-15 13:00:00Z */ },
  { "month 4 weekday 1, next, after 2024-03-15 12:00:00Z in New_York",
    "America/New_York", 1710504000.0 /* 2024-03-15 12:00:00Z */,
    { X, X, 4, X, X, X, X, X, 1, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1712462400.0 /* 2024-04-07 04:00:00Z */ },
  { "weekOfYear 53, next, after 2024-03-15 12:00:00Z in New_York",
    "America/New_York", 1710504000.0 /* 2024-03-15 12:00:00Z */,
    { X, X, X, X, X, X, X, X, X, X, X, 53, X, X },
    NSCalendarMatchNextTime,
    1861246800.0 /* 2028-12-24 05:00:00Z */ },
  { "weekOfYear 53, strict, after 2024-03-15 12:00:00Z in New_York",
    "America/New_York", 1710504000.0 /* 2024-03-15 12:00:00Z */,
    { X, X, X, X, X, X, X, X, X, X, X, 53, X, X },
    NSCalendarMatchStrictly,
    1861246800.0 /* 2028-12-24 05:00:00Z */ },
  { "hour 2 minute 30 weekday 1, next, after 2024-03-09 17:00:00Z in New_York",
    "America/New_York", 1710003600.0 /* 2024-03-09 17:00:00Z */,
    { X, X, X, X, 2, 30, X, X, 1, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1710054000.0 /* 2024-03-10 07:00:00Z */ },
  { "hour 0 minute 30, next, after 2017-10-14 12:00:00Z in Sao_Paulo",
    "America/Sao_Paulo", 1507982400.0 /* 2017-10-14 12:00:00Z */,
    { X, X, X, X, 0, 30, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1508036400.0 /* 2017-10-15 03:00:00Z */ },
  { "hour 0 minute 30, next preserving, after 2017-10-14 12:00:00Z in Sao_Paulo",
    "America/Sao_Paulo", 1507982400.0 /* 2017-10-14 12:00:00Z */,
    { X, X, X, X, 0, 30, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTimePreservingSmallerUnits,
    1508038200.0 /* 2017-10-15 03:30:00Z */ },
  { "hour 0 minute 30, previous preserving, after 2017-10-14 12:00:00Z in Sao_Paulo",
    "America/Sao_Paulo", 1507982400.0 /* 2017-10-14 12:00:00Z */,
    { X, X, X, X, 0, 30, X, X, X, X, X, X, X, X },
    NSCalendarMatchPreviousTimePreservingSmallerUnits,
    1508034600.0 /* 2017-10-15 02:30:00Z */ },
  { "day 15 hour 0 minute 0, next, after 2017-10-14 12:00:00Z in Sao_Paulo",
    "America/Sao_Paulo", 1507982400.0 /* 2017-10-14 12:00:00Z */,
    { X, X, X, 15, 0, 0, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1508036400.0 /* 2017-10-15 03:00:00Z */ },
  { "day 15 hour 0 minute 0, strict, after 2017-10-14 12:00:00Z in Sao_Paulo",
    "America/Sao_Paulo", 1507982400.0 /* 2017-10-14 12:00:00Z */,
    { X, X, X, 15, 0, 0, X, X, X, X, X, X, X, X },
    NSCalendarMatchStrictly,
    1510711200.0 /* 2017-11-15 02:00:00Z */ },
  { "minute 30, next, after 2017-10-15 02:45:00Z in Sao_Paulo",
    "America/Sao_Paulo", 1508035500.0 /* 2017-10-15 02:45:00Z */,
    { X, X, X, X, X, 30, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1508038200.0 /* 2017-10-15 03:30:00Z */ },
  { "hour 0, next backwards, after 2017-10-15 12:00:00Z in Sao_Paulo",
    "America/Sao_Paulo", 1508068800.0 /* 2017-10-15 12:00:00Z */,
    { X, X, X, X, 0, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime|NSCalendarSearchBackwards,
    1508036400.0 /* 2017-10-15 03:00:00Z */ },
  { "day 15 minute 30, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, 15, X, 30, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1713155400.0 /* 2024-04-15 04:30:00Z */ },
  { "day 16 minute 30, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, 16, X, 30, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1710563400.0 /* 2024-03-16 04:30:00Z */ },
  { "hour 9 second 30, next, after 2024-03-15 13:10:00Z in New_York",
    "America/New_York", 1710508200.0 /* 2024-03-15 13:10:00Z */,
    { X, X, X, X, 9, X, 30, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1710594030.0 /* 2024-03-16 13:00:30Z */ },
  { "hour 11 second 30, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, 11, X, 30, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1710514830.0 /* 2024-03-15 15:00:30Z */ },
  { "second 30, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, X, X, 30, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1710513990.0 /* 2024-03-15 14:46:30Z */ },
  { "month 2 day 10, next backwards, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, 2, 10, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime|NSCalendarSearchBackwards,
    1707541200.0 /* 2024-02-10 05:00:00Z */ },
  { "hour 9 weekday 6, next backwards, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, 9, X, X, X, 6, X, X, X, X, X },
    NSCalendarMatchNextTime|NSCalendarSearchBackwards,
    1710507600.0 /* 2024-03-15 13:00:00Z */ },
  { "minute 30 weekday 2, next, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, X, X, X, X, 30, X, X, 2, X, X, X, X, X },
    NSCalendarMatchNextTime,
    1710736200.0 /* 2024-03-18 04:30:00Z */ },
  { "year 2024, next backwards, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, 2024, X, X, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime|NSCalendarSearchBackwards,
    1704085200.0 /* 2024-01-01 05:00:00Z */ },
  { "year 2025, next backwards, after 2024-03-15 14:45:30Z in New_York",
    "America/New_York", 1710513930.0 /* 2024-03-15 14:45:30Z */,
    { X, 2025, X, X, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTime|NSCalendarSearchBackwards,
    NONE },
  { "day 31, previous preserving backwards, after 2024-05-15 12:00:00Z in New_York",
    "America/New_York", 1715774400.0 /* 2024-05-15 12:00:00Z */,
    { X, X, X, 31, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchPreviousTimePreservingSmallerUnits|NSCalendarSearchBackwards,
    1714478400.0 /* 2024-04-30 12:00:00Z */ },
  { "day 31, next preserving backwards, after 2024-05-15 12:00:00Z in New_York",
    "America/New_York", 1715774400.0 /* 2024-05-15 12:00:00Z */,
    { X, X, X, 31, X, X, X, X, X, X, X, X, X, X },
    NSCalendarMatchNextTimePreservingSmallerUnits|NSCalendarSearchBackwards,
    1714564800.0 /* 2024-05-01 12:00:00Z */ },
};

#if __has_feature(blocks)
typedef struct {
  double	date;
  BOOL		exact;
} Found;

/* Collects the first count dates an enumeration finds. */
static BOOL
enumerated(double after, NSDateComponents *comps, NSUInteger options,
  const Found *expected, int count)
{
  __block int	n = 0;
  __block BOOL	ok = YES;

  [cal enumerateDatesStartingAfterDate: D(after)
		    matchingComponents: comps
			       options: options
			    usingBlock: ^(NSDate *date, BOOL exact, BOOL *stop)
    {
      if (n >= count || !is(date, expected[n].date)
	|| exact != expected[n].exact)
	{
	  ok = NO;
	}
      if (++n >= count)
	{
	  *stop = YES;
	}
    }];
  return ok && n == count;
}
#endif

int main()
{
  START_SET("NSCalendar 10.9 searches")
    NSDate	*d;
    unsigned	i;

    if (!NSCALENDAR_SUPPORTED)
      SKIP("NSCalendar not supported\nThe ICU library was not available when GNUstep-base was built")

    for (i = 0; i < sizeof(searches) / sizeof(searches[0]); i++)
      {
	Search	*s = &searches[i];

	setup([NSString stringWithUTF8String: s->zone]);
	PASS(is([cal nextDateAfterDate: D(s->after)
		    matchingComponents: C(s->fields)
			       options: s->options], s->expected),
	  "-nextDateAfterDate:matchingComponents:options: %s", s->name);
      }

    setup(@"America/New_York");
    {
      NSDateComponents	*c = HMS(X, 9, X, X);

      [c setTimeZone: [NSTimeZone timeZoneWithName: @"UTC"]];
      PASS(is([cal nextDateAfterDate: D(1710513930.0)
		  matchingComponents: c
			     options: NSCalendarMatchNextTime], 1710594000.0),
	"a time zone in the components is not used by the search");
    }
#if __has_feature(blocks)
    {
      Found	next[] = {
	{ 1706677200.0, YES },	/* 2024-01-31 */
	{ 1709269200.0, NO },	/* 2024-03-01, for 31 February */
	{ 1711857600.0, YES },	/* 2024-03-31 */
	{ 1714536000.0, NO },	/* 2024-05-01, for 31 April */
	{ 1717128000.0, YES },	/* 2024-05-31 */
	{ 1719806400.0, NO }	/* 2024-07-01, for 31 June */
      };
      Found	strict[] = {
	{ 1706677200.0, YES },	/* 2024-01-31 */
	{ 1711857600.0, YES },	/* 2024-03-31 */
	{ 1717128000.0, YES },	/* 2024-05-31 */
	{ 1722398400.0, YES }	/* 2024-07-31 */
      };
      Found	previous[] = {
	{ 1706677200.0, YES },	/* 2024-01-31 */
	{ 1709226000.0, NO },	/* 2024-02-29 12:00, the start's time */
	{ 1711857600.0, YES },	/* 2024-03-31 */
	{ 1714492800.0, NO }	/* 2024-04-30 12:00 */
      };
      Found	minutes[] = {
	{ 1710048600.0, YES },	/* 00:30 EST */
	{ 1710052200.0, YES },	/* 01:30 EST */
	{ 1710055800.0, YES },	/* 03:30 EDT: 02:30 was skipped */
	{ 1710059400.0, YES }	/* 04:30 EDT */
      };
      Found	back[] = {
	{ 1710507600.0, YES },	/* 2024-03-15 09:00 */
	{ 1710421200.0, YES },	/* 2024-03-14 09:00 */
	{ 1710334800.0, YES }	/* 2024-03-13 09:00 */
      };
      Found	first[] = {
	{ 1730611800.0, YES },	/* 2024-11-03 01:30 EDT */
	{ 1730701800.0, YES },	/* 2024-11-04 01:30 EST */
	{ 1730788200.0, YES }	/* 2024-11-05 01:30 EST */
      };
      Found	last[] = {
	{ 1730615400.0, YES },	/* 2024-11-03 01:30 EST */
	{ 1730701800.0, YES },
	{ 1730788200.0, YES }
      };

      PASS(enumerated(1705338000.0, HMS(31, X, X, X),
	NSCalendarMatchNextTime, next, 6),
	"enumerating the 31st of each month gives the 1st after a short month");
      PASS(enumerated(1705338000.0, HMS(31, X, X, X),
	NSCalendarMatchStrictly, strict, 4),
	"enumerating the 31st strictly passes over short months");
      PASS(enumerated(1705338000.0, HMS(31, X, X, X),
	NSCalendarMatchPreviousTimePreservingSmallerUnits, previous, 4),
	"enumerating the 31st keeping smaller units gives the last day of a"
	" short month at the starting time of day");
      PASS(enumerated(1710046800.0, HMS(X, X, 30, X),
	NSCalendarMatchNextTime, minutes, 4),
	"enumerating minute 30 across a daylight saving gap");
      PASS(enumerated(1710522000.0, HMS(X, 9, X, X),
	NSCalendarMatchNextTime | NSCalendarSearchBackwards, back, 3),
	"enumerating hour 9 backwards");
      PASS(enumerated(1730563200.0, HMS(X, 1, 30, X),
	NSCalendarMatchNextTime, first, 3),
	"enumerating 01:30 over a repeated hour gives its first instance");
      PASS(enumerated(1730563200.0, HMS(X, 1, 30, X),
	NSCalendarMatchNextTime | NSCalendarMatchLast, last, 3),
	"enumerating 01:30 with NSCalendarMatchLast gives its last instance");
    }
    {
      __block int	calls = 0;
      NSDateComponents	*c = HMS(30, X, X, X);

      [c setMonth: 2];
      [cal enumerateDatesStartingAfterDate: D(1709301600.0)
			matchingComponents: c
				   options: NSCalendarMatchStrictly
			usingBlock: ^(NSDate *date, BOOL exact, BOOL *stop)
	{
	  calls++;
	}];
      PASS(calls == 0,
	"an enumeration of a date which never exists calls nothing");
    }
#endif

    d = D(1710513930.0);	/* Friday 2024-03-15 10:45:30 EDT */
    PASS(is([cal nextDateAfterDate: d matchingUnit: NSCalendarUnitHour
      value: 9 options: NSCalendarMatchNextTime], 1710594000.0),
      "-nextDateAfterDate:matchingUnit:value:options: hour");
    PASS(is([cal nextDateAfterDate: d matchingUnit: NSCalendarUnitDay
      value: 1 options: NSCalendarMatchNextTime], 1711944000.0),
      "-nextDateAfterDate:matchingUnit:value:options: day");
    PASS(is([cal nextDateAfterDate: d matchingUnit: NSCalendarUnitWeekday
      value: 1 options: NSCalendarMatchNextTime], 1710648000.0),
      "-nextDateAfterDate:matchingUnit:value:options: weekday");
    PASS(is([cal nextDateAfterDate: d matchingHour: 9 minute: 30 second: 0
      options: NSCalendarMatchNextTime], 1710595800.0),
      "-nextDateAfterDate:matchingHour:minute:second:options: 09:30:00");
    PASS(is([cal nextDateAfterDate: d matchingHour: 10 minute: 45 second: 30
      options: NSCalendarMatchNextTime], 1710600330.0),
      "-nextDateAfterDate:matchingHour:minute:second:options: the date's own"
      " time is the next day's");
    PASS(is([cal nextDateAfterDate: d matchingHour: X minute: 30 second: X
      options: NSCalendarMatchNextTime], 1710516600.0),
      "-nextDateAfterDate:matchingHour:minute:second:options: minute only");
    PASS(is([cal nextDateAfterDate: d matchingHour: 9 minute: X second: X
      options: NSCalendarMatchNextTime], 1710594000.0),
      "-nextDateAfterDate:matchingHour:minute:second:options: hour only");

    {
      struct { NSCalendarUnit unit; NSInteger value; double date;
	double expected; const char *name; } sets[] = {
	{ NSCalendarUnitHour, 9, 1710513930.0, 1710594000.0,
	  "hour 9 of 10:45:30 is 09:00 the next day" },
	{ NSCalendarUnitHour, 12, 1710513930.0, 1710518400.0,
	  "hour 12 of 10:45:30 is 12:00" },
	{ NSCalendarUnitHour, 10, 1710513930.0, 1710513930.0,
	  "hour 10 of 10:45:30 leaves the date" },
	{ NSCalendarUnitDay, 1, 1710513930.0, 1711944000.0,
	  "day 1 is the next 1st" },
	{ NSCalendarUnitDay, 20, 1710513930.0, 1710907200.0,
	  "day 20 is the 20th of the month" },
	{ NSCalendarUnitDay, 15, 1710513930.0, 1710513930.0,
	  "day 15 of the 15th leaves the date" },
	{ NSCalendarUnitMonth, 1, 1710513930.0, 1735707600.0,
	  "month 1 is next January" },
	{ NSCalendarUnitMonth, 6, 1710513930.0, 1717214400.0,
	  "month 6 is 1 June" },
	{ NSCalendarUnitYear, 2030, 1710513930.0, 1893474000.0,
	  "year 2030 is 1 January 2030" },
	{ NSCalendarUnitYear, 2000, 1710513930.0, NONE,
	  "year 2000 is in the past" },
	{ NSCalendarUnitMinute, 0, 1710513930.0, 1710514800.0,
	  "minute 0 is the next hour" },
	{ NSCalendarUnitSecond, 0, 1710513930.0, 1710513960.0,
	  "second 0 is the next minute" },
	{ NSCalendarUnitWeekday, 2, 1710513930.0, 1710734400.0,
	  "weekday 2 is next Monday" },
	{ NSCalendarUnitWeekday, 6, 1710513930.0, 1710513930.0,
	  "weekday 6 of a Friday leaves the date" },
	{ NSCalendarUnitNanosecond, 500000000, 1710513930.0, 1710513930.5,
	  "nanosecond 500000000 is half a second later" },
	{ NSCalendarUnitMonth, 3, 1710513930.25, 1710513930.25,
	  "month 3 in March keeps a fraction of a second" },
	{ NSCalendarUnitDay, 31, 1713189600.0, 1714536000.0,
	  "day 31 in April is 1 May" },
	{ NSCalendarUnitHour, 25, 1710513930.0, NONE,
	  "hour 25 does not exist" }
      };

      for (i = 0; i < sizeof(sets) / sizeof(sets[0]); i++)
	{
	  PASS(is([cal dateBySettingUnit: sets[i].unit
				   value: sets[i].value
				  ofDate: D(sets[i].date)
				 options: 0], sets[i].expected),
	    "-dateBySettingUnit:value:ofDate:options: %s", sets[i].name);
	}
      PASS(is([cal dateBySettingUnit: NSCalendarUnitDay value: 31
	ofDate: D(1713189600.0)
	options: NSCalendarMatchPreviousTimePreservingSmallerUnits],
	1714485600.0),
	"-dateBySettingUnit:value:ofDate:options: day 31 in April keeping"
	" smaller units is 30 April at the same time");
    }

    PASS(is([cal dateBySettingHour: 9 minute: 0 second: 0 ofDate: d
      options: 0], 1710507600.0),
      "-dateBySettingHour:minute:second:ofDate:options: an earlier time");
    PASS(is([cal dateBySettingHour: 23 minute: 59 second: 59 ofDate: d
      options: 0], 1710561599.0),
      "-dateBySettingHour:minute:second:ofDate:options: a later time");
    PASS(is([cal dateBySettingHour: 10 minute: 45 second: 30 ofDate: d
      options: NSCalendarMatchStrictly], 1710513930.0),
      "-dateBySettingHour:minute:second:ofDate:options: the same time");
    PASS(is([cal dateBySettingHour: 24 minute: 0 second: 0 ofDate: d
      options: 0], NONE),
      "-dateBySettingHour:minute:second:ofDate:options: hour 24");
    PASS(is([cal dateBySettingHour: 9 minute: 60 second: 0 ofDate: d
      options: 0], NONE),
      "-dateBySettingHour:minute:second:ofDate:options: minute 60");
    PASS(is([cal dateBySettingHour: -1 minute: 0 second: 0 ofDate: d
      options: 0], NONE),
      "-dateBySettingHour:minute:second:ofDate:options: hour -1");
    {
      NSUInteger	opts[] = { 0, NSCalendarMatchNextTime,
	NSCalendarMatchNextTimePreservingSmallerUnits,
	NSCalendarMatchPreviousTimePreservingSmallerUnits };

      for (i = 0; i < sizeof(opts) / sizeof(opts[0]); i++)
	{
	  PASS(is([cal dateBySettingHour: 2 minute: 30 second: 0
	    ofDate: D(1710072000.0) options: opts[i]], 1710054000.0),
	    "-dateBySettingHour:minute:second:ofDate:options: 02:30 on a day"
	    " that skips it is 03:00 (options %lx)", (unsigned long)opts[i]);
	  PASS(is([cal dateBySettingHour: 1 minute: 30 second: 0
	    ofDate: D(1730635200.0) options: opts[i]], 1730611800.0),
	    "-dateBySettingHour:minute:second:ofDate:options: 01:30 on a day"
	    " that repeats it is the first (options %lx)",
	    (unsigned long)opts[i]);
	  PASS(is([cal dateBySettingHour: 1 minute: 30 second: 0
	    ofDate: D(1730635200.0) options: opts[i] | NSCalendarMatchLast],
	    1730615400.0),
	    "-dateBySettingHour:minute:second:ofDate:options: 01:30 on a day"
	    " that repeats it is the last with NSCalendarMatchLast (options %lx)",
	    (unsigned long)opts[i]);
	}
      PASS(is([cal dateBySettingHour: 2 minute: 30 second: 0
	ofDate: D(1710072000.0) options: NSCalendarMatchStrictly],
	1710138600.0),
	"-dateBySettingHour:minute:second:ofDate:options: 02:30 strictly on a"
	" day that skips it is the next day's");
    }
    setup(@"America/Sao_Paulo");
    PASS(is([cal dateBySettingHour: 0 minute: 0 second: 0
      ofDate: D(1508079600.0) options: 0], 1508036400.0),
      "-dateBySettingHour:minute:second:ofDate:options: midnight on a day"
      " without one is its first moment");
    PASS(is([cal dateBySettingUnit: NSCalendarUnitHour value: 0
      ofDate: D(1508068800.0) options: 0], 1508119200.0),
      "-dateBySettingUnit:value:ofDate:options: hour 0 after a day without"
      " midnight is the next midnight");

    setup(@"America/New_York");
    {
      NSDateComponents	*c;

      PASS([cal date: d matchesComponents: HMS(15, 10, X, X)],
	"-date:matchesComponents: day and hour");
      PASS(![cal date: d matchesComponents: HMS(15, 11, X, X)],
	"-date:matchesComponents: a different hour");
      PASS([cal date: d matchesComponents: HMS(X, X, X, X)],
	"-date:matchesComponents: no components");
      c = HMS(X, X, X, X);
      [c setWeekday: 6];
      [c setWeekdayOrdinal: 3];
      PASS([cal date: d matchesComponents: c],
	"-date:matchesComponents: the third Friday");
      [c setWeekdayOrdinal: 2];
      PASS(![cal date: d matchesComponents: c],
	"-date:matchesComponents: not the second Friday");
      c = HMS(X, X, X, X);
      [c setNanosecond: 0];
      PASS([cal date: d matchesComponents: c],
	"-date:matchesComponents: nanosecond 0");
      c = HMS(X, X, X, X);
      [c setQuarter: 1];
      PASS([cal date: d matchesComponents: c],
	"-date:matchesComponents: quarter");
      c = HMS(X, 14, X, X);
      [c setTimeZone: [NSTimeZone timeZoneWithName: @"UTC"]];
      PASS(![cal date: d matchesComponents: c],
	"-date:matchesComponents: ignores the components' time zone");
      c = HMS(X, X, X, X);
      [c setWeekOfYear: 11];
      [c setYearForWeekOfYear: 2024];
      PASS([cal date: d matchesComponents: c],
	"-date:matchesComponents: week of year");
    }
    RELEASE(cal);
  END_SET("NSCalendar 10.9 searches")
  return 0;
}
