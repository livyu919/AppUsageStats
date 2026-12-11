#import "../Sources/AUSUnplugDay.h"
#include <assert.h>
int main(void) { @autoreleasepool {
    NSCalendar *calendar = AUSCalendar();
    NSDate *midnight = [calendar startOfDayForDate:NSDate.date];
    NSDate *start = [midnight dateByAddingTimeInterval:-120.375];
    NSDate *six = [calendar dateBySettingHour:6 minute:0 second:0 ofDate:midnight options:0];
    NSDictionary *row = @{@"start":start, @"seconds":@60};
    row = AUSAccumulateUnplug(row, start, [midnight dateByAddingTimeInterval:-5], [midnight dateByAddingTimeInterval:5], .75f);
    assert([row[@"seconds"] doubleValue] == 70);
    assert([row writeToFile:@"saved.plist" atomically:YES]);
    row = [NSDictionary dictionaryWithContentsOfFile:@"saved.plist"];
    NSDate *restoredStart = [start dateByAddingTimeInterval:0.001];
    row = AUSAccumulateUnplug(row, restoredStart, [midnight dateByAddingTimeInterval:5], [midnight dateByAddingTimeInterval:11], .50f);
    assert([row[@"seconds"] doubleValue] == 76);
    assert(fabs([row[@"batteryLevel"] doubleValue] - .75) < .001);
    assert(AUSUnplugSeconds(row, AUSUnplugBoundary([six dateByAddingTimeInterval:-1])) == 76);
    assert(AUSUnplugSeconds(row, AUSUnplugBoundary(six)) == 0);
    row = AUSAccumulateUnplug(row, start, [six dateByAddingTimeInterval:-5], [six dateByAddingTimeInterval:9], .40f);
    assert([row[@"seconds"] doubleValue] == 9);
    NSDate *next = [six dateByAddingTimeInterval:100];
    row = AUSAccumulateUnplug(nil, next, next, next, .80f);
    assert([row[@"seconds"] doubleValue] == 0);
    puts("PASS midnight, restore, six am and new unplug");
} return 0; }
