#define AUS_OFFLINE_TEST 1
#define APELIN_PACKAGE_ID "com.test.appusagestats.offline"
#define APELIN_BUILD_ID "offline"
#define AUSStatsPath @"./screen-off.plist"
#import "../Sources/Tweak.m"
#include <assert.h>
#include <stdio.h>

static uint64_t second = NSEC_PER_SEC;
static void samplePower(UIDeviceBatteryState power, double seconds, BOOL displayOff) {
    sampleDisplayAt(power, (uint64_t)(seconds * second), displayOff);
}

int main(void) { @autoreleasepool {
    writer = dispatch_queue_create("aus.screen-off.test", DISPATCH_QUEUE_SERIAL);
    logger = os_log_create("com.test.appusagestats.offline", "test");
    enabled = YES;
    displayRegistered = YES;
    samplePower(UIDeviceBatteryStateCharging, 0, NO);
    samplePower(UIDeviceBatteryStateUnplugged, 0, YES);
    samplePower(UIDeviceBatteryStateUnplugged, 9.9, YES);
    dispatch_sync(writer, ^{});
    assert(!store[@"__screenOff"]); // Ignore a brief reconnect.
    samplePower(UIDeviceBatteryStateCharging, 9.9, NO);
    samplePower(UIDeviceBatteryStateUnplugged, 20, YES);
    samplePower(UIDeviceBatteryStateUnplugged, 30, YES);
    samplePower(UIDeviceBatteryStateUnplugged, 45, YES);
    dispatch_sync(writer, ^{});
    NSDictionary *row = store[@"__screenOff"];
    assert(row && [row[@"seconds"] doubleValue] == 625);
    samplePower(UIDeviceBatteryStateCharging, 50, NO);
    samplePower(UIDeviceBatteryStateUnplugged, 60, YES);
    samplePower(UIDeviceBatteryStateUnplugged, 70, YES);
    samplePower(UIDeviceBatteryStateUnplugged, 73, NO);
    dispatch_sync(writer, ^{});
    row = store[@"__screenOff"];
    assert([row[@"seconds"] doubleValue] == 125); // Confirmed cycle resets, then accumulates its visible interval.
    puts("PASS screen-off starts at any battery level, ignores brief reconnect, resets per confirmed unplug");
} return 0; }
