#pragma once
// Main queue. Keep one low-water mark for each uninterrupted app/mode interval.
static NSMutableDictionary *dropBases;
static void sampleBatteryDrops(NSString *frontID, NSDictionary *pids, NSDate *now, double tick, float level) {
    static NSDate *last;
    static double lastTick;
    if (!(level > .20f && level <= 1.f)) { dropBases = nil; last = nil; return; }
    double span = tick - lastTick;
    if (!last || span < 0 || span > 5 || fabs([now timeIntervalSinceDate:last] - span) >= 1 || ![NSCalendar.currentCalendar isDate:now inSameDayAsDate:last]) dropBases = nil;
    last = now; lastTick = tick;
    if (!dropBases) dropBases = [NSMutableDictionary new];
    NSMutableDictionary *apps = [pids mutableCopy];
    if (frontID && !apps[frontID]) apps[frontID] = @0;
    // Drop all background baselines during overlap; never backfill that interval.
    if (apps.count > (frontID ? 2u : 1u)) {
        NSNumber *frontPID = frontID ? apps[frontID] : nil;
        [apps removeAllObjects];
        if (frontPID) apps[frontID] = frontPID;
    }
    for (NSString *bid in dropBases.allKeys) if (!apps[bid]) [dropBases removeObjectForKey:bid];
    NSInteger percent = lroundf(level * 100);
    NSMutableDictionary *updates = [NSMutableDictionary new];
    for (NSString *bid in apps) {
        BOOL bg = ![bid isEqual:frontID];
        NSDictionary *base = dropBases[bid];
        if (!base || [base[@"bg"] boolValue] != bg || ![base[@"pid"] isEqual:apps[bid]]) {
            dropBases[bid] = @{@"pid":apps[bid], @"bg":@(bg), @"low":@(percent), @"recorded":@NO};
            continue;
        }
        NSInteger low = [base[@"low"] integerValue];
        NSInteger drop = MAX(0, low - percent);
        if (span <= 0 || drop <= 0) continue;
        updates[bid] = @[@(bg), @(drop)];
        dropBases[bid] = @{@"pid":apps[bid], @"bg":@(bg), @"low":@(MIN(low,percent)), @"recorded":@YES};
    }
    if (!updates.count) return;
    dispatch_async(writer, ^{
        if (!loadSessionStore()) return;
        NSArray *keys = AUSPeriodKeys(now);
        prepareHistory(store, keys);
        NSMutableDictionary *history = [store[AUSHistoryKey] mutableCopy];
        for (NSString *bid in updates) {
            BOOL bg = [updates[bid][0] boolValue];
            addMetric(history, keys[0], bid, bg ? @"bgDropSamples" : @"batteryDropSamples", 1);
            addMetric(history, keys[0], bid, bg ? @"bgDropPoints" : @"batteryDropPoints", [updates[bid][1] doubleValue]);
        }
        store[AUSHistoryKey] = history;
        if (![store writeToFile:AUSStatsPath atomically:YES]) os_log_error(logger,"Cannot save observed battery drop");
    });
}
