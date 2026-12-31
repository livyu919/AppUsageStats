#import <UIKit/UIKit.h>
#import <os/log.h>
#import <notify.h>
#import <sys/event.h>
#import <unistd.h>
#import <sys/sysctl.h>
#import <mach/mach_time.h>
#import "AUSShared.h"
#import "AUSAppHistory.h"
#ifndef AUSStatsPath
#define AUSStatsPath @"/var/mobile/Library/Preferences/com.appusage.stats.plist"
#endif

@interface NSObject (AUSSpringBoard)
+ (id)sharedInstance;
- (BOOL)isUILocked;
- (id)_accessibilityFrontMostApplication;
- (NSString *)bundleIdentifier;
- (id)nowPlayingApplication;
- (BOOL)isPlaying;
+ (id)applicationProxyForIdentifier:(NSString *)bid;
- (NSNumber *)genreID;
- (NSString *)localizedName;
- (id)applicationWithBundleIdentifier:(NSString *)identifier;
- (int)processID;
- (id)process;
- (id)processState;
- (int)pid;
+ (id)predicateMatchingBundleIdentifier:(NSString *)identifier;
+ (id)handleForPredicate:(id)predicate error:(NSError **)error;
@end

static os_log_t logger;
static dispatch_queue_t writer;
static dispatch_source_t timer;
#import "AUSPowerGate.h"
static BOOL enabled;
static AUSPowerPhase powerPhase;
static BOOL countingTime;
static NSDate *countingSince;
static BOOL closingPowerInterval;
static NSString *current;
static NSDate *start;
static NSTimeInterval lastTick;

// Writer queue only. Retain dirty data on a transient write failure.
static NSMutableDictionary *store;

static NSDate *sessionStart, *sessionIntervalStart;

static BOOL loadSessionStore(void) {
    if (store) return YES;
    NSError *error = nil;
    NSData *data = [NSData dataWithContentsOfURL:[NSURL fileURLWithPath:AUSStatsPath] options:0 error:&error];
    if (data) {
        id root = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListMutableContainers format:NULL error:&error];
        if ([root isKindOfClass:NSDictionary.class]) store = [root mutableCopy];
    } else if ([error.domain isEqual:NSCocoaErrorDomain] && error.code == NSFileReadNoSuchFileError) store = [NSMutableDictionary new];
    if (!store) os_log_error(logger,"Cannot read statistics; preserving file");
    return store != nil;
}

static int displayToken;
static BOOL displayRegistered;
#import "AUSUnplugDay.h"
// Main queue: elapsed time includes device sleep and ignores wall-clock adjustments.
typedef NS_ENUM(NSUInteger, AUSDisplayPhase) {
    AUSDisplayIdle, AUSAttachPending, AUSAttachConfirmed, AUSDetachPending, AUSDetachConfirmed
};
// Persist system display-on time independently of per-app foreground details.
static BOOL usageDisplayOff = YES;
static NSDate *usageDisplaySample;
static void sampleDisplayAt(UIDeviceBatteryState power, uint64_t tick, BOOL displayOff) {
    static AUSDisplayPhase phase;
    static uint64_t edge, last;
    static BOOL armed, wasOff;
    static double buffered;
    static mach_timebase_info_data_t scale;
    if (!scale.denom) mach_timebase_info(&scale);
    double unit = (double)scale.numer / scale.denom / 1e9;
    BOOL plugged = power == UIDeviceBatteryStateCharging || power == UIDeviceBatteryStateFull;
    BOOL detached = power == UIDeviceBatteryStateUnplugged;
    BOOL reset = NO, confirmed = NO;
    double delta = 0;
    if (wasOff) buffered += (tick - last) * unit;
    // Settle the preceding interval first: an edge can be the first sample at the deadline.
    uint64_t tenSeconds = (10ULL * NSEC_PER_SEC * scale.denom + scale.numer - 1) / scale.numer;
    if ((phase == AUSAttachPending || phase == AUSDetachPending) && tick - edge >= tenSeconds) {
        if (phase == AUSAttachPending) { phase = AUSAttachConfirmed; reset = YES; }
        else { phase = AUSDetachConfirmed; confirmed = YES; }
    }
    BOOL off = detached && armed && enabled && displayRegistered && displayOff;
    if (phase == AUSDetachConfirmed && (confirmed || !off || buffered >= 60)) {
        delta = buffered; buffered = 0;
    }
    if (plugged) {
        if (phase != AUSAttachPending && phase != AUSAttachConfirmed) {
            phase = AUSAttachPending; edge = tick; buffered = 0;
        }
        armed = YES;
    } else if (detached && armed) {
        if (phase != AUSDetachPending && phase != AUSDetachConfirmed) {
            phase = AUSDetachPending; edge = tick;
        }
    } else { phase = AUSDisplayIdle; buffered = 0; }
    last = tick; wasOff = off;
    if (reset || confirmed || delta > 0) {
        NSDate *stamp = NSDate.date;
        dispatch_async(writer, ^{
            if (!loadSessionStore()) return;
            NSDictionary *prior = store[@"__screenOff"];
            NSDate *cycle = reset ? stamp : prior[@"cycle"];
            if (!cycle && confirmed) cycle = stamp;
            if (!cycle) return;
            store[@"__screenOff"] = @{@"cycle":cycle, @"seconds":@(reset ? 0 : [prior[@"seconds"] doubleValue] + delta)};
            if (![store writeToFile:AUSStatsPath atomically:YES]) os_log_error(logger,"Cannot save screen-off time");
        });
    }
}

