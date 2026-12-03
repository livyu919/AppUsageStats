#pragma once
#import "AUSShared.h"

static inline double AUSUnplugSeconds(NSDictionary *record, NSString *day) {
    NSString *savedDay = record[@"day"];
    NSDate *start = record[@"start"];
    if (!savedDay && [start isKindOfClass:NSDate.class]) savedDay = AUSPeriodKeys(start).firstObject;
    return [day isEqual:savedDay] ? [record[@"seconds"] doubleValue] : 0;
}

static inline NSDictionary *AUSAccumulateUnplug(NSDictionary *prior, NSDate *identifier, NSDate *from, NSDate *to) {
    NSString *day = AUSPeriodKeys(to).firstObject;
    NSDate *midnight = [AUSCalendar() startOfDayForDate:to];
    double increment = MAX(0, [to timeIntervalSinceDate:[from laterDate:midnight]]);
    return @{@"start":identifier, @"day":day, @"seconds":@(AUSUnplugSeconds(prior, day) + increment)};
}
