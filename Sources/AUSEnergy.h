#pragma once
// Main queue. A baseline never crosses an app, day, power or sampling gap.
static void sampleBatteryDrop(NSString *app, NSDate *now, double tick, float level) {
    static NSString *owner;
    static NSDate *last;
    static double lastTick;
    static NSInteger lowest;
    static BOOL recorded;
    if (!app || !(level > 0.20f && level <= 1.0f)) { owner = nil; return; }
    NSInteger percent = lroundf(level * 100);
    double span = tick - lastTick;
    BOOL continuous = [owner isEqual:app] && span >= 0 && span <= 5 &&
        fabs([now timeIntervalSinceDate:last] - span) < 1 &&
        [NSCalendar.currentCalendar isDate:now inSameDayAsDate:last];
    owner = app; last = now; lastTick = tick;
    if (!continuous) { lowest = percent; recorded = NO; return; }
    if (span <= 0) return;
    NSInteger drop = MAX(0, lowest - percent);
    if (recorded && !drop) return;
    lowest = MIN(lowest, percent);
    recorded = YES;
    dispatch_async(writer, ^{
        if (!loadSessionStore()) return;
        NSArray *keys = AUSPeriodKeys(now);
        prepareHistory(store, keys);
        NSMutableDictionary *history = [store[AUSHistoryKey] mutableCopy];
        addMetric(history, keys[0], app, @"batteryDropSamples", 1);
        addMetric(history, keys[0], app, @"batteryDropPoints", drop);
        store[AUSHistoryKey] = history;
        if (![store writeToFile:AUSStatsPath atomically:YES]) os_log_error(logger,"Cannot save observed battery drop");
    });
}
