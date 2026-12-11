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

// Starting a new session is explicit: the disconnect handler passes nil.
// A restored CFPreferences date can retain fractions lost in the stats plist.
static inline NSDictionary *AUSAccumulateUnplug(NSDictionary *prior, NSDate *identifier, NSDate *from, NSDate *to, float batteryLevel) {
    NSDate *boundary = AUSUnplugBoundary(to);
    double increment = MAX(0, [to timeIntervalSinceDate:[from laterDate:boundary]]);
    double saved = AUSUnplugSeconds(prior, boundary);
    NSMutableDictionary *record = prior ? [prior mutableCopy] : [NSMutableDictionary dictionary];
    record[@"start"] = identifier;
    record[@"periodStart"] = boundary;
    record[@"seconds"] = @(saved + increment);
    if (!prior || ![prior[@"start"] isEqual:identifier]) record[@"batteryLevel"] = @(batteryLevel);
    return record;
}
