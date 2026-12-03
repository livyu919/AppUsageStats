#pragma once
#import "AUSShared.h"

static inline NSDate *AUSUnplugBoundary(NSDate *date) {
    NSCalendar *calendar = AUSCalendar();
    NSDate *day = [calendar startOfDayForDate:date];
    if ([calendar component:NSCalendarUnitHour fromDate:date] < 6)
        day = [calendar dateByAddingUnit:NSCalendarUnitDay value:-1 toDate:day options:0];
    return [calendar dateBySettingHour:6 minute:0 second:0 ofDate:day options:0];
}

static inline double AUSUnplugSeconds(NSDictionary *record, NSDate *boundary) {
    NSDate *saved = record[@"periodStart"];
    if (saved) return [saved isEqual:boundary] ? [record[@"seconds"] doubleValue] : 0;
    NSDate *start = record[@"start"];
    NSString *day = record[@"day"];
    BOOL current = day ? [day isEqual:AUSPeriodKeys(boundary).firstObject] : ([start isKindOfClass:NSDate.class] && [AUSUnplugBoundary(start) isEqual:boundary]);
    return current ? [record[@"seconds"] doubleValue] : 0;
}

static inline NSDictionary *AUSAccumulateUnplug(NSDictionary *prior, NSDate *identifier, NSDate *from, NSDate *to) {
    NSDate *boundary = AUSUnplugBoundary(to);
    double increment = MAX(0, [to timeIntervalSinceDate:[from laterDate:boundary]]);
    double saved = [identifier isEqual:prior[@"start"]] ? AUSUnplugSeconds(prior, boundary) : 0;
    return @{@"start":identifier, @"periodStart":boundary, @"seconds":@(saved + increment)};
}
