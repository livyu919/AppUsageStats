#pragma once
#import <Foundation/Foundation.h>
#define AUSStatsPath @"/var/mobile/Library/Preferences/com.appusage.stats.plist"
static inline NSCalendar *AUSCalendar(void) {
    NSCalendar *c = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    c.timeZone = NSTimeZone.localTimeZone;
    c.firstWeekday = 2;
    c.minimumDaysInFirstWeek = 4;
    return c;
}
static inline NSArray<NSString *> *AUSPeriodKeys(NSDate *date) {
    NSCalendar *c = AUSCalendar();
    NSDateComponents *d = [c components:NSCalendarUnitYear|NSCalendarUnitMonth|NSCalendarUnitDay|NSCalendarUnitYearForWeekOfYear|NSCalendarUnitWeekOfYear fromDate:date];
    return @[[NSString stringWithFormat:@"%04ld-%02ld-%02ld",(long)d.year,(long)d.month,(long)d.day], [NSString stringWithFormat:@"%04ld-W%02ld",(long)d.yearForWeekOfYear,(long)d.weekOfYear], [NSString stringWithFormat:@"%04ld-%02ld",(long)d.year,(long)d.month]];
}
