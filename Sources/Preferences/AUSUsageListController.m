#import <Preferences/PSListController.h>
#import "AUSShared.h"

@interface NSObject (AUSAppNames)
+ (id)applicationProxyForIdentifier:(NSString *)identifier;
- (NSString *)localizedName;
- (NSString *)applicationType;
- (NSArray *)appTags;
- (NSNumber *)genreID;
@end

@interface AUSUsageListController : PSViewController <UITableViewDataSource, UITableViewDelegate>
@end

@implementation AUSUsageListController {
    UITableView *_table;
    UISegmentedControl *_period;
    NSDictionary *_records, *_times;
    NSArray<NSString *> *_ids;
    NSMutableDictionary *_names;
    NSString *_message;
    NSTimeInterval _total, _averages[3], _categories[4];
    NSDateComponentsFormatter *_formatter;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"使用统计";
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    _period = [[UISegmentedControl alloc] initWithItems:@[@"今日", @"本周", @"本月", @"累计"]];
    _period.selectedSegmentIndex = 0;
    [_period addTarget:self action:@selector(updatePeriod) forControlEvents:UIControlEventValueChanged];
    _table = [[UITableView alloc] initWithFrame:CGRectMake(0, 0, 0, 0) style:UITableViewStyleInsetGrouped];
    _table.dataSource = self; _table.delegate = self;
    _table.allowsSelection = NO;
    _table.rowHeight = UITableViewAutomaticDimension;
    _table.estimatedRowHeight = 78;
    for (UIView *view in @[_period, _table]) { view.translatesAutoresizingMaskIntoConstraints = NO; [self.view addSubview:view]; }
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_period.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],
        [_period.leadingAnchor constraintEqualToAnchor:self.view.layoutMarginsGuide.leadingAnchor],
        [_period.trailingAnchor constraintEqualToAnchor:self.view.layoutMarginsGuide.trailingAnchor],
        [_table.topAnchor constraintEqualToAnchor:_period.bottomAnchor constant:8],
        [_table.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor], [_table.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [_table.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]]];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh target:self action:@selector(reloadUsage)];
    _names = [NSMutableDictionary dictionary];
    _formatter = [NSDateComponentsFormatter new];
    _formatter.allowedUnits = NSCalendarUnitHour | NSCalendarUnitMinute | NSCalendarUnitSecond;
    _formatter.maximumUnitCount = 2;
    _formatter.unitsStyle = NSDateComponentsFormatterUnitsStyleAbbreviated;
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self reloadUsage]; }
- (void)reloadUsage {
    NSError *error = nil;
    NSData *data = [NSData dataWithContentsOfFile:@"/var/mobile/Library/Preferences/com.appusage.stats.plist" options:0 error:&error];
    id root = data ? [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:&error] : nil;
    _records = [root isKindOfClass:NSDictionary.class] ? root : nil;
    _message = nil;
    if (!data) _message = ([error.domain isEqual:NSCocoaErrorDomain] && error.code == NSFileReadNoSuchFileError) ? @"尚未生成统计文件" : [NSString stringWithFormat:@"设置无法读取统计文件：%@",error.localizedDescription];
    else if (!_records) _message = @"统计文件格式错误";
    [self updatePeriod];
}
- (NSUInteger)categoryForID:(NSString *)bid {
    Class cls = NSClassFromString(@"LSApplicationProxy");
    id proxy = [cls respondsToSelector:@selector(applicationProxyForIdentifier:)] ? [cls applicationProxyForIdentifier:bid] : nil;
    if ([proxy respondsToSelector:@selector(applicationType)] && [[proxy applicationType] isEqual:@"System"]) return 2;
    NSString *key = bid.lowercaseString;
    if ([@[@"com.tencent.xin", @"com.tencent.mqq", @"ph.telegra.telegraph", @"net.whatsapp.whatsapp", @"com.hammerandchisel.discord", @"com.sina.weibo"] containsObject:key]) return 1;
    if ([@[@"tv.danmaku.bilianime", @"com.ss.iphone.ugc.aweme", @"com.tencent.ig", @"com.tencent.smoba", @"com.google.ios.youtube", @"com.spotify.client", @"com.netease.cloudmusic", @"com.tencent.qqmusic"] containsObject:key]) return 0;
    id genre = [proxy respondsToSelector:@selector(genreID)] ? [proxy valueForKey:@"genreID"] : nil;
    NSInteger code = [genre respondsToSelector:@selector(integerValue)] ? [genre integerValue] : 0;
    if (code == 6005) return 1;
    if (code == 6014 || code == 6011 || code == 6016 || (code >= 7001 && code <= 7019)) return 0;
    return 3;
}
- (void)updatePeriod {
    NSInteger index = MAX(0, _period.selectedSegmentIndex);
    NSArray *fields = @[@"today", @"week", @"month", @"total"];
    NSArray *keyFields = @[@"dayKey", @"weekKey", @"monthKey"];
    NSDate *now = NSDate.date;
    NSArray *keys = AUSPeriodKeys(now);
    NSDateComponents *day = [AUSCalendar() components:NSCalendarUnitWeekday | NSCalendarUnitDay fromDate:now];
    memset(_averages, 0, sizeof(_averages));
    memset(_categories, 0, sizeof(_categories));
    NSMutableDictionary *times = [NSMutableDictionary dictionary];
    _total = 0;
    for (NSString *bid in _records) {
        NSDictionary *entry = _records[bid];
        if (![entry isKindOfClass:NSDictionary.class]) continue;
        for (NSUInteger i = 0; i < 3; i++) {
            NSNumber *n = entry[fields[i]];
            if ([entry[keyFields[i]] isEqual:keys[i]] && [n isKindOfClass:NSNumber.class] && isfinite(n.doubleValue) && n.doubleValue > 0) _averages[i] += n.doubleValue;
        }
        NSNumber *amount = entry[fields[index]];
        if (![amount isKindOfClass:NSNumber.class] || !isfinite(amount.doubleValue) || amount.doubleValue <= 0) continue;
        if (index < 3 && ![entry[keyFields[index]] isEqual:keys[index]]) continue;
        times[bid] = amount; _total += amount.doubleValue;
        _categories[[self categoryForID:bid]] += amount.doubleValue;
    }
    _averages[1] /= (day.weekday + 5) % 7 + 1;
    _averages[2] /= MAX(1, day.day);
    _times = times;
    _ids = [times.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        NSComparisonResult order = [times[b] compare:times[a]];
        return order == NSOrderedSame ? [a compare:b] : order;
    }];
    [_table reloadData];
}
- (NSString *)nameForID:(NSString *)bid {
    if (!_names[bid]) {
        Class cls = NSClassFromString(@"LSApplicationProxy");
        id app = [cls respondsToSelector:@selector(applicationProxyForIdentifier:)] ? [cls applicationProxyForIdentifier:bid] : nil;
        NSString *name = [app respondsToSelector:@selector(localizedName)] ? [app localizedName] : nil;
        _names[bid] = name.length ? name : bid;
    }
    return _names[bid];
}
static UILabel *UsageLabel(NSString *text, UIFontTextStyle style, UIColor *color) {
    UILabel *label = [UILabel new]; label.text = text;
    label.font = [UIFont preferredFontForTextStyle:style]; label.adjustsFontForContentSizeCategory = YES;
    label.textColor = color; label.numberOfLines = 0; return label;
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return _message ? 1 : 3; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return _message ? 1 : section == 0 ? 3 : section == 1 ? 4 : _ids.count; }
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section { return _message ? nil : @[@"近期使用时间", @"分类使用时长", @"使用最多的应用"][section]; }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if (_message) return nil;
    if (section == 0) return @"日均按本周一或本月 1 日至今天的天数计算，含今天。";
    return section == 2 && !_ids.count ? @"此周期暂无使用记录" : nil;
}
static UIColor *RankColor(NSUInteger rank) {
    return @[UIColor.systemIndigoColor, UIColor.systemTealColor, UIColor.systemOrangeColor, UIColor.systemGrayColor][MIN(rank, 3)];
}
- (UIView *)distributionBar {
    UIStackView *bar = [UIStackView new];
    bar.axis = UILayoutConstraintAxisHorizontal;
    bar.clipsToBounds = YES;
    bar.layer.cornerRadius = 7;
    [bar.heightAnchor constraintEqualToConstant:14].active = YES;
    NSUInteger count = MIN(_ids.count, 4);
    for (NSUInteger index = 0; index < count; index++) {
        UIView *segment = [UIView new];
        segment.backgroundColor = RankColor(index);
        [bar addArrangedSubview:segment];
        // The last segment takes the remaining width, including all lower ranks.
        if (index + 1 < count) {
            CGFloat fraction = [_times[_ids[index]] doubleValue] / _total;
            [segment.widthAnchor constraintEqualToAnchor:bar.widthAnchor multiplier:fraction].active = YES;
        }
    }
    return bar;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIStackView *stack = [UIStackView new]; stack.axis = UILayoutConstraintAxisVertical; stack.spacing = 6;
    stack.translatesAutoresizingMaskIntoConstraints = NO; [cell.contentView addSubview:stack];
    UILayoutGuide *margin = cell.contentView.layoutMarginsGuide;
    [NSLayoutConstraint activateConstraints:@[[stack.leadingAnchor constraintEqualToAnchor:margin.leadingAnchor], [stack.trailingAnchor constraintEqualToAnchor:margin.trailingAnchor], [stack.topAnchor constraintEqualToAnchor:margin.topAnchor constant:4], [stack.bottomAnchor constraintEqualToAnchor:margin.bottomAnchor constant:-4]]];
    if (_message) {
        [stack addArrangedSubview:UsageLabel(_message, UIFontTextStyleBody, UIColor.secondaryLabelColor)];
    } else if (path.section < 2) {
        BOOL summary = path.section == 0;
        NSArray *titles = summary ? @[@"今日使用时长", @"本周日均", @"本月日均"] : @[@"游戏影音", @"通讯社交", @"系统应用", @"其他"];
        NSTimeInterval value = summary ? _averages[path.row] : _categories[path.row];
        stack.axis = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory) ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
        UILabel *title = UsageLabel(titles[path.row], UIFontTextStyleBody, UIColor.labelColor);
        UILabel *amount = UsageLabel(value >= 1 ? [_formatter stringFromTimeInterval:value] : (value > 0 ? @"不足 1 秒" : @"0 秒"), UIFontTextStyleBody, UIColor.secondaryLabelColor);
        if (stack.axis == UILayoutConstraintAxisHorizontal) amount.textAlignment = NSTextAlignmentRight;
        [stack addArrangedSubview:title]; [stack addArrangedSubview:amount];
    } else {
        NSString *bid = _ids[path.row];
        double seconds = [_times[bid] doubleValue], share = seconds / _total;
        UILabel *name = UsageLabel([self nameForID:bid], UIFontTextStyleHeadline, UIColor.labelColor);
        NSMutableAttributedString *title = [[NSMutableAttributedString alloc] initWithString:@"●  " attributes:@{NSForegroundColorAttributeName:RankColor(path.row)}];
        [title appendAttributedString:[[NSAttributedString alloc] initWithString:name.text]];
        name.accessibilityLabel = name.text;
        name.attributedText = title;
        [stack addArrangedSubview:name];
        NSString *detail = [NSString stringWithFormat:@"%@ · %@", [_formatter stringFromTimeInterval:seconds] ?: @"0 秒", [NSNumberFormatter localizedStringFromNumber:@(share) numberStyle:NSNumberFormatterPercentStyle]];
        [stack addArrangedSubview:UsageLabel(detail, UIFontTextStyleFootnote, UIColor.secondaryLabelColor)];
    }
    return cell;
}
@end
