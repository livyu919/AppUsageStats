#import <Preferences/PSListController.h>
#import "AUSShared.h"

@interface AUSUsageListController : PSListController
@end

@implementation AUSUsageListController {
    UISegmentedControl *_period;
    NSDictionary *_records;
    NSString *_message;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"使用统计";
    _period = [[UISegmentedControl alloc] initWithItems:@[@"今日", @"本周", @"本月", @"累计"]];
    _period.selectedSegmentIndex = 0;
    [_period addTarget:self action:@selector(reloadUsage) forControlEvents:UIControlEventValueChanged];
    self.navigationItem.titleView = _period;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh target:self action:@selector(reloadUsage)];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadUsage];
}
- (void)reloadUsage {
    NSError *error = nil;
    NSData *data = [NSData dataWithContentsOfFile:@"/var/mobile/Library/Preferences/com.appusage.stats.plist" options:0 error:&error];
    id root = data ? [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:&error] : nil;
    _records = [root isKindOfClass:NSDictionary.class] ? root : nil;
    _message = nil;
    if (!data) {
        if ([error.domain isEqual:NSCocoaErrorDomain] && error.code == NSFileReadNoSuchFileError) _message = @"尚未生成统计文件";
        else _message = [NSString stringWithFormat:@"设置无法读取统计文件：%@", error.localizedDescription];
    } else if (!_records) _message = @"统计文件格式错误";
    _specifiers = nil;
    [self reloadSpecifiers];
}
- (NSArray *)specifiers {
    if (_specifiers) return _specifiers;
    _specifiers = [NSMutableArray array];
    NSInteger index = MAX(0, _period.selectedSegmentIndex);
    NSArray *fields = @[@"today", @"week", @"month", @"total"];
    NSArray *keyFields = @[@"dayKey", @"weekKey", @"monthKey"];
    NSArray *keys = AUSPeriodKeys(NSDate.date);
    NSMutableDictionary *times = [NSMutableDictionary dictionary];
    for (NSString *bid in _records) {
        NSDictionary *entry = _records[bid];
        if (![entry isKindOfClass:NSDictionary.class]) continue;
        NSNumber *amount = entry[fields[index]];
        if (![amount isKindOfClass:NSNumber.class] || !isfinite(amount.doubleValue) || amount.doubleValue <= 0) continue;
        if (index < 3 && ![entry[keyFields[index]] isEqual:keys[index]]) continue;
        times[bid] = amount;
    }
    NSArray *ids = [times.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        NSComparisonResult order = [times[b] compare:times[a]];
        return order == NSOrderedSame ? [a compare:b] : order;
    }];
    PSSpecifier *group = [PSSpecifier emptyGroupSpecifier];
    if (!ids.count) [group setProperty:_message ?: @"此周期暂无使用记录" forKey:@"footerText"];
    [_specifiers addObject:group];
    NSDateComponentsFormatter *formatter = [NSDateComponentsFormatter new];
    formatter.allowedUnits = NSCalendarUnitHour | NSCalendarUnitMinute | NSCalendarUnitSecond;
    formatter.unitsStyle = NSDateComponentsFormatterUnitsStyleAbbreviated;
    for (NSString *bid in ids) {
        PSSpecifier *row = [PSSpecifier preferenceSpecifierNamed:bid target:self set:NULL get:@selector(durationForRow:) detail:Nil cell:PSTitleValueCell edit:Nil];
        NSString *duration = [formatter stringFromTimeInterval:[times[bid] doubleValue]] ?: @"0 秒";
        [row setProperty:duration forKey:@"AUSDuration"];
        [_specifiers addObject:row];
    }
    return _specifiers;
}
- (id)durationForRow:(PSSpecifier *)row { return [row propertyForKey:@"AUSDuration"]; }
@end
