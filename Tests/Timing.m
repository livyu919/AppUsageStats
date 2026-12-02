#import "../Sources/AUSShared.h"
#import <notify.h>
#include <stdlib.h>
#include <stdio.h>
#define AUS_OFFLINE_TEST 1
#define APELIN_BUILD_ID "offline"
#define APELIN_PACKAGE_ID "com.test.appusagestats.offline"
static NSString *fixture;
#undef AUSStatsPath
#define AUSStatsPath fixture
#define notify_post(name) ((void)0)
#import "../Sources/Tweak.m"
static int checks;
static NSDate *base;
static NSDate *at(double t) { return [base dateByAddingTimeInterval:t]; }
static void point(double t, NSString *app) { sampleAt(at(t),t,app); }
static void media(double t, NSString *app) { playbackAt(at(t),t,app); }
static void reset(int month,int day,int hour,int minute,int second) {
    current=nil; start=nil; previous=nil; lastTick=0;
    player=nil; playStart=nil; playLast=nil; playTick=0;
    dispatch_sync(writer, ^{store=nil;});
    [[NSFileManager defaultManager] removeItemAtPath:fixture error:nil];
    base=[AUSCalendar() dateWithEra:1 year:2026 month:month day:day hour:hour minute:minute second:second nanosecond:0];
}
static void expect(NSString *bid,int d,int w,int m,int all) {
    dispatch_sync(writer, ^{});
    NSDictionary *disk=[NSDictionary dictionaryWithContentsOfFile:fixture];
    if (!disk) exit(1);
    NSDictionary *row=disk[bid];
    NSArray *actual=[row objectsForKeys:@[@"today",@"week",@"month",@"total"] notFoundMarker:NSNull.null];
    if (![actual isEqual:@[@(d),@(w),@(m),@(all)]]) { NSLog(@"FAIL %d %@: %@",checks+1,bid,actual); exit(1); }
    ++checks;
}
static void playcheck(NSString *bid,int d) {
    dispatch_sync(writer, ^{});
    NSDictionary *row=[[NSDictionary dictionaryWithContentsOfFile:fixture] objectForKey:bid];
    if (![row[@"playToday"] isEqual:@(d)]) { NSLog(@"FAIL play %d %@: %@",checks+1,bid,row[@"playToday"]); exit(1); }
    ++checks;
}
int main(void) { @autoreleasepool {
    char dir[]="./aus-fixture-XXXXXX"; if (!mkdtemp(dir)) return 2;
    fixture=[@(dir) stringByAppendingPathComponent:@"sample.plist"];
    writer=dispatch_queue_create("aus.offline",DISPATCH_QUEUE_SERIAL);
    logger=os_log_create(APELIN_PACKAGE_ID,"test");
    [NSTimeZone setDefaultTimeZone:[NSTimeZone timeZoneWithName:@"Asia/Shanghai"]];
    reset(12,2,10,0,0); point(0,@"A"); point(2,@"A"); point(4,nil); expect(@"A",4,4,4,4);
    reset(12,2,23,59,58); point(0,@"A"); point(4,nil); expect(@"A",2,4,4,4);
    reset(12,6,23,59,58); point(0,@"A"); point(4,nil); expect(@"A",2,2,4,4);
    reset(12,31,23,59,58); point(0,@"A"); point(4,nil); expect(@"A",2,4,2,4);
    reset(12,2,10,0,0); point(0,@"A"); point(2,@"B"); point(4,@"A"); point(6,nil); expect(@"A",4,4,4,4); expect(@"B",2,2,2,2);
    reset(12,2,10,0,0); point(0,@"A"); point(2,@"A"); point(20,@"A"); point(22,nil); expect(@"A",4,4,4,4);
    reset(12,2,10,0,0); media(0,@"M"); media(2,@"M"); media(4,nil); expect(@"M",0,0,0,0); playcheck(@"M",4);
    reset(12,2,10,0,0); point(0,@"M"); media(0,nil); point(2,@"M"); media(2,@"M"); point(4,nil); media(4,nil);
    expect(@"M",4,4,4,4); playcheck(@"M",2);
    reset(12,2,23,59,58); media(0,@"M"); media(4,nil); expect(@"M",0,0,0,0); playcheck(@"M",2);
    reset(12,2,10,0,0); for(int i=0;i<=120;i+=2) media(i,@"M"); media(122,nil); playcheck(@"M",122);
    reset(12,2,10,0,0); media(0,@"M"); media(2,@"N"); media(4,nil); playcheck(@"M",2); playcheck(@"N",2);
    reset(12,2,10,0,0); for(int i=0;i<=16;i+=2) point(i,@"A"); expect(@"A",16,16,16,16); for(int i=18;i<=60;i+=2) point(i,@"A"); expect(@"A",48,48,48,48); point(62,nil); expect(@"A",62,62,62,62);
    media(62,@"N"); media(64,@"N"); media(66,nil); playcheck(@"N",4);
    dispatch_sync(writer, ^{store=nil; if (!clearRecent()) exit(2);});
    expect(@"A",0,0,0,62); playcheck(@"N",0);
    point(64,@"A"); point(66,nil); expect(@"A",2,2,2,64);
    reset(12,2,23,58,58); point(0,@"A");
    for (int t=2;t<=64;t+=2) point(t,@"A");
    dispatch_sync(writer, ^{ if (![store[@"A"][@"openToday"] isEqual:@1] || ![store[@"A"][@"openDay"] isEqual:AUSPeriodKeys(at(0))[0]]) exit(3); });
    point(66,@"B"); point(68,@"A"); point(70,nil); point(72,@"A"); point(82,@"A"); media(82,@"M"); media(84,nil);
    dispatch_sync(writer, ^{ NSDictionary *disk=[NSDictionary dictionaryWithContentsOfFile:fixture];
        if (![disk[@"A"][@"openToday"] isEqual:@2] || ![disk[@"A"][@"openDay"] isEqual:AUSPeriodKeys(at(72))[0]] || ![disk[@"B"][@"openToday"] isEqual:@1] || disk[@"M"][@"openToday"]) exit(4);
        if (!clearRecent() || ![store[@"A"][@"openToday"] isEqual:@0]) exit(5);
    });
    reset(12,2,23,59,56); enabled=YES;
    __block int pid=45;
    int (^lookup)(NSString *) = ^int(NSString *bid){ return pid; };
    residenceAt(at(0),0,@"A",lookup); residenceAt(at(2),2,nil,lookup);
    residenceAt(at(8),8,@"A",lookup);
    residenceAt(at(10),10,nil,lookup); residenceAt(at(12),12,nil,lookup);
    pid=46; residenceAt(at(14),14,nil,lookup); residenceAt(at(20),20,nil,lookup);
    dispatch_sync(writer, ^{ if (![store[@"A"][@"bgToday"] isEqual:@6] || store[@"A"][@"total"]) exit(6); });
    reset(12,2,10,0,0); pid=getpid();
    residenceAt(at(0),0,@"A",lookup); residenceAt(at(2),2,nil,lookup);
    residenceAt(at(62),62,nil,lookup);
    dispatch_sync(writer, ^{ if (!store[@"A"][@"bgAnchor"] || ![store[@"A"][@"bgToday"] isEqual:@60]) exit(7); store=nil; });
    residentPIDs=nil; residenceLast=nil;
    residenceAt(at(362),362,nil,lookup); residenceAt(at(364),364,@"A",lookup);
    dispatch_sync(writer, ^{ if (store[@"A"][@"bgAnchor"] || ![store[@"A"][@"bgToday"] isEqual:@362]) exit(8); });
    reset(12,7,23,59,50);
    record(@"A",at(0),at(5),AUSForeground,NO);
    record(@"B",at(5),at(16),AUSForeground,NO);
    record(@"C",at(16),at(24),AUSForeground,NO);
    record(@"D",at(0),at(40),AUSBackground,NO);
    dispatch_sync(writer, ^{
        NSDictionary *days = [NSDictionary dictionaryWithContentsOfFile:fixture][AUSLeaders][@"days"];
        if (![days[@"2026-12-07"] isEqual:@{@"bid":@"A",@"seconds":@5}] || ![days[@"2026-12-08"] isEqual:@{@"bid":@"C",@"seconds":@8}]) exit(9);
    });
    base=[AUSCalendar() dateWithEra:1 year:2026 month:12 day:31 hour:23 minute:59 second:58 nanosecond:0];
    record(@"B",at(0),at(5),AUSForeground,NO);
    dispatch_sync(writer, ^{
        NSDictionary *history = [NSDictionary dictionaryWithContentsOfFile:fixture][AUSLeaders];
        if (![history[@"month"] isEqual:@"2027-01"] || ![history[@"days"] isEqual:@{@"2027-01-01":@{@"bid":@"B",@"seconds":@3}}]) exit(10);
    });
    reset(12,7,23,59,50);
    point(0,@"A"); point(2,@"A"); point(4,@"A"); point(6,@"A"); point(8,@"A");
    point(10,@"A"); point(12,@"A"); point(14,@"A"); point(16,@"A"); point(18,nil);
    point(20,@"A"); point(22,nil);
    record(@"A",at(8),at(12),AUSBackground,NO);
    record(@"A",at(22),at(22),AUSMemoryExit,NO);
    dispatch_sync(writer, ^{
        NSDictionary *days = [NSDictionary dictionaryWithContentsOfFile:fixture][@"__appHistory"][@"days"];
        NSDictionary *first = days[@"2026-12-07"][@"A"], *second = days[@"2026-12-08"][@"A"];
        if ([first[@"foreground"] intValue]!=10 || [first[@"background"] intValue]!=2 || [first[@"opens"] intValue]!=1 || [first[@"uses"] intValue]!=1) exit(11);
        if ([second[@"foreground"] intValue]!=10 || [second[@"background"] intValue]!=2 || [second[@"opens"] intValue]!=1 || [second[@"uses"] intValue]!=1 || [second[@"kills"] intValue]!=1) exit(12);
    });
    [[NSFileManager defaultManager] removeItemAtPath:@(dir) error:NULL];
    printf("PASS %d persisted counter checks\n",checks); return 0;
} }