static void recordDisplayUsageAt(NSDate *now, BOOL displayOff) {
    if (!usageDisplaySample) {
        usageDisplaySample = now;
        usageDisplayOff = displayOff;
        return;
    }
    NSTimeInterval elapsed = [now timeIntervalSinceDate:usageDisplaySample];
    NSDate *from = usageDisplaySample;
    BOOL wasOff = usageDisplayOff;
    usageDisplaySample = now;
    usageDisplayOff = displayOff;
    // The previous state owns [from, now). Wake only sets the next baseline.
    if (wasOff || elapsed <= 0 || elapsed > 5) return;
    NSDate *identifier = sessionStart;
    NSDate *eligibleFrom = sessionIntervalStart ? [sessionIntervalStart laterDate:from] : nil;
    dispatch_async(writer, ^{
        if (!loadSessionStore()) return;
        if (identifier && eligibleFrom && [eligibleFrom compare:now] == NSOrderedAscending) {
            NSDictionary *prior = store[@"__unplugSession"];
            store[@"__unplugSession"] = AUSAccumulateUnplug(prior, identifier, eligibleFrom, now, [prior[@"batteryLevel"] floatValue]);
        }
        NSCalendar *calendar = AUSCalendar();
        for (NSDate *cursor = from; [cursor compare:now] == NSOrderedAscending;) {
            NSDate *midnight = [calendar dateByAddingUnit:NSCalendarUnitDay value:1 toDate:[calendar startOfDayForDate:cursor] options:0];
            if (!midnight || [midnight compare:cursor] != NSOrderedDescending) return;
            NSDate *end = [midnight earlierDate:now];
            NSArray *keys = AUSPeriodKeys(cursor);
            double seconds = [end timeIntervalSinceDate:cursor];
            NSMutableDictionary *history = [store[AUSHistoryKey] mutableCopy] ?: [@{@"month":keys[2], @"days":@{}} mutableCopy];
            if (![history[@"month"] isEqual:keys[2]]) history = [@{@"month":keys[2], @"days":@{}} mutableCopy];
            NSMutableDictionary *days = [history[@"days"] mutableCopy] ?: [NSMutableDictionary new];
            NSMutableDictionary *row = [days[keys[0]] mutableCopy] ?: [NSMutableDictionary new];
            row[@"display"] = @([row[@"display"] doubleValue] + seconds);
            days[keys[0]] = row; history[@"days"] = days; store[AUSHistoryKey] = history;
            [store removeObjectForKey:@"__dailyLeaders"];
            if (![store writeToFile:AUSStatsPath atomically:YES]) os_log_error(logger,"Cannot save display usage");
            cursor = end;
        }
    });
}
static void processDisplaySample(NSDate *now, UIDeviceBatteryState power, uint64_t tick, BOOL displayOff) {
    recordDisplayUsageAt(now, displayOff);
    sampleDisplayAt(power, tick, displayOff);
}
static void sampleDisplay(NSDate *now, UIDeviceBatteryState power) {
    uint64_t state = 1;
    if (!displayRegistered || notify_get_state(displayToken, &state) != NOTIFY_STATUS_OK) {
        usageDisplaySample = nil; // Never bridge an unknown interval as lit.
        return;
    }
    processDisplaySample(now, power, mach_continuous_time(), state == 0);
}

