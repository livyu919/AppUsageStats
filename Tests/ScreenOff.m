#define AUS_OFFLINE_TEST 1
#define APELIN_PACKAGE_ID "com.test.appusagestats.offline"
#define APELIN_BUILD_ID "offline"
#define AUSStatsPath @"./screen-off.plist"
#import "../Sources/Tweak.m"
#include <assert.h>
#include <stdio.h>

static void at(UIDeviceBatteryState power, double t, BOOL off, double lit, double dark) {
    mach_timebase_info_data_t scale;
    mach_timebase_info(&scale);
    uint64_t tick = llround(t * NSEC_PER_SEC * scale.denom / scale.numer);
    sampleCycle([NSDate dateWithTimeIntervalSinceReferenceDate:t], power, .12f, tick, YES, off);
    dispatch_sync(writer, ^{});
    assert(fabs([store[@"__unplugSession"][@"seconds"] doubleValue] - lit) < .00001);
    assert(fabs([store[@"__screenOff"][@"seconds"] doubleValue] - dark) < .00001);
}
static void reload(void) {
    store = nil;
    assert(loadSessionStore());
    restoreCycle(store[@"__screenOff"], store[@"__unplugSession"]);
}
int main(void) { @autoreleasepool {
    writer = dispatch_queue_create("aus.screen-off.test", DISPATCH_QUEUE_SERIAL);
    logger = os_log_create("com.test.appusagestats.offline", "test");
    enabled = displayRegistered = YES;
    UIDeviceBatteryState c = UIDeviceBatteryStateCharging, u = UIDeviceBatteryStateUnplugged;
    at(u, 0, YES, 0, 0);
    at(c, 1, YES, 0, 0);
    at(u, 3, NO, 0, 0);
    at(u, 7, YES, 0, 0);
    at(c, 12.9, YES, 0, 0); // discard both buffers at 9.9s
    assert(!store[@"__unplugSession"]);
    at(u, 15, NO, 0, 0);
    at(u, 18, YES, 0, 0);
    at(u, 22, NO, 0, 0);
    at(u, 25, NO, 6, 4);
    at(c, 27, YES, 0, 0);
    assert(store[@"__unplugSession"][@"batteryLevel"]);
    assert([[[NSDictionary dictionaryWithContentsOfFile:AUSStatsPath] objectForKey:@"__unplugSession"][@"seconds"] doubleValue] == 0);
    store[@"__unplugSession"][@"seconds"] = @77; // simulate attached 1.3.1 record
    assert([store writeToFile:AUSStatsPath atomically:YES]);
    reload();
    at(UIDeviceBatteryStateFull, 28, NO, 0, 0);
    at(u, 29, YES, 0, 0);
    at(u, 39, NO, 0, 10);
    at(u, 42, YES, 3, 10);
    reload();
    at(u, 100, YES, 3, 10); // same unplug, no recovery gap
    at(u, 103, NO, 3, 13);
    at(c, 105, NO, 0, 0);
    reload();
    at(c, 86400, NO, 0, 0);
    at(u, 86401, NO, 0, 0);
    at(c, 86411, NO, 0, 0); // attachment wins at deadline
    at(u, 86412, NO, 0, 0);
    at(c, 86415, NO, 0, 0);
    reload();
    at(u, 86416, NO, 0, 0);
    at(u, 86426, YES, 10, 0);
    assert(fabs([store[@"__unplugSession"][@"batteryLevel"] doubleValue] - .12) < .00001);
    puts("PASS charge timing: low battery, exact deadline, brief connections, repeated cycles, persistence");
} return 0; }
