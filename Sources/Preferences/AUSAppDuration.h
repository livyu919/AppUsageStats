#pragma once
#import <Foundation/Foundation.h>
#include <math.h>

static inline NSString *AUSAppDuration(double seconds) {
    if (!isfinite(seconds) || seconds < 1) return @"0秒";
    double total = floor(seconds);
    double remainder = fmod(total, 3600);
    double minutes = floor(remainder / 60);
    double secs = fmod(remainder, 60);
    if (total >= 3600) return [NSString stringWithFormat:@"%.0f小时%.0f分%.0f秒", floor(total / 3600), minutes, secs];
    if (minutes > 0) return [NSString stringWithFormat:@"%.0f分%.0f秒", minutes, secs];
    return [NSString stringWithFormat:@"%.0f秒", secs];
}
