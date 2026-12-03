#pragma once
// A baseline belongs to one uninterrupted foreground instance and local day.
static BOOL readEnergy(int pid, uint64_t *value, uint64_t *birth) {
    typedef int (*Reader)(int, int, rusage_info_t *);
    static Reader reader;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ reader = (Reader)dlsym(RTLD_DEFAULT, "proc_pid_rusage"); });
    struct rusage_info_v6 usage = {0};
    if (!reader || pid <= 0 || reader(pid, RUSAGE_INFO_V6, (rusage_info_t *)&usage) || !usage.ri_energy_nj) return NO;
    if (birth) *birth = usage.ri_proc_start_abstime;
    *value = usage.ri_energy_nj;
    return YES;
}
// Keep independent endpoints for resident apps. Commit one history write per batch.
static NSMutableDictionary *bgEnergyBases;
static void sampleBGEnergy(NSString *bid, int pid, BOOL active, NSDate *now, double tick, NSMutableDictionary *batch) {
    if (!bgEnergyBases) bgEnergyBases = [NSMutableDictionary new];
    NSDictionary *base = bgEnergyBases[bid];
    if (!base && !active) return;
    double span = base ? tick - [base[@"tick"] doubleValue] : 0;
    if (base && active && pid == [base[@"pid"] intValue] && span >= 0 && span < 15) return;
    uint64_t reading = 0, birth = 0;
    if (!readEnergy(pid, &reading, &birth) || !birth) { [bgEnergyBases removeObjectForKey:bid]; return; }
    if (base && pid == [base[@"pid"] intValue] && birth == [base[@"birth"] unsignedLongLongValue] && reading >= [base[@"energy"] unsignedLongLongValue] && span > 0 && fabs([now timeIntervalSinceDate:base[@"date"]] - span) < 1 && [NSCalendar.currentCalendar isDate:now inSameDayAsDate:base[@"date"]]) {
        batch[bid] = @[@((reading - [base[@"energy"] unsignedLongLongValue]) / 1e9), @(span)];
    }
    bgEnergyBases[bid] = active ? @{@"tick":@(tick), @"pid":@(pid), @"birth":@(birth), @"energy":@(reading), @"date":now} : nil;
}
static void saveBGEnergy(NSDictionary *batch, NSDate *now) {
    if (!batch.count) return;
    dispatch_async(writer, ^{
        if (!loadSessionStore()) return;
        NSArray *keys = AUSPeriodKeys(now);
        prepareHistory(store, keys);
        NSMutableDictionary *history = [store[AUSHistoryKey] mutableCopy];
        for (NSString *bid in batch) {
            addMetric(history, keys[0], bid, @"bgEnergyJ", [batch[bid][0] doubleValue]);
            addMetric(history, keys[0], bid, @"bgEnergySeconds", [batch[bid][1] doubleValue]);
        }
        store[AUSHistoryKey] = history;
        if (![store writeToFile:AUSStatsPath atomically:YES]) os_log_error(logger,"Cannot save background energy history");
    });
}
static void sampleEnergy(NSString *bid, NSDate *now, double tick, BOOL finish) {
    static NSString *owner;
    static int prevPID;
    static uint64_t base;
    static NSDate *began, *last;
    static double prevTick;
    int pid = bid ? applicationPID(bid) : 0;
    uint64_t reading = 0;
    if (!readEnergy(pid, &reading, NULL)) { owner = nil; return; }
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
