#pragma once
static NSString *const AUSHistoryKey = @"__appHistory";
static void addMetric(NSMutableDictionary *history, NSString *day, NSString *bid, NSString *metric, double value) {
    if (value <= 0 || !isfinite(value) || ![day hasPrefix:[history[@"month"] stringByAppendingString:@"-"]]) return;
    NSMutableDictionary *days = [history[@"days"] mutableCopy];
    NSMutableDictionary *apps = [days[day] mutableCopy] ?: [NSMutableDictionary new];
    NSMutableDictionary *row = [apps[bid] mutableCopy] ?: [NSMutableDictionary new];
    row[metric] = @([row[metric] doubleValue] + value);
    apps[bid] = row; days[day] = apps; history[@"days"] = days;
}
static BOOL prepareHistory(NSMutableDictionary *root, NSArray *keys) {
    NSDictionary *old = root[AUSHistoryKey];
    if ([old[@"month"] compare:keys[2]] == NSOrderedDescending || [old[@"month"] isEqual:keys[2]]) return NO;
    NSMutableDictionary *history = [@{@"month":keys[2], @"days":@{}} mutableCopy];
    if (!old) {
        NSArray *fields = @[@[@"dayKey",@"today",@"foreground"],@[@"bgDay",@"bgToday",@"background"],@[@"openDay",@"openToday",@"opens"],@[@"killDay",@"killToday",@"kills"]];
        for (NSString *bid in root) {
            if ([bid hasPrefix:@"__"]) continue;
            NSDictionary *row = root[bid];
            if (![row isKindOfClass:NSDictionary.class]) continue;
            for (NSArray *f in fields) if ([row[f[0]] isEqual:keys[0]]) addMetric(history, keys[0], bid, f[2], [row[f[1]] doubleValue]);
        }
    }
    root[AUSHistoryKey] = history;
    return YES;
}
