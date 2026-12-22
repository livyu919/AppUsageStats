#pragma once
#import <Foundation/Foundation.h>
#include <math.h>

static NSComparisonResult AUSCompareHistoryIDs(NSString *a, NSString *b, NSDictionary *totals, NSDictionary *days) {
    NSDictionary *left = [totals[a] isKindOfClass:NSDictionary.class] ? totals[a] : @{};
    NSDictionary *right = [totals[b] isKindOfClass:NSDictionary.class] ? totals[b] : @{};
    double lf = [left[@"foreground"] isKindOfClass:NSNumber.class] ? [left[@"foreground"] doubleValue] : 0;
    double rf = [right[@"foreground"] isKindOfClass:NSNumber.class] ? [right[@"foreground"] doubleValue] : 0;
    if (!isfinite(lf) || lf < 0) lf = 0;
    if (!isfinite(rf) || rf < 0) rf = 0;
    if (lf != rf) return lf > rf ? NSOrderedAscending : NSOrderedDescending;
    double lo = [left[@"opens"] isKindOfClass:NSNumber.class] ? [left[@"opens"] doubleValue] : 0;
    double ro = [right[@"opens"] isKindOfClass:NSNumber.class] ? [right[@"opens"] doubleValue] : 0;
    if (!isfinite(lo) || lo < 0) lo = 0;
    if (!isfinite(ro) || ro < 0) ro = 0;
    if (lo != ro) return lo > ro ? NSOrderedAscending : NSOrderedDescending;
    NSArray *keys = [([days isKindOfClass:NSDictionary.class] ? days.allKeys : @[]) sortedArrayUsingSelector:@selector(compare:)];
    for (NSString *day in [keys reverseObjectEnumerator]) {
        NSDictionary *entries = [days[day] isKindOfClass:NSDictionary.class] ? days[day] : @{};
        NSDictionary *x = [entries[a] isKindOfClass:NSDictionary.class] ? entries[a] : @{};
        NSDictionary *y = [entries[b] isKindOfClass:NSDictionary.class] ? entries[b] : @{};
        BOOL xUsed = [x[@"foreground"] doubleValue] > 0 || [x[@"opens"] doubleValue] > 0;
        BOOL yUsed = [y[@"foreground"] doubleValue] > 0 || [y[@"opens"] doubleValue] > 0;
        if (xUsed != yUsed) return xUsed ? NSOrderedAscending : NSOrderedDescending;
    }
    return [a compare:b];
}