static void resetPluggedSession(void) {
    dispatch_async(writer, ^{
        if (!loadSessionStore()) return;
        NSMutableDictionary *prior = [store[@"__unplugSession"] mutableCopy];
        if (![prior[@"seconds"] doubleValue]) return;
        prior[@"seconds"] = @0;
        store[@"__unplugSession"] = prior;
        if (![store writeToFile:AUSStatsPath atomically:YES]) os_log_error(logger,"Cannot reset unplug session");
    });
}

typedef NS_ENUM(NSInteger, AUSUsageKind) { AUSForeground, AUSPlayback, AUSBackground, AUSMemoryExit };
static void recordDetail(NSString *bid, NSDate *from, NSDate *to, AUSUsageKind kind, BOOL opened, NSDictionary *anchor, NSDate *useDate) {
    // Snapshot the eligible interval on the main queue before handing it to the writer.
    if ((kind == AUSBackground || kind == AUSPlayback) && [to compare:from] == NSOrderedDescending) {
        if (!countingTime) from = to;
        else if (countingSince && [from compare:countingSince] == NSOrderedAscending)
            from = [countingSince earlierDate:to];
        if ([from isEqual:to]) useDate = nil;
        else if (useDate && [useDate compare:from] == NSOrderedAscending) useDate = from;
    }
    dispatch_async(writer, ^{
        if (!loadSessionStore()) return;
        [store removeObjectForKey:@"__dailyLeaders"];
        prepareHistory(store, AUSPeriodKeys(to));
        NSMutableDictionary *history = [store[AUSHistoryKey] mutableCopy];
        if (opened) addMetric(history,AUSPeriodKeys(from)[0],bid,@"opens",1);
        if (useDate) addMetric(history,AUSPeriodKeys(useDate)[0],bid,@"uses",1);
        if (kind == AUSMemoryExit) addMetric(history,AUSPeriodKeys(from)[0],bid,@"kills",1);
        NSMutableDictionary *app = [store[bid] isKindOfClass:NSDictionary.class] ? [store[bid] mutableCopy] : [NSMutableDictionary new];
        if (kind == AUSMemoryExit) {
            NSString *day = AUSPeriodKeys(from)[0];
            NSInteger n = [app[@"killDay"] isEqual:day] ? [app[@"killToday"] integerValue] : 0;
            app[@"killDay"] = day;
            app[@"killToday"] = @(n + 1);
        }
        if (opened) {
            NSString *day = AUSPeriodKeys(from)[0];
            NSNumber *count = app[@"openToday"];
            NSInteger prior = [app[@"openDay"] isEqual:day] && [count isKindOfClass:NSNumber.class] ? count.integerValue : 0;
            app[@"openDay"] = day;
            app[@"openToday"] = @(prior + 1);
        }
        NSCalendar *calendar = AUSCalendar();
        for (NSDate *cursor = from; [cursor compare:to] == NSOrderedAscending;) {
            NSDate *midnight = [calendar dateByAddingUnit:NSCalendarUnitDay value:1 toDate:[calendar startOfDayForDate:cursor] options:0];
            if (!midnight || [midnight compare:cursor] != NSOrderedDescending) return;
            NSDate *end = [midnight earlierDate:to];
            double seconds = [end timeIntervalSinceDate:cursor];
            NSArray *keys = AUSPeriodKeys(cursor);
            if (kind == AUSForeground || kind == AUSBackground || kind == AUSPlayback)
                addMetric(history,keys[0],bid,kind == AUSForeground ? @"foreground" : kind == AUSBackground ? @"background" : @"playback",seconds);
            if (kind == AUSBackground) {
                double prior = [app[@"bgDay"] isEqual:keys[0]] ? [app[@"bgToday"] doubleValue] : 0;
                app[@"bgDay"] = keys[0]; app[@"bgToday"] = @(prior + seconds);
                cursor = end;
                continue;
            }
            if (kind == AUSPlayback) {
                double old = [app[@"playDay"] isEqual:keys[0]] ? [app[@"playToday"] doubleValue] : 0;
                app[@"playToday"] = @(old + seconds); app[@"playDay"] = keys[0];
                seconds = 0;
            }
            for (NSUInteger i=0; i<3; ++i) {
                NSString *period = (@[@"dayKey",@"weekKey",@"monthKey"])[i];
                NSString *amount = (@[@"today",@"week",@"month"])[i];
                BOOL same = [app[period] isEqual:keys[i]];
                if (!app[period]) { // Preserve counters from the original schema when current.
                    NSNumber *stamp = app[(@[@"lastResetDay",@"lastResetWeek",@"lastResetMonth"])[i]];
                    if ([stamp isKindOfClass:NSNumber.class]) same = [AUSPeriodKeys([NSDate dateWithTimeIntervalSince1970:stamp.doubleValue])[i] isEqual:keys[i]];
                }
                app[amount] = @((same && [app[amount] isKindOfClass:NSNumber.class] ? [app[amount] doubleValue] : 0) + seconds);
                app[period] = keys[i];
            }
            app[@"total"] = @(([app[@"total"] isKindOfClass:NSNumber.class] ? [app[@"total"] doubleValue] : 0) + seconds);
            cursor = end;
        }
        if (kind == AUSBackground) app[@"bgAnchor"] = anchor;
        store[AUSHistoryKey] = history;
        store[bid] = app;
        if (![store writeToFile:AUSStatsPath atomically:YES]) os_log_error(logger,"Cannot save statistics");
    });
}

