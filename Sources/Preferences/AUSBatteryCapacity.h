#pragma once
#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <mach/mach.h>

static inline double AUSFullCapacity(void) {
    static double capacity;
    static double lastAttempt = -100;
    double now = NSProcessInfo.processInfo.systemUptime;
    if (now - lastAttempt < 60) return capacity;
    lastAttempt = now;
    static void *io;
    if (!io) io = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY);
    if (!io) return 0;
    CFMutableDictionaryRef (*match)(const char *) = dlsym(io, "IOServiceMatching");
    mach_port_t (*find)(mach_port_t, CFDictionaryRef) = dlsym(io, "IOServiceGetMatchingService");
    CFTypeRef (*property)(mach_port_t, CFStringRef, CFAllocatorRef, uint32_t) = dlsym(io, "IORegistryEntryCreateCFProperty");
    kern_return_t (*release)(mach_port_t) = dlsym(io, "IOObjectRelease");
    if (!match || !find || !property || !release) return 0;
    CFMutableDictionaryRef query = match("AppleSmartBattery");
    mach_port_t battery = query ? find(MACH_PORT_NULL, query) : MACH_PORT_NULL;
    if (!battery) return capacity;
    for (NSString *key in @[@"AppleRawMaxCapacity", @"NominalChargeCapacity"]) {
        id value = CFBridgingRelease(property(battery, (__bridge CFStringRef)key, NULL, 0));
        if ([value isKindOfClass:NSNumber.class] && [value doubleValue] > 100) {
            capacity = [value doubleValue];
            break;
        }
    }
    release(battery);
    return capacity;
}
