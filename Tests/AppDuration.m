#import "../Sources/Preferences/AUSAppDuration.h"
#include <assert.h>
#include <stdio.h>

int main(void) { @autoreleasepool {
    assert([AUSAppDuration(3912.9) isEqual:@"1小时5分12秒"]);
    assert([AUSAppDuration(3600) isEqual:@"1小时0分0秒"]);
    assert([AUSAppDuration(90000) isEqual:@"25小时0分0秒"]);
    assert([AUSAppDuration(3599.9) isEqual:@"59分59秒"]);
    assert([AUSAppDuration(60) isEqual:@"1分0秒"]);
    assert([AUSAppDuration(59.9) isEqual:@"59秒"]);
    assert([AUSAppDuration(0) isEqual:@"0秒"]);
    assert([AUSAppDuration(.9) isEqual:@"0秒"]);
    assert([AUSAppDuration(NAN) isEqual:@"0秒"]);
    puts("PASS app duration hours, minutes, seconds and boundaries");
} return 0; }
