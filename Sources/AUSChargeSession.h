#pragma once
#import <UIKit/UIKit.h>

static NSString * const AUSChargeStartLevelKey = @"chargeStartBatteryLevel";

// Keep the first sample of an observed attachment, even if it was invalid.
// Unknown power states do not create a boundary. The detach time is monotonic.
static inline NSDictionary *AUSObserveCharge(NSDictionary *prior, UIDeviceBatteryState state, float level, double tick) {
    NSNumber *unplugTick = prior[@"unplugTick"];
    if (state == UIDeviceBatteryStateUnplugged && !unplugTick) {
        NSMutableDictionary *next = prior ? [prior mutableCopy] : [NSMutableDictionary dictionary];
        next[@"unplugTick"] = @(tick);
        return next;
    }
    if (state != UIDeviceBatteryStateCharging && state != UIDeviceBatteryStateFull) return prior;
    if (!prior) return @{@"attached": @YES}; // Already connected when monitoring began.
    if (!unplugTick) return prior;

    double gap = tick - unplugTick.doubleValue;
    if ([prior[@"attached"] boolValue] && gap >= 0 && gap < 10.0) {
        NSMutableDictionary *next = [prior mutableCopy];
        [next removeObjectForKey:@"unplugTick"];
        return next;
    }
    if (level >= 0 && level <= 1) return @{@"attached": @YES, AUSChargeStartLevelKey: @(level)};
    return @{@"attached": @YES};
}

static inline NSString *AUSBatteryPercentage(id value) {
    if (![value isKindOfClass:NSNumber.class]) return @"—";
    double level = [value doubleValue];
    return (level >= 0 && level <= 1) ? [NSString stringWithFormat:@"%.0f%%", level * 100.0] : @"—";
}
