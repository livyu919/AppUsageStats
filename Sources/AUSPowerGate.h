#pragma once
#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, AUSPowerPhase) { AUSWaiting, AUSPlugged, AUSRejected, AUSCounting };
static inline AUSPowerPhase AUSNextPowerPhase(AUSPowerPhase phase, UIDeviceBatteryState state, float level) {
    if (state == UIDeviceBatteryStateCharging || state == UIDeviceBatteryStateFull) return AUSPlugged;
    if (state != UIDeviceBatteryStateUnplugged || phase != AUSPlugged) return phase;
    if (!(level >= 0 && level <= 1)) return phase;
    return level >= 0.30f ? AUSCounting : AUSRejected;
}
