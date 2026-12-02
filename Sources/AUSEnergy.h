#pragma once
// A baseline belongs to one uninterrupted foreground instance and local day.
static BOOL readEnergy(int pid, uint64_t *value) {
    typedef int (*Reader)(int, int, rusage_info_t *);
    static Reader reader;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ reader = (Reader)dlsym(RTLD_DEFAULT, "proc_pid_rusage"); });
    struct rusage_info_v6 usage = {0};
    if (!reader || pid <= 0 || reader(pid, RUSAGE_INFO_V6, (rusage_info_t *)&usage) || !usage.ri_energy_nj) return NO;
    *value = usage.ri_energy_nj;
    return YES;
}
static void sampleEnergy(NSString *bid, NSDate *now, double tick, BOOL finish) {
    static NSString *owner;
    static int prevPID;
    static uint64_t base;
    static NSDate *began, *last;
    static double prevTick;
    int pid = bid ? applicationPID(bid) : 0;
    uint64_t reading = 0;
    if (!readEnergy(pid, &reading)) { owner = nil; return; }
    BOOL same = [owner isEqual:bid] && pid == prevPID && reading >= base && tick >= prevTick && tick-prevTick <= 5 && fabs([now timeIntervalSinceDate:last]-(tick-prevTick)) < 1 && [NSCalendar.currentCalendar isDate:now inSameDayAsDate:began];
    if (!same) { began = now; base = reading; }
    double span = [now timeIntervalSinceDate:began];
    if (same && span > 0 && (span >= 15 || finish)) {
        double joules = (reading - base) / 1e9;
        dispatch_async(writer, ^{
            if (!store) return;
            NSArray *keys = AUSPeriodKeys(now);
            prepareHistory(store, keys);
            NSMutableDictionary *history = [store[AUSHistoryKey] mutableCopy];
            addMetric(history, keys[0], bid, @"energyJ", joules);
            addMetric(history, keys[0], bid, @"energySeconds", span);
            store[AUSHistoryKey] = history;
            if (![store writeToFile:AUSStatsPath atomically:YES]) os_log_error(logger,"Cannot save energy history");
        });
        began = now; base = reading;
    }
    owner = bid; prevPID = pid; last = now; prevTick = tick;
}
