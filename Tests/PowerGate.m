#import "../Sources/AUSPowerGate.h"
#include <assert.h>
#include <stdio.h>
int main(void) {
    AUSPowerPhase phase = AUSWaiting;
    assert(AUSNextPowerPhase(phase, UIDeviceBatteryStateUnplugged, .80f) == AUSWaiting);
    phase = AUSNextPowerPhase(phase, UIDeviceBatteryStateCharging, .30f);
    assert(phase == AUSPlugged);
    phase = AUSNextPowerPhase(phase, UIDeviceBatteryStateUnplugged, .30f);
    assert(phase == AUSCounting);
    assert(AUSNextPowerPhase(phase, UIDeviceBatteryStateUnplugged, .20f) == AUSCounting);
    phase = AUSNextPowerPhase(phase, UIDeviceBatteryStateFull, 1);
    assert(phase == AUSPlugged);
    phase = AUSNextPowerPhase(phase, UIDeviceBatteryStateUnplugged, .29f);
    assert(phase == AUSRejected);
    assert(AUSNextPowerPhase(phase, UIDeviceBatteryStateUnplugged, .31f) == AUSRejected);
    puts("PASS power transitions");
}
