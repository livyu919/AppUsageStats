#import "../Sources/AUSUnplugDay.h"
#include <assert.h>
#include <stdio.h>

int main(void) { @autoreleasepool {
    NSDictionary *charge = AUSObserveCharge(nil, UIDeviceBatteryStateUnplugged, .22f, 0);
    charge = AUSObserveCharge(charge, UIDeviceBatteryStateCharging, .23f, 2);
    charge = AUSObserveCharge(charge, UIDeviceBatteryStateCharging, .60f, 120);
    charge = AUSObserveCharge(charge, UIDeviceBatteryStateFull, 1, 300);
    charge = AUSObserveCharge(charge, UIDeviceBatteryStateUnplugged, .91f, 310);
    charge = AUSObserveCharge(charge, UIDeviceBatteryStateUnknown, -1, 311);
    charge = AUSObserveCharge(charge, UIDeviceBatteryStateUnplugged, .89f, 312);
    charge = AUSObserveCharge(charge, UIDeviceBatteryStateCharging, .88f, 319.9);
    assert([AUSBatteryPercentage(charge[AUSChargeStartLevelKey]) isEqual:@"23%"]);

    NSDate *start = [AUSUnplugBoundary(NSDate.date) dateByAddingTimeInterval:-5];
    charge = AUSObserveCharge(charge, UIDeviceBatteryStateUnplugged, .92f, 400);
    NSDictionary *row = AUSBeginUnplug(start, .92f, charge[AUSChargeStartLevelKey]);
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:row format:NSPropertyListXMLFormat_v1_0 options:0 error:NULL];
    row = [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL];
    NSDate *restored = [start dateByAddingTimeInterval:.001];
    row = AUSAccumulateUnplug(row, restored, start, [start dateByAddingTimeInterval:16], [row[@"batteryLevel"] floatValue]);
    assert([row[@"seconds"] doubleValue] == 11);
    assert([AUSBatteryPercentage(row[AUSChargeStartLevelKey]) isEqual:@"23%"]);
    assert([AUSBatteryPercentage(row[@"batteryLevel"]) isEqual:@"92%"]);

    // Exactly ten seconds is a new attachment; 0% is a valid measurement.
    charge = AUSObserveCharge(charge, UIDeviceBatteryStateCharging, 0, 410);
    assert([AUSBatteryPercentage(charge[AUSChargeStartLevelKey]) isEqual:@"0%"]);
    charge = AUSObserveCharge(charge, UIDeviceBatteryStateUnplugged, .20f, 430);
    charge = AUSObserveCharge(charge, UIDeviceBatteryStateCharging, -1, 450);
    charge = AUSObserveCharge(charge, UIDeviceBatteryStateCharging, .37f, 452);
    charge = AUSObserveCharge(charge, UIDeviceBatteryStateUnplugged, .38f, 454);
    charge = AUSObserveCharge(charge, UIDeviceBatteryStateCharging, .38f, 456);
    assert(!charge[AUSChargeStartLevelKey]);
    assert(!AUSObserveCharge(nil, UIDeviceBatteryStateFull, 1, 500)[AUSChargeStartLevelKey]);
    NSDictionary *legacy = @{ @"start": start, @"seconds": @12, @"batteryLevel": @.76 };
    legacy = AUSAccumulateUnplug(legacy, start, start, start, .76f);
    assert([AUSBatteryPercentage(legacy[AUSChargeStartLevelKey]) isEqual:@"—"]);
    assert([AUSBatteryPercentage(legacy[@"batteryLevel"]) isEqual:@"76%"]);
    assert([AUSBatteryPercentage(@(NAN)) isEqual:@"—"]);
    assert(!AUSBeginUnplug(start, .38f, charge[AUSChargeStartLevelKey])[AUSChargeStartLevelKey]);
    puts("PASS charge samples, replug, persistence, legacy and display");
} return 0; }
