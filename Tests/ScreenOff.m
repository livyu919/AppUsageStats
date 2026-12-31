#define AUS_OFFLINE_TEST 1
#define APELIN_PACKAGE_ID "com.test.appusagestats.offline"
#define APELIN_BUILD_ID "offline"
#define AUSStatsPath @"./screen-off.plist"
#import "../Sources/Tweak.m"
#include <assert.h>
#include <stdio.h>

static NSDictionary *at(UIDeviceBatteryState power, double seconds, BOOL off) {
    mach_timebase_info_data_t scale;
    mach_timebase_info(&scale);
    uint64_t tick = llround(seconds * NSEC_PER_SEC * scale.denom / scale.numer);
    sampleDisplayAt(power, tick, off);
    dispatch_sync(writer, ^{});
    return store[@"__screenOff"];
}
static void expect(NSDictionary *row, double seconds) {
    if (!row[@"cycle"] || fabs([row[@"seconds"] doubleValue] - seconds) >= .00001)
        fprintf(stderr, "expected %.3fs, got %s\n", seconds, row.description.UTF8String ?: "nil");
    assert(row[@"cycle"] && fabs([row[@"seconds"] doubleValue] - seconds) < .00001);
}
int main(void) { @autoreleasepool {
    writer = dispatch_queue_create("aus.screen-off.test", DISPATCH_QUEUE_SERIAL);
    logger = os_log_create("com.test.appusagestats.offline", "test");
    enabled = displayRegistered = YES;
    UIDeviceBatteryState c = UIDeviceBatteryStateCharging, u = UIDeviceBatteryStateUnplugged;
    assert(!at(u, 0, YES)); // Startup detached does not arm a cycle.
    assert(!at(c, 1, YES));
    assert(!at(u, 3, YES));
    assert(!at(c, 12.9, YES)); // 9.9s detach discarded.
    assert(!at(u, 15, NO));
    at(u, 18, YES); at(u, 22, NO);
    NSDictionary *row = at(u, 25, YES); expect(row, 4);
    NSDate *old = row[@"cycle"];
    expect(at(c, 32, YES), 11); // Flush seven seconds up to attachment.
    expect(at(u, 41.9, YES), 11); // Short attachment does not clear.
    row = at(c, 51.9, YES); expect(row, 21); // Exactly 10s detached, first sample at replug.
    assert([old isEqual:row[@"cycle"]]);
    expect(at(UIDeviceBatteryStateFull, 57, YES), 21);
    row = at(c, 61.9, YES); expect(row, 0); // Full and charging share one deadline.
    NSDate *fresh = row[@"cycle"];
    expect(at(c, 150, YES), 0);
    assert([fresh isEqual:store[@"__screenOff"][@"cycle"]]);
    expect(at(u, 151, YES), 0); expect(at(c, 160, YES), 0);
    expect(at(u, 162, YES), 0); expect(at(u, 172, YES), 10);
    expect(at(c, 174, YES), 12);
    expect(at(u, 184, YES), 0); // Exactly 10s attached, first sample at unplug.
    puts("PASS screen-off: charging pause/reset, debounce on both edges, confirmed display intervals");
} return 0; }
