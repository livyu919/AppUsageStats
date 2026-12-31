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
    if (fabs([store[@"__unplugSession"][@"seconds"] doubleValue] - lit) >= .00001)
        fprintf(stderr, "t %.2f: expected %.2f got %.2f\n", t, lit, [store[@"__unplugSession"][@"seconds"] doubleValue]);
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
    at(c, 27, YES, 8, 4);
    reload();
    at(UIDeviceBatteryStateFull, 32, NO, 8, 4);
    at(u, 36.9, NO, 8, 4); // 9.9s: retain
    at(u, 40.9, YES, 8, 4);
    reload();
    at(u, 40.9, YES, 8, 4);
    at(u, 46.9, NO, 12, 10);
    at(c, 48.9, NO, 14, 10);
    at(u, 56, YES, 14, 10); // second short charge
    at(c, 58, NO, 14, 10); // discard short detach
    at(u, 66, NO, 14, 10);
    at(u, 76, YES, 24, 10);
    reload();
    at(u, 100, YES, 24, 10);
    at(u, 103, NO, 24, 13);
    at(c, 105, NO, 26, 13);
    reload();
    at(c, 114.9, NO, 26, 13);
    at(u, 115, NO, 0, 0); // first deadline sample is detach
    at(u, 125, YES, 10, 0);
    at(c, 126, NO, 10, 1); // settle last second of darkness
    at(c, 135.9, YES, 10, 1);
    at(UIDeviceBatteryStateFull, 136, NO, 0, 0);
    reload();
    at(c, 150, NO, 0, 0);
    at(u, 151, NO, 0, 0);
    at(u, 155, YES, 0, 0);
    at(c, 161, NO, 4, 6);
    reload();
    at(u, 172, NO, 0, 0); // long attachment without intermediate samples
    at(u, 182, YES, 10, 0);
    assert(fabs([store[@"__unplugSession"][@"batteryLevel"] doubleValue] - .12) < .00001);
    puts("PASS charge timing: low battery, exact deadline, brief connections, repeated cycles, persistence");
} return 0; }
