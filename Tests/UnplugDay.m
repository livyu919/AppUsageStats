#import "../Sources/AUSUnplugDay.h"
#include <assert.h>
int main(void) { @autoreleasepool {
    NSDate *midnight = [AUSCalendar() startOfDayForDate:NSDate.date];
    NSDate *first = [midnight dateByAddingTimeInterval:-120];
    NSDate *second = [midnight dateByAddingTimeInterval:-30];
    NSDictionary *old = @{@"start":first, @"seconds":@60};
    NSDictionary *row = AUSAccumulateUnplug(old, second, second, second);
    assert([row[@"seconds"] doubleValue] == 60);
    assert([row writeToFile:@"saved.plist" atomically:YES]);
    row = [NSDictionary dictionaryWithContentsOfFile:@"saved.plist"];
    row = AUSAccumulateUnplug(row, second, second, [second dateByAddingTimeInterval:15]);
    assert([row[@"seconds"] doubleValue] == 75);
    assert(AUSUnplugSeconds(row, AUSPeriodKeys(midnight).firstObject) == 0);
    row = AUSAccumulateUnplug(row, second, [midnight dateByAddingTimeInterval:-5], [midnight dateByAddingTimeInterval:9]);
    assert([row[@"seconds"] doubleValue] == 9);
    puts("PASS same-day restore and midnight");
} return 0; }
