#define AUS_OFFLINE_TEST 1
#define APELIN_PACKAGE_ID "com.test.appusagestats.offline"
#define APELIN_BUILD_ID "offline"
#define AUSStatsPath @"./display-usage.plist"
#import "../Sources/Tweak.m"
#include <assert.h>
#include <stdio.h>

int main(void) { @autoreleasepool {
    writer = dispatch_queue_create("aus.display-usage.test", DISPATCH_QUEUE_SERIAL);
    logger = os_log_create("com.test.appusagestats.offline", "test");
    usageDisplaySample = nil; usageDisplayOff = YES; store = [NSMutableDictionary new];
    NSCalendar *calendar = AUSCalendar();
    NSDateComponents *parts = [NSDateComponents new];
    parts.year = 2026; parts.month = 12; parts.day = 31; parts.hour = 23; parts.minute = 59; parts.second = 58;
    NSDate *base = [calendar dateFromComponents:parts]; // local time immediately before midnight
    recordDisplayUsageAt(base, NO);
    recordDisplayUsageAt([base dateByAddingTimeInterval:2], NO); // split across midnight
    dispatch_sync(writer, ^{});
    NSDictionary *history = store[@"__appHistory"];
    assert([history[@"days"][@"2026-12-31"][@"display"] doubleValue] == 2);
    recordDisplayUsageAt([base dateByAddingTimeInterval:4], YES);
    dispatch_sync(writer, ^{});
    history = store[@"__appHistory"];
    assert([history[@"days"][@"2027-01-01"][@"display"] doubleValue] == 2);
    recordDisplayUsageAt([base dateByAddingTimeInterval:20], NO); // long gap is not backfilled
    dispatch_sync(writer, ^{});
    history = store[@"__appHistory"];
    assert([history[@"days"][@"2027-01-01"][@"display"] doubleValue] == 2);
    recordDisplayUsageAt([base dateByAddingTimeInterval:22], NO); // previous interval was off
    dispatch_sync(writer, ^{});
    assert([store[@"__appHistory"][@"days"][@"2027-01-01"][@"display"] doubleValue] == 4);
    sessionStart = [base dateByAddingTimeInterval:22];
    sessionIntervalStart = [sessionStart dateByAddingTimeInterval:10];
    store[@"__unplugSession"] = AUSBeginUnplug(sessionStart, .8f, nil);
    enabled = displayRegistered = YES;
    mach_timebase_info_data_t scale;
    mach_timebase_info(&scale);
    void (^edge)(int, BOOL, double, double) = ^(int t, BOOL off, double use, double sleep) {
        uint64_t tick = llround((double)t * NSEC_PER_SEC * scale.denom / scale.numer);
        processDisplaySample([base dateByAddingTimeInterval:t], t < 22 ? UIDeviceBatteryStateCharging : UIDeviceBatteryStateUnplugged, tick, off);
        dispatch_sync(writer, ^{});
        assert([store[@"__unplugSession"][@"seconds"] doubleValue] == use);
        assert(fabs([store[@"__screenOff"][@"seconds"] doubleValue] - sleep) < .00001);
    };
    usageDisplaySample = nil;
    edge(10, NO, 0, 0);
    edge(22, NO, 0, 0);
    edge(26, NO, 0, 0);
    edge(30, NO, 0, 0);
    edge(34, YES, 2, 0); // gate opened at 32
    edge(36, YES, 2, 0); // short off intervals buffer until wake
    edge(38, NO, 2, 4);
    edge(40, NO, 4, 4);
    recordDetail(@"test.app", [base dateByAddingTimeInterval:38], [base dateByAddingTimeInterval:40], AUSForeground, NO, nil, nil);
    dispatch_sync(writer, ^{});
    assert([store[@"__unplugSession"][@"seconds"] doubleValue] == 4);
    assert(fabs([store[@"__screenOff"][@"seconds"] doubleValue] - 4) < .00001);
    resetPluggedSession();
    dispatch_sync(writer, ^{});
    assert([store[@"__unplugSession"][@"seconds"] doubleValue] == 0);
    sessionStart = sessionIntervalStart = nil;
    recordDisplayUsageAt([base dateByAddingTimeInterval:42], NO);
    dispatch_sync(writer, ^{});
    assert([store[@"__unplugSession"][@"seconds"] doubleValue] == 0);
    assert([store[@"__appHistory"][@"days"][@"2027-01-01"][@"display"] doubleValue] == 20);
    puts("PASS display usage: dates, off exclusion, gaps, unplug deadline, no duplicate app time and charging reset");
} return 0; }
