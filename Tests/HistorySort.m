#import "../Sources/AUSHistorySort.h"
#include <assert.h>
#include <stdio.h>

int main(void) { @autoreleasepool {
    NSDictionary *totals = @{
        @"time":@{@"foreground":@100, @"opens":@1},
        @"opens":@{@"foreground":@100, @"opens":@3},
        @"recentA":@{@"foreground":@50, @"opens":@2},
        @"recentB":@{@"foreground":@50, @"opens":@2},
        @"missing":@{},
        @"none":@{@"foreground":@(-1), @"opens":[NSNumber numberWithDouble:NAN]}
    };
    NSDictionary *days = @{
        @"2026-12-20":@{@"recentA":@{@"foreground":@5}},
        @"2026-12-21":@{@"recentB":@{@"opens":@1}}
    };
    NSArray *sorted = [totals.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) { return AUSCompareHistoryIDs(a,b,totals,days); }];
    NSArray *expected = @[@"opens", @"time", @"recentB", @"recentA", @"missing", @"none"];
    assert([sorted isEqual:expected]);
    NSDictionary *empty = @{@"z":@{}, @"a":@{}};
    NSArray *fallback = [empty.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) { return AUSCompareHistoryIDs(a,b,empty,@{}); }];
    NSArray *fallbackExpected = @[@"a", @"z"];
    assert([fallback isEqual:fallbackExpected]);
    puts("PASS history sort ordering and missing-field safety");
} return 0; }