static void recordWithAnchor(NSString *bid, NSDate *from, NSDate *to, AUSUsageKind kind, BOOL opened, NSDictionary *anchor) {
    recordDetail(bid, from, to, kind, opened, anchor, nil);
}
static void record(NSString *bid, NSDate *from, NSDate *to, AUSUsageKind kind, BOOL opened) {
    recordWithAnchor(bid, from, to, kind, opened, nil);
}

// Main queue only. Stop rather than count through lock, sleep or a clock adjustment.
static NSString *front(void) {
    Class lock = NSClassFromString(@"SBLockScreenManager");
    id manager = [lock respondsToSelector:@selector(sharedInstance)] ? [lock sharedInstance] : nil;
    if (![manager respondsToSelector:@selector(isUILocked)] || [manager isUILocked]) return nil;
    UIApplication *sb = UIApplication.sharedApplication;
    id app = [sb respondsToSelector:@selector(_accessibilityFrontMostApplication)] ? [sb _accessibilityFrontMostApplication] : nil;
    NSString *bid = [app respondsToSelector:@selector(bundleIdentifier)] ? [app bundleIdentifier] : nil;
    return bid.length && ![bid isEqual:@"com.apple.springboard"] ? bid : nil;
}
static NSDate *previous;
static void sampleAt(NSDate *now, NSTimeInterval tick, NSString *next) {
    static NSDate *pendingUse;
    BOOL entering = next && ![next isEqual:current];
    double elapsed = tick-lastTick;
    BOOL gap = previous && (elapsed>5 || fabs([now timeIntervalSinceDate:previous]-elapsed)>1);
    if (current && (closingPowerInterval || gap || ![next isEqual:current] || [now timeIntervalSinceDate:start]>=15)) {
        NSDate *end = gap ? previous : now;
        BOOL used = [end compare:start] == NSOrderedDescending;
        recordDetail(current,start,end,AUSForeground,NO,nil,used ? pendingUse : nil);
        if (used) pendingUse=nil;
        current=nil; start=nil;
    }
    if (!current && next) { current=[next copy]; start=now; }
    if (entering) { pendingUse = now; record(next,now,now,NO,YES); }
    previous=now; lastTick=tick;
}
static NSString *musicPlayer(void) {
    Class cls = NSClassFromString(@"SBMediaController");
    id media = [cls respondsToSelector:@selector(sharedInstance)] ? [cls sharedInstance] : nil;
    if (![media respondsToSelector:@selector(isPlaying)] || ![media isPlaying] || ![media respondsToSelector:@selector(nowPlayingApplication)]) return nil;
    id app = [media nowPlayingApplication];
    NSString *bid = [app respondsToSelector:@selector(bundleIdentifier)] ? [app bundleIdentifier] : nil;
    if (!bid.length) return nil;
    static NSString *cached; static BOOL music;
    if (![cached isEqual:bid]) {
        cached = [bid copy];
        Class ls = NSClassFromString(@"LSApplicationProxy");
        id proxy = [ls respondsToSelector:@selector(applicationProxyForIdentifier:)] ? [ls applicationProxyForIdentifier:bid] : nil;
        music = ([proxy respondsToSelector:@selector(genreID)] && [[proxy genreID] integerValue] == 6011) || [@[@"com.apple.music", @"com.spotify.client", @"com.netease.cloudmusic", @"com.tencent.qqmusic", @"com.kugou.kugou1002"] containsObject:bid.lowercaseString];
        if (!music) {
            NSString *name = [proxy respondsToSelector:@selector(localizedName)] ? [proxy localizedName] : nil;
            if (!name.length && [app respondsToSelector:@selector(localizedName)]) name = [app localizedName];
            NSString *compactName = [name.lowercaseString stringByReplacingOccurrencesOfString:@" " withString:@""];
            for (NSString *label in @[@"有声小说", @"喜马拉雅", @"懒人听书", @"懒人畅听", @"番茄畅听"]) {
                if ([compactName containsString:label]) {
                    music = YES;
                    break;
                }
            }
        }
    }
    return music ? bid : nil;
}
static NSString *player;
static NSDate *playStart, *playLast;
static double playTick;
static void playbackAt(NSDate *now, double tick, NSString *next) {
    BOOL gap = playLast && (tick-playTick > 5 || fabs([now timeIntervalSinceDate:playLast]-(tick-playTick)) > 1);
    if (player && (closingPowerInterval || gap || ![next isEqual:player] || [now timeIntervalSinceDate:playStart]>=60)) {
        record(player,playStart,gap ? playLast : now, YES, NO); player=nil;
    }
    if (!player && next) { player=[next copy]; playStart=now; }
    playLast=now; playTick=tick;
}
// Track only instances previously seen in the foreground. PID changes end a session.
static NSMutableDictionary<NSString *,NSNumber *> *residentPIDs;
static NSMutableDictionary<NSString *,NSDate *> *backgroundStarts;
// One queue per observed background instance. Closing it drops its subscription.
static NSMutableDictionary<NSString *, NSNumber *> *exitQueues;
static void checkBackgroundExit(NSString *bid, int pid, BOOL keepWatching, NSDate *now) {
    NSNumber *handle = exitQueues[bid];
    if (handle) {
        struct kevent event;
        struct timespec timeout = {0, 0};
        int count = kevent(handle.intValue, NULL, 0, &event, 1, &timeout);
        if (count == 1 && enabled && !(event.flags & EV_ERROR) && (event.fflags & NOTE_EXIT) && (event.data & NOTE_EXIT_MEMORY))
            record(bid, now, now, AUSMemoryExit, NO);
        if (keepWatching && count == 0) return;
        close(handle.intValue);
        [exitQueues removeObjectForKey:bid];
        return;
    }
    if (!keepWatching) return;
    int fd = kqueue();
    if (fd < 0) return;
    struct kevent change;
    EV_SET(&change, pid, EVFILT_PROC, EV_ADD | EV_ONESHOT, NOTE_EXIT | NOTE_EXIT_DETAIL, 0, NULL);
    if (kevent(fd, &change, 1, NULL, 0, NULL) < 0) { close(fd); return; }
    if (!exitQueues) exitQueues = [NSMutableDictionary new];
    exitQueues[bid] = @(fd);
}
static NSDate *residenceLast;
static double residenceTick;
static int applicationPID(NSString *bid) {
    Class cls = NSClassFromString(@"SBApplicationController");
    id controller = [cls respondsToSelector:@selector(sharedInstance)] ? [cls sharedInstance] : nil;
    id app = [controller respondsToSelector:@selector(applicationWithBundleIdentifier:)] ? [controller applicationWithBundleIdentifier:bid] : nil;
    id process = [app respondsToSelector:@selector(process)] ? [app process] : nil;
    int pid = [process respondsToSelector:@selector(pid)] ? [process pid] : 0;
    if (pid <= 0 && [app respondsToSelector:@selector(processID)]) pid = [app processID];
    if (pid <= 0 && [app respondsToSelector:@selector(processState)]) {
        id state = [app processState];
        if ([state respondsToSelector:@selector(pid)]) pid = [state pid];
    }
    if (pid > 0) return pid;
    Class predicates = NSClassFromString(@"RBSProcessPredicate");
    Class handles = NSClassFromString(@"RBSProcessHandle");
    if (![predicates respondsToSelector:@selector(predicateMatchingBundleIdentifier:)] ||
        ![handles respondsToSelector:@selector(handleForPredicate:error:)]) return 0;
    id predicate = [predicates predicateMatchingBundleIdentifier:bid];
    id handle = predicate ? [handles handleForPredicate:predicate error:NULL] : nil;
    return [handle respondsToSelector:@selector(pid)] ? [handle pid] : 0;
}
static NSNumber *processBirth(int pid) {
    int mib[] = {CTL_KERN, KERN_PROC, KERN_PROC_PID, pid};
    struct kinfo_proc info = {0};
    size_t size = sizeof(info);
    if (pid <= 0 || sysctl(mib, 4, &info, &size, NULL, 0) || size != sizeof(info)) return nil;
    struct timeval birth = info.kp_proc.p_starttime;
    return birth.tv_sec > 0 ? @((int64_t)birth.tv_sec * 1000000 + birth.tv_usec) : nil;
}
static NSDictionary *backgroundAnchor(int pid, NSDate *now, double tick) {
    NSNumber *birth = processBirth(pid);
    return birth ? @{@"pid":@(pid), @"birth":birth, @"date":now, @"tick":@(tick)} : nil;
}
static void restoreResidence(NSDate *now, double tick) {
    NSDictionary *rows = [NSDictionary dictionaryWithContentsOfFile:AUSStatsPath];
    for (NSString *bid in rows) {
        NSDictionary *row = rows[bid];
        if (![row isKindOfClass:NSDictionary.class]) continue;
        NSDictionary *anchor = row[@"bgAnchor"];
        if (![anchor isKindOfClass:NSDictionary.class]) continue;
        NSDate *date = anchor[@"date"];
        NSNumber *pid = anchor[@"pid"], *savedTick = anchor[@"tick"];
        if (enabled && [pid isKindOfClass:NSNumber.class] && [date isKindOfClass:NSDate.class] &&
            [savedTick isKindOfClass:NSNumber.class] && tick >= savedTick.doubleValue &&
            fabs([now timeIntervalSinceDate:date] - (tick - savedTick.doubleValue)) <= 2 &&
            [processBirth(pid.intValue) isEqual:anchor[@"birth"]]) {
            residentPIDs[bid] = pid;
            backgroundStarts[bid] = date;
        } else recordWithAnchor(bid, now, now, AUSBackground, NO, nil);
    }
    residenceLast = now; residenceTick = tick;
}
#import <sys/resource.h>
#import <dlfcn.h>
#import "AUSEnergy.h"
static void residenceAt(NSDate *now, double tick, NSString *frontID, int (^lookup)(NSString *)) {
    if (!residentPIDs) {
        residentPIDs = [NSMutableDictionary new];
        backgroundStarts = [NSMutableDictionary new];
        restoreResidence(now, tick);
    }
    BOOL clockChanged = residenceLast && fabs([now timeIntervalSinceDate:residenceLast] - (tick - residenceTick)) > 2;
    for (NSString *bid in residentPIDs.allKeys) {
        BOOL same = enabled && lookup(bid) == residentPIDs[bid].intValue;
        BOOL foreground = [bid isEqual:frontID];
        checkBackgroundExit(bid, residentPIDs[bid].intValue, same && !foreground, now);
        NSDate *since = backgroundStarts[bid];
        NSDate *end = same && !clockChanged ? now : residenceLast;
        BOOL active = same && !foreground;
        if ((since && (closingPowerInterval || !active || clockChanged || [now timeIntervalSinceDate:since] >= 60)) || (!since && active)) {
            NSDictionary *anchor = active ? backgroundAnchor(residentPIDs[bid].intValue, now, tick) : nil;
            recordWithAnchor(bid, since ?: now, since ? end : now, AUSBackground, NO, anchor);
            backgroundStarts[bid] = active ? now : nil;
        }
        if (!same) [residentPIDs removeObjectForKey:bid];
    }
    if (enabled && frontID && !residentPIDs[frontID]) {
        int pid = lookup(frontID);
        if (pid > 0) residentPIDs[frontID] = @(pid);
    }
    residenceLast = now; residenceTick = tick;
}
static void sampleApplications(NSDate *now, double tick, float batteryLevel) {
    NSString *frontID = enabled ? front() : nil;
    sampleAt(now,tick,frontID);
    static mach_timebase_info_data_t scale;
    if (!scale.denom) mach_timebase_info(&scale);
    double continuous = (double)mach_continuous_time() * scale.numer / scale.denom / 1e9;
    residenceAt(now, continuous, frontID, ^int(NSString *bid) { return applicationPID(bid); });
    sampleBatteryDrops(frontID, residentPIDs, now, continuous, enabled ? batteryLevel : -1.f);
}
static void sample(void) {
    NSDate *now = NSDate.date;
    double tick = NSProcessInfo.processInfo.systemUptime;
    UIDevice *device = UIDevice.currentDevice;
    UIDeviceBatteryState state = device.batteryState;
    sampleDisplay(now, state);
    float level = device.batteryLevel;
    AUSPowerPhase next = AUSNextPowerPhase(powerPhase, state, level);
    // Only an attachment observed by this SpringBoard can arm a new session.
    // The persisted phase still serves the other timers and session recovery.
    static AUSPowerPhase observedPhase = AUSWaiting;
    AUSPowerPhase nextObserved = AUSNextPowerPhase(observedPhase, state, level);
    BOOL observedUnplug = observedPhase == AUSPlugged && nextObserved == AUSCounting;
    if ((state == UIDeviceBatteryStateCharging || state == UIDeviceBatteryStateFull) && observedPhase != AUSPlugged) resetPluggedSession();
    observedPhase = nextObserved;
    static NSDictionary *chargeObservation;
    static mach_timebase_info_data_t chargeScale;
    if (!chargeScale.denom) mach_timebase_info(&chargeScale);
    double chargeTick = (double)mach_continuous_time() * chargeScale.numer / chargeScale.denom / 1e9;
    chargeObservation = AUSObserveCharge(chargeObservation, state, level, chargeTick);
    if (observedUnplug) {
        sessionStart = now;
        NSDate *identifier = sessionStart;
        NSNumber *chargeStartLevel = chargeObservation[AUSChargeStartLevelKey];
        dispatch_async(writer, ^{
            if (!loadSessionStore()) return;
            store[@"__unplugSession"] = AUSBeginUnplug(identifier, level, chargeStartLevel);
            if (![store writeToFile:AUSStatsPath atomically:YES]) os_log_error(logger,"Cannot save unplug session");
        });
    }
    BOOL sessionEligible = sessionStart && state == UIDeviceBatteryStateUnplugged && next == AUSCounting && level >= .30f && level <= 1;
    if (sessionEligible && !sessionIntervalStart) sessionIntervalStart = [[sessionStart dateByAddingTimeInterval:10] laterDate:now];
    BOOL eligible = next == AUSCounting && state == UIDeviceBatteryStateUnplugged;
    closingPowerInterval = (countingTime && !eligible) || (sessionIntervalStart && !sessionEligible);
    if (eligible && !countingTime) {
        countingSince = now;
        countingTime = YES;
    }
    sampleApplications(now, tick, state == UIDeviceBatteryStateUnplugged ? level : -1.0f);
    playbackAt(now,tick,enabled ? musicPlayer() : nil);
    if (!sessionEligible) sessionIntervalStart = nil;
    if (next == AUSPlugged || next == AUSRejected) sessionStart = nil;
    countingTime = eligible;
    closingPowerInterval = NO;
    if (next != powerPhase) {
        powerPhase = next;
        CFPreferencesSetAppValue(CFSTR("UnplugSessionStart"), (__bridge CFDateRef)sessionStart, CFSTR("com.test.appusagestats"));
        CFPreferencesSetAppValue(CFSTR("TimingPowerPhase"), (__bridge CFNumberRef)@(next), CFSTR("com.test.appusagestats"));
        CFPreferencesAppSynchronize(CFSTR("com.test.appusagestats"));
    }
}
// Writer only: commit the replacement before changing the in-memory counters.
static BOOL clearRecent(void) {
    NSDictionary *original = store ?: [NSDictionary dictionaryWithContentsOfFile:AUSStatsPath];
    if (!original) return NO;
    NSMutableDictionary *next = [original mutableCopy];
    for (NSString *key in original) {
        if (![original[key] isKindOfClass:NSDictionary.class]) return NO;
        if ([key isEqual:@"__screenOff"] || [key isEqual:@"__unplugSession"]) { [next removeObjectForKey:key]; continue; }
        if ([key isEqual:AUSHistoryKey]) {
            NSMutableDictionary *history = [original[key] mutableCopy];
            NSMutableDictionary *days = [history[@"days"] mutableCopy];
            [days removeObjectForKey:AUSPeriodKeys(NSDate.date)[0]];
            if (days) history[@"days"] = days;
            next[key] = history;
            continue;
        }
        NSMutableDictionary *row = [original[key] mutableCopy];
        for (NSString *field in @[@"today", @"week", @"month", @"playToday", @"openToday", @"bgToday", @"killToday", @"unpluggedToday", @"unpluggedWeek", @"unpluggedMonth"]) row[field] = @0;
        next[key] = row;
    }
    if (![next writeToFile:AUSStatsPath atomically:YES]) return NO;
    store = next; return YES;
}
static void readSetting(void) {
    CFPreferencesAppSynchronize(CFSTR("com.test.appusagestats"));
    Boolean found=false;
    BOOL value=CFPreferencesGetAppBooleanValue(CFSTR("Enabled"),CFSTR("com.test.appusagestats"),&found);
    enabled=!found || value;
    sample();
    dispatch_source_set_timer(timer, enabled ? dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC) : DISPATCH_TIME_FOREVER, 2*NSEC_PER_SEC,NSEC_PER_SEC/4);
}
#ifndef AUS_OFFLINE_TEST
__attribute__((constructor))
#endif
static void aus_init(void) {
    logger=os_log_create(APELIN_PACKAGE_ID,"tweak");
    os_log(logger,"ApelinLoaded %{public}s",APELIN_BUILD_ID);
    dispatch_async(dispatch_get_main_queue(), ^{
        writer=dispatch_queue_create("com.test.appusagestats.writer",DISPATCH_QUEUE_SERIAL);
        timer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,dispatch_get_main_queue());
        dispatch_source_set_event_handler(timer, ^{ sample(); });
        static int token, resetToken, frontToken, lockToken;
        void (^updateForeground)(int) = ^(int unused) {
            (void)unused;
            if (enabled) sample();
        };
        notify_register_dispatch("com.apple.springboard.frontmostapplicationchanged", &frontToken, dispatch_get_main_queue(), updateForeground);
        notify_register_dispatch("com.apple.springboard.lockstate", &lockToken, dispatch_get_main_queue(), updateForeground);
        notify_register_dispatch("com.test.appusagestats/reset", &resetToken, dispatch_get_main_queue(), ^(int t){
            CFStringRef domain = CFSTR("com.test.appusagestats");
            CFPreferencesAppSynchronize(domain);
            id stamp = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("PendingReset"), domain));
            if (![stamp isKindOfClass:NSDate.class] || fabs([stamp timeIntervalSinceNow]) > 5) return;
            CFPreferencesSetAppValue(CFSTR("PendingReset"), NULL, domain);
            if (!CFPreferencesAppSynchronize(domain)) return;
            sampleAt(NSDate.date, NSProcessInfo.processInfo.systemUptime, nil);
            dropBases = nil;
            [backgroundStarts removeAllObjects];
            sample();
            dispatch_async(writer, ^{ BOOL ok = clearRecent(); notify_post(ok ? "com.test.appusagestats/resetOK" : "com.test.appusagestats/resetFailed"); });
        });
        notify_register_dispatch("com.test.appusagestats/settings", &token, dispatch_get_main_queue(), ^(int t){ (void)t; readSetting(); });
        UIDevice.currentDevice.batteryMonitoringEnabled = YES;
        Boolean valid = false;
        CFIndex saved = CFPreferencesGetAppIntegerValue(CFSTR("TimingPowerPhase"), CFSTR("com.test.appusagestats"), &valid);
        powerPhase = valid && saved >= AUSWaiting && saved <= AUSCounting ? (AUSPowerPhase)saved : AUSWaiting;
        id restored = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("UnplugSessionStart"), CFSTR("com.test.appusagestats")));
        if (powerPhase == AUSCounting && [restored isKindOfClass:NSDate.class]) sessionStart = restored;
        for (NSString *name in @[UIDeviceBatteryStateDidChangeNotification, UIDeviceBatteryLevelDidChangeNotification]) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note){ sample(); }];
        }
        displayRegistered = notify_register_dispatch("com.apple.iokit.hid.displayStatus", &displayToken, dispatch_get_main_queue(), ^(int unused){ (void)unused; sampleDisplay(NSDate.date, UIDevice.currentDevice.batteryState); }) == NOTIFY_STATUS_OK;
        readSetting(); dispatch_resume(timer);
    });
}
