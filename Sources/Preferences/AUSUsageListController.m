#import <Preferences/PSListController.h>
#import "AUSUnplugDay.h"
#import "AUSAppDuration.h"
#import <notify.h>
@interface UIImage (AUSIcons)
+ (UIImage *)_applicationIconImageForBundleIdentifier:(NSString *)identifier format:(NSInteger)format scale:(CGFloat)scale;
@end

@interface NSObject (AUSAppNames)
+ (id)applicationProxyForIdentifier:(NSString *)identifier;
- (NSString *)localizedName;
- (NSString *)applicationType;
- (NSArray *)appTags;
- (NSNumber *)genreID;
@end

static NSString *const AUSStatsFile = @"/var/mobile/Library/Preferences/com.appusage.stats.plist";

static NSString *AUSMinuteSecond(double seconds) {
    if (!isfinite(seconds) || seconds <= 0) return @"0 分钟 0 秒";
    NSInteger total = (NSInteger)floor(seconds);
    return [NSString stringWithFormat:@"%ld 分钟 %ld 秒", (long)(total / 60), (long)(total % 60)];
}

static NSString *AUSUnplugDuration(double seconds) {
    if (!isfinite(seconds) || seconds <= 0) return AUSMinuteSecond(0);
    if (seconds < 60) return @"不足 1 分钟";
    double minutes = floor(seconds / 60);
    if (minutes < 60) return [NSString stringWithFormat:@"%.0f 分钟", minutes];
    return [NSString stringWithFormat:@"%.0f 小时 %.0f 分钟", floor(minutes / 60), fmod(minutes, 60)];
}

static NSString *AUSAppName(NSString *bid) {
    Class cls = NSClassFromString(@"LSApplicationProxy");
    id app = [cls respondsToSelector:@selector(applicationProxyForIdentifier:)] ? [cls applicationProxyForIdentifier:bid] : nil;
    NSString *name = [app respondsToSelector:@selector(localizedName)] ? [app localizedName] : nil;
    return name.length ? name : bid;
}

static NSDictionary *AUSHistoryDays(NSDictionary *root, NSString *month) {
    NSDictionary *history = root[@"__appHistory"];
    if (![history isKindOfClass:NSDictionary.class] || ![history[@"month"] isEqual:month]) return nil;
    NSDictionary *days = history[@"days"];
    return [days isKindOfClass:NSDictionary.class] ? days : nil;
}

static NSString *AUSBatteryDropText(NSDictionary *record) {
    if (![record isKindOfClass:NSDictionary.class]) record = nil;
    NSString *(^amount)(NSString *, NSString *) = ^NSString *(NSString *samples, NSString *points) {
        if ([record[samples] integerValue] <= 0) return @"暂无记录";
        return [NSString stringWithFormat:@"%ld%%", (long)[record[points] integerValue]];
    };
    if ([record[@"batteryDropSamples"] integerValue] <= 0 && [record[@"bgDropSamples"] integerValue] <= 0)
        return @"整机掉电：暂无记录";
    return [NSString stringWithFormat:@"整机掉电　前台 %@ · 后台 %@", amount(@"batteryDropSamples", @"batteryDropPoints"), amount(@"bgDropSamples", @"bgDropPoints")];
}

#import "AUSHistorySort.h"

@interface AUSAppHistoryController : UITableViewController
@end

@implementation AUSAppHistoryController {
    UISegmentedControl *_scope;
    NSString *_month;
    NSDictionary *_days, *_totals;
    NSArray<NSString *> *_ids;
    NSCache *_icons;
    NSInteger _day, _weekStart, _monthLength;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"应用历史明细";
    _scope = [[UISegmentedControl alloc] initWithItems:@[@"日", @"月内周", @"月"]];
    _scope.selectedSegmentIndex = 0;
    [_scope addTarget:self action:@selector(updatePeriod) forControlEvents:UIControlEventValueChanged];
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.tableView.bounds.size.width, 52)];
    _scope.frame = CGRectMake(16, 8, MAX(0, header.bounds.size.width - 32), MAX(0, header.bounds.size.height - 16));
    _scope.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [header addSubview:_scope];
    self.tableView.tableHeaderView = header;
    self.tableView.allowsSelection = NO;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 88;
    for (NSString *event in @[UIApplicationDidBecomeActiveNotification, UIApplicationSignificantTimeChangeNotification]) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(historyTimeChanged:) name:event object:nil];
    }
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadHistory];
}
- (void)historyTimeChanged:(NSNotification *)notification { [self reloadHistory]; }
- (void)reloadHistory {
    NSDate *now = NSDate.date;
    NSCalendar *calendar = AUSCalendar();
    NSString *month = AUSPeriodKeys(now)[2];
    _monthLength = [calendar rangeOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitMonth forDate:now].length;
    if (![_month isEqual:month]) {
        _day = [calendar component:NSCalendarUnitDay fromDate:now];
        _weekStart = 1 + 7 * ((_day - 1) / 7);
    }
    _month = month;
    NSDictionary *root = [NSDictionary dictionaryWithContentsOfFile:AUSStatsFile];
    _days = AUSHistoryDays(root, month);
    [self updatePeriod];
}
- (NSString *)periodTitleFrom:(NSInteger)start weekly:(BOOL)weekly {
    if (weekly) return [NSString stringWithFormat:@"%ld–%ld 日", (long)start, (long)MIN(start + 6, _monthLength)];
    return [NSString stringWithFormat:@"%@-%02ld", _month, (long)start];
}
- (void)updatePeriod {
    NSInteger mode = _scope.selectedSegmentIndex;
    BOOL weekly = mode == 1;
    NSInteger first = 1, last = _monthLength;
    self.navigationItem.rightBarButtonItem = nil;
    if (mode != 2) {
        first = weekly ? _weekStart : _day;
        last = weekly ? MIN(first + 6, _monthLength) : first;
        NSMutableArray *choices = [NSMutableArray array];
        __weak typeof(self) weakSelf = self;
        for (NSInteger start = 1; start <= _monthLength; start += weekly ? 7 : 1) {
            UIAction *action = [UIAction actionWithTitle:[self periodTitleFrom:start weekly:weekly] image:nil identifier:nil handler:^(UIAction *item) {
                AUSAppHistoryController *controller = weakSelf;
                if (!controller) return;
                if (weekly) controller->_weekStart = start;
                else controller->_day = start;
                [controller updatePeriod];
            }];
            action.state = start == first ? UIMenuElementStateOn : UIMenuElementStateOff;
            [choices addObject:action];
        }
        NSString *title = weekly ? @"选择周" : @"选择日期";
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:title menu:[UIMenu menuWithTitle:_month children:choices]];
    }
    NSMutableDictionary *totals = [NSMutableDictionary dictionary];
    NSArray *fields = @[@"foreground", @"background", @"playback", @"opens", @"uses", @"kills", @"batteryDropSamples", @"batteryDropPoints", @"bgDropSamples", @"bgDropPoints"];
    for (NSInteger day = first; day <= last; day++) {
        NSDictionary *entries = _days[[self periodTitleFrom:day weekly:NO]];
        if (![entries isKindOfClass:NSDictionary.class]) continue;
        for (NSString *bid in entries) {
            if (!bid.length || [bid hasPrefix:@"__"]) continue;
            NSDictionary *record = entries[bid];
            if (![record isKindOfClass:NSDictionary.class]) continue;
            NSMutableDictionary *sum = totals[bid] ?: [NSMutableDictionary dictionary];
            for (NSString *field in fields) {
                NSNumber *value = record[field];
                if (![value isKindOfClass:NSNumber.class] || !isfinite(value.doubleValue) || value.doubleValue < 0) continue;
                sum[field] = @([sum[field] doubleValue] + value.doubleValue);
            }
            if (sum.count) totals[bid] = sum;
        }
    }
    _totals = totals;
    _ids = [totals.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        return AUSCompareHistoryIDs(a, b, totals, _days ?: @{});
    }];
    [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return MAX(1, (NSInteger)_ids.count); }
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    if (_scope.selectedSegmentIndex == 0) return [self periodTitleFrom:_day weekly:NO];
    if (_scope.selectedSegmentIndex == 1) return [NSString stringWithFormat:@"%@ · %@", _month, [self periodTitleFrom:_weekStart weekly:YES]];
    return _month;
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    return @"打开次数（opens）每进入前台记一次。使用次数（uses）只计产生前台时长的会话，按会话开始日归属。回收次数（kills）只计已确认的内存回收。";
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"appHistory"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"appHistory"];
    UIListContentConfiguration *content = [cell defaultContentConfiguration];
    if (_ids.count) {
        NSString *bid = _ids[path.row];
        NSDictionary *sum = _totals[bid];
        UIImage *image = [_icons objectForKey:bid];
        if (!image && [UIImage respondsToSelector:@selector(_applicationIconImageForBundleIdentifier:format:scale:)]) image = [UIImage _applicationIconImageForBundleIdentifier:bid format:0 scale:self.traitCollection.displayScale];
        if (!_icons) { _icons = [NSCache new]; _icons.countLimit = 128; }
        if (image) [_icons setObject:image forKey:bid];
        content.image = image ?: [UIImage systemImageNamed:@"app"];
        content.imageProperties.maximumSize = CGSizeMake(40, 40);
        content.text = AUSAppName(bid);
        content.secondaryTextProperties.numberOfLines = 0;
        content.secondaryText = [NSString stringWithFormat:@"前台 %@ · 后台 %@\n打开 %.0f 次 · 使用 %.0f 次 · 回收 %.0f 次", AUSAppDuration([sum[@"foreground"] doubleValue]), AUSAppDuration([sum[@"background"] doubleValue]), [sum[@"opens"] doubleValue], [sum[@"uses"] doubleValue], [sum[@"kills"] doubleValue]];
        if (sum[@"playback"]) content.secondaryText = [content.secondaryText stringByAppendingFormat:@"\n播放时长 %@", AUSMinuteSecond([sum[@"playback"] doubleValue])];
        content.secondaryText = [content.secondaryText stringByAppendingFormat:@"\n%@", AUSBatteryDropText(sum)];
    } else {
        content.text = @"此周期暂无应用历史记录";
    }
    cell.contentConfiguration = content;
    return cell;
}
@end

@interface AUSUsageListController : PSViewController <UITableViewDataSource, UITableViewDelegate>
@end

@implementation AUSUsageListController {
    BOOL _recentApps;
    UITableView *_table;
    PSListController *_switchPreferences;
    PSSpecifier *_enabledSpecifier;
    NSDictionary *_records, *_times, *_plays, *_todayHistory;
    NSString *_displayDay;
    NSArray<NSString *> *_ids;
    NSMutableDictionary *_names;
    NSString *_message;
    NSTimeInterval _total, _averages[5], _categories[4];
    NSString *_unpluggedDetail;
    NSDateComponentsFormatter *_formatter;
    UIBarButtonItem *_clear;
    int _ok, _fail;
    NSUInteger _generation;
    NSCache *_icons;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = _recentApps ? @"近期使用应用" : @"应用使用记录";
    _switchPreferences = [NSClassFromString(@"AUSRootListController") new];
    for (PSSpecifier *item in [_switchPreferences specifiers]) {
        if ([[item propertyForKey:@"key"] isEqual:@"Enabled"]) { _enabledSpecifier = item; break; }
    }
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    _table = [[UITableView alloc] initWithFrame:CGRectMake(0, 0, 0, 0) style:UITableViewStyleInsetGrouped];
    _table.dataSource = self; _table.delegate = self;
    _table.rowHeight = UITableViewAutomaticDimension;
    _table.estimatedRowHeight = 78;
    _table.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_table];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_table.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [_table.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor], [_table.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [_table.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]]];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh target:self action:@selector(reloadUsage)];
    _icons = [NSCache new]; _icons.countLimit = 128;
    if (!_recentApps) {
    _clear = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemTrash target:self action:@selector(confirmClear)];
    for (NSString *event in @[NSCalendarDayChangedNotification, UIApplicationSignificantTimeChangeNotification, UIApplicationDidBecomeActiveNotification]) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(usageDateChanged:) name:event object:nil];
    }
    _clear.accessibilityLabel = @"清除近期使用时间";
    self.navigationItem.rightBarButtonItems = @[self.navigationItem.rightBarButtonItem, _clear];
    _ok = _fail = -1;
    __weak typeof(self) weakSelf = self;
    notify_register_dispatch("com.test.appusagestats/resetOK", &_ok, dispatch_get_main_queue(), ^(int t){ [weakSelf finishClear:nil]; });
    notify_register_dispatch("com.test.appusagestats/resetFailed", &_fail, dispatch_get_main_queue(), ^(int t){ [weakSelf finishClear:@"保存失败，请刷新后重试。"]; });
    }
    _names = [NSMutableDictionary dictionary];
    _formatter = [NSDateComponentsFormatter new];
    _formatter.allowedUnits = NSCalendarUnitHour | NSCalendarUnitMinute | NSCalendarUnitSecond;
    _formatter.maximumUnitCount = 2;
    _formatter.unitsStyle = NSDateComponentsFormatterUnitsStyleAbbreviated;
}
- (void)usageDateChanged:(__unused NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{ if (self.viewIfLoaded.window) [self reloadUsage]; });
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self reloadUsage]; }
- (void)dealloc { if (_clear && _ok >= 0) notify_cancel(_ok); if (_clear && _fail >= 0) notify_cancel(_fail); }
- (void)finishClear:(NSString *)error {
    if (_clear.enabled) return;
    _clear.enabled = YES;
    [self reloadUsage];
    if (!error || !self.view.window) return;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"未确认清除结果" message:error preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)confirmClear {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"清除近期使用时间？" message:@"今日、本周、本月时长、今日播放时长、后台时长和今日打开次数将归零，今日分类和应用排行也会清空。保留历史累计，此操作不可撤销。" preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"清除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action){
        self->_clear.enabled = NO;
        NSUInteger request = ++self->_generation;
        CFStringRef domain = CFSTR("com.test.appusagestats");
        CFPreferencesSetAppValue(CFSTR("PendingReset"), (__bridge CFDateRef)NSDate.date, domain);
        if (!CFPreferencesAppSynchronize(domain) || notify_post("com.test.appusagestats/reset") != NOTIFY_STATUS_OK) { [self finishClear:@"未能发送清除请求。"]; return; }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 7*NSEC_PER_SEC), dispatch_get_main_queue(), ^{ if (self->_generation == request) [self finishClear:@"未收到采集器回执，请确认已重新载入 SpringBoard 并刷新查看。"]; });
    }]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)reloadUsage {
    NSError *error = nil;
    NSData *data = [NSData dataWithContentsOfFile:AUSStatsFile options:0 error:&error];
    id root = data ? [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:&error] : nil;
    _records = [root isKindOfClass:NSDictionary.class] ? root : nil;
    _message = nil;
    if (!data) _message = ([error.domain isEqual:NSCocoaErrorDomain] && error.code == NSFileReadNoSuchFileError) ? @"尚未生成统计文件" : [NSString stringWithFormat:@"设置无法读取统计文件：%@",error.localizedDescription];
    else if (!_records) _message = @"统计文件格式错误";
    [self updateUsageSummary];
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
- (void)updateUsageSummary {
    NSArray *fields = @[@"today", @"week", @"month"];
    NSArray *keyFields = @[@"dayKey", @"weekKey", @"monthKey"];
    NSDate *now = NSDate.date;
    NSArray *keys = AUSPeriodKeys(now);
    _displayDay = keys[0];
    NSDictionary *today = AUSHistoryDays(_records, keys[2])[_displayDay];
    _todayHistory = [today isKindOfClass:NSDictionary.class] ? today : nil;
    NSDateComponents *day = [AUSCalendar() components:NSCalendarUnitWeekday | NSCalendarUnitDay fromDate:now];
    NSDictionary *session = _records[@"__unplugSession"];
    _unpluggedDetail = @"暂无拔线记录\n电量达到 30% 后拔线，前 10 秒不计入使用时长。";
    if ([session isKindOfClass:NSDictionary.class]) {
        NSDate *start = session[@"start"];
        NSNumber *seconds = session[@"seconds"];
        if ([start isKindOfClass:NSDate.class] && [seconds isKindOfClass:NSNumber.class] && isfinite(seconds.doubleValue) && seconds.doubleValue >= 0) {
            NSString *when = [NSDateFormatter localizedStringFromDate:start dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle];
            _unpluggedDetail = [NSString stringWithFormat:@"本次拔线后亮屏使用 %@\n充电前电量 %@\n本次拔线后显示电量 %@\n最近一次拔线 %@", AUSUnplugDuration(AUSUnplugSeconds(session, AUSUnplugBoundary(now))), AUSBatteryPercentage(session[AUSChargeStartLevelKey]), AUSBatteryPercentage(session[@"batteryLevel"]), when];
        }
    }
    memset(_averages, 0, sizeof(_averages));
    memset(_categories, 0, sizeof(_categories));
    NSMutableDictionary *times = [NSMutableDictionary dictionary];
    NSMutableDictionary *plays = [NSMutableDictionary dictionary];
    _total = 0;
    for (NSString *bid in _records) {
        if ([bid hasPrefix:@"__"]) continue;
        NSDictionary *entry = _records[bid];
        if (![entry isKindOfClass:NSDictionary.class]) continue;
        for (NSUInteger i = 0; i < 3; i++) {
            NSNumber *n = entry[fields[i]];
            if (i > 0 && [entry[keyFields[i]] isEqual:keys[i]] && [n isKindOfClass:NSNumber.class] && isfinite(n.doubleValue) && n.doubleValue > 0) _averages[i] += n.doubleValue;
        }
        NSNumber *play = entry[@"playToday"];
        BOOL hasPlayback = [entry[@"playDay"] isEqual:keys[0]] && [play isKindOfClass:NSNumber.class] && isfinite(play.doubleValue) && play.doubleValue > 0;
        if (hasPlayback) plays[bid] = play;
        NSNumber *amount = entry[@"today"];
        if (![entry[@"dayKey"] isEqual:keys[0]] || ![amount isKindOfClass:NSNumber.class] || !isfinite(amount.doubleValue) || amount.doubleValue <= 0) {
            BOOL background = [entry[@"bgDay"] isEqual:keys[0]] && [entry[@"bgToday"] doubleValue] > 0;
            BOOL reclaimed = [entry[@"killDay"] isEqual:keys[0]] && [entry[@"killToday"] integerValue] > 0;
            if (!background && !reclaimed && !hasPlayback) continue;
            amount = @0;
        }
        times[bid] = amount; _total += amount.doubleValue;
        _categories[[self categoryForID:bid]] += amount.doubleValue;
    }
    NSDictionary *displayDays = AUSHistoryDays(_records, keys[2]);
    _averages[0] = [displayDays[keys[0]][@"display"] doubleValue];
    for (NSString *dayKey in displayDays) {
        NSDictionary *parts = displayDays[dayKey];
        if (![parts isKindOfClass:NSDictionary.class]) continue;
        NSDateFormatter *parser = [NSDateFormatter new];
        parser.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        parser.calendar = AUSCalendar(); parser.timeZone = NSTimeZone.localTimeZone; parser.dateFormat = @"yyyy-MM-dd";
        NSDate *date = [parser dateFromString:dayKey];
        if (!date) continue;
        NSArray *period = AUSPeriodKeys(date);
        double value = [parts[@"display"] doubleValue];
        if ([period[1] isEqual:keys[1]]) _averages[1] += value;
        if ([period[2] isEqual:keys[2]]) _averages[2] += value;
    }
    _averages[3] = _averages[1] / ((day.weekday + 5) % 7 + 1);
    _averages[4] = _averages[2] / MAX(1, day.day);
    _times = times; _plays = plays;
    _ids = [times.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        NSComparisonResult order = [times[b] compare:times[a]];
        return order == NSOrderedSame ? [a compare:b] : order;
    }];
    [_table reloadData];
}
- (NSString *)nameForID:(NSString *)bid {
    if (!_names[bid]) {
        _names[bid] = AUSAppName(bid);
    }
    return _names[bid];
}
static UILabel *UsageLabel(NSString *text, UIFontTextStyle style, UIColor *color) {
    UILabel *label = [UILabel new]; label.text = text;
    label.font = [UIFont preferredFontForTextStyle:style]; label.adjustsFontForContentSizeCategory = YES;
    label.textColor = color; label.numberOfLines = 0; return label;
}
- (void)toggleCollection:(UISwitch *)sender {
    [_switchPreferences setPreferenceValue:@(sender.on) specifier:_enabledSpecifier];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return _recentApps ? 1 : (_message ? 2 : 3); }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    if (_recentApps) return _message ? 1 : _ids.count;
    if (section == 0) return 3;
    if (_message) return 1;
    return section == 1 ? 6 : 4;
}
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    if (_recentApps) return _message ? nil : [NSString stringWithFormat:@"今日 · %lu 个应用", (unsigned long)_ids.count];
    if (_message || section == 0) return nil;
    return section == 1 ? @"近期使用时间" : @"今日 · 分类使用时长";
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if (_message) return nil;
    if (section == 1) return @"日均按本周一或本月 1 日至今天的天数计算，含今天。";
    return _recentApps ? (_ids.count ? @"按今日前台使用时长排序" : @"今日暂无应用记录") : nil;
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
- (NSIndexPath *)tableView:(UITableView *)table willSelectRowAtIndexPath:(NSIndexPath *)path {
    return !_recentApps && path.section == 0 && path.row > 0 ? path : nil;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (path.row == 1) {
        UITableViewController *history = [[AUSAppHistoryController alloc] initWithStyle:UITableViewStyleInsetGrouped];
        [self.navigationController pushViewController:history animated:YES];
    } else if (path.row == 2) {
        AUSUsageListController *apps = [AUSUsageListController new];
        apps->_recentApps = YES;
        [self.navigationController pushViewController:apps animated:YES];
    }
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    if (!_recentApps && path.section == 0 && path.row > 0) {
        BOOL history = path.row == 1;
        UIListContentConfiguration *content = [cell defaultContentConfiguration];
        content.text = history ? @"应用历史明细" : @"近期使用应用";
        content.secondaryText = history ? @"按日、周、月查看" : @"查看今日使用、耗电与播放时长";
        content.image = [UIImage systemImageNamed:history ? @"calendar" : @"square.grid.2x2"];
        cell.contentConfiguration = content;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    if (!_recentApps && path.section == 0) {
        cell.textLabel.text = @"统计应用使用时长";
        UISwitch *toggle = [UISwitch new];
        toggle.accessibilityLabel = cell.textLabel.text;
        toggle.enabled = _enabledSpecifier != nil;
        if (_enabledSpecifier) toggle.on = [[_switchPreferences readPreferenceValue:_enabledSpecifier] boolValue];
        [toggle addTarget:self action:@selector(toggleCollection:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
        return cell;
    }
    UIStackView *stack = [UIStackView new]; stack.axis = UILayoutConstraintAxisVertical; stack.spacing = 6;
    stack.translatesAutoresizingMaskIntoConstraints = NO; [cell.contentView addSubview:stack];
    UILayoutGuide *margin = cell.contentView.layoutMarginsGuide;
    [NSLayoutConstraint activateConstraints:@[[stack.leadingAnchor constraintEqualToAnchor:margin.leadingAnchor], [stack.trailingAnchor constraintEqualToAnchor:margin.trailingAnchor], [stack.topAnchor constraintEqualToAnchor:margin.topAnchor constant:4], [stack.bottomAnchor constraintEqualToAnchor:margin.bottomAnchor constant:-4]]];
    if (_message) {
        [stack addArrangedSubview:UsageLabel(_message, UIFontTextStyleBody, UIColor.secondaryLabelColor)];
    } else if (path.section == 1 && path.row == 0) {
        [stack addArrangedSubview:UsageLabel(@"充电使用记录", UIFontTextStyleBody, UIColor.labelColor)];
        [stack addArrangedSubview:UsageLabel(_unpluggedDetail, UIFontTextStyleFootnote, UIColor.secondaryLabelColor)];
        NSDictionary *off = _records[@"__screenOff"];
        NSString *duration = off[@"cycle"] ? [NSString stringWithFormat:@"本轮拔线后息屏时长  %@", AUSMinuteSecond([off[@"seconds"] doubleValue])] : @"本轮拔线后息屏时长  等待拔线";
        [stack addArrangedSubview:UsageLabel(duration, UIFontTextStyleFootnote, UIColor.secondaryLabelColor)];
    } else if (!_recentApps) {
        BOOL summary = path.section == 1;
        NSArray *titles = summary ? @[@"今日使用时长", @"本周累计", @"本月累计", @"本周日均", @"本月日均"] : @[@"游戏影音", @"通讯社交", @"系统应用", @"其他"];
        NSInteger index = summary ? path.row - 1 : path.row;
        NSTimeInterval value = summary ? _averages[index] : _categories[index];
        stack.axis = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory) ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
        UILabel *title = UsageLabel(titles[index], UIFontTextStyleBody, UIColor.labelColor);
        UILabel *amount = UsageLabel(value >= 1 ? [_formatter stringFromTimeInterval:value] : (value > 0 ? @"不足 1 秒" : @"0 秒"), UIFontTextStyleBody, UIColor.secondaryLabelColor);
        if (stack.axis == UILayoutConstraintAxisHorizontal) amount.textAlignment = NSTextAlignmentRight;
        [stack addArrangedSubview:title]; [stack addArrangedSubview:amount];
    } else {
        NSString *bid = _ids[path.row];
        double seconds = [_times[bid] doubleValue], share = _total > 0 ? seconds / _total : 0;
        UILabel *name = UsageLabel([self nameForID:bid], UIFontTextStyleHeadline, UIColor.labelColor);
        stack.axis = UILayoutConstraintAxisHorizontal; stack.alignment = UIStackViewAlignmentTop; stack.spacing = 12;
        UIImage *image = [_icons objectForKey:bid];
        if (!image && [UIImage respondsToSelector:@selector(_applicationIconImageForBundleIdentifier:format:scale:)]) image = [UIImage _applicationIconImageForBundleIdentifier:bid format:0 scale:self.traitCollection.displayScale];
        if (image) [_icons setObject:image forKey:bid];
        UIImageView *icon = [[UIImageView alloc] initWithImage:image ?: [UIImage systemImageNamed:@"app"]];
        icon.contentMode = UIViewContentModeScaleAspectFit; icon.isAccessibilityElement = NO;
        [icon.widthAnchor constraintEqualToConstant:40].active = YES; [icon.heightAnchor constraintEqualToConstant:40].active = YES;
        [stack addArrangedSubview:icon];
        UIStackView *text = [UIStackView new]; text.axis = UILayoutConstraintAxisVertical; text.spacing = 4;
        [stack addArrangedSubview:text]; [text addArrangedSubview:name];
        NSString *detail = [NSString stringWithFormat:@"前台 %@ · 占比 %@", AUSAppDuration(seconds), [NSNumberFormatter localizedStringFromNumber:@(share) numberStyle:NSNumberFormatterPercentStyle]];
        NSDictionary *entry = _records[bid];
        NSNumber *count = entry[@"openToday"];
        NSInteger opens = [entry[@"openDay"] isEqual:_displayDay] && [count isKindOfClass:NSNumber.class] ? count.integerValue : 0;
        detail = [detail stringByAppendingFormat:@" · 今日打开 %ld 次", (long)opens];
        [text addArrangedSubview:UsageLabel(detail, UIFontTextStyleFootnote, UIColor.secondaryLabelColor)];
        double bg = [entry[@"bgDay"] isEqual:_displayDay] ? [entry[@"bgToday"] doubleValue] : 0;
        [text addArrangedSubview:UsageLabel([NSString stringWithFormat:@"今日后台时长 %@", AUSAppDuration(bg)], UIFontTextStyleFootnote, UIColor.secondaryLabelColor)];
        NSInteger kills = [entry[@"killDay"] isEqual:_displayDay] ? [entry[@"killToday"] integerValue] : 0;
        [text addArrangedSubview:UsageLabel([NSString stringWithFormat:@"今日系统回收后台 %ld 次（内存）", (long)kills], UIFontTextStyleFootnote, UIColor.secondaryLabelColor)];
        [text addArrangedSubview:UsageLabel(AUSBatteryDropText(_todayHistory[bid]), UIFontTextStyleFootnote, UIColor.secondaryLabelColor)];
        double play = [_plays[bid] doubleValue];
        if (play > 0) {
            UIImageView *note = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"music.note"]];
            note.contentMode = UIViewContentModeScaleAspectFit; note.tintColor = UIColor.secondaryLabelColor;
            UIStackView *row = [UIStackView new]; row.axis = UILayoutConstraintAxisHorizontal; row.spacing = 4; row.alignment = UIStackViewAlignmentCenter;
            [row addArrangedSubview:note];
            [row addArrangedSubview:UsageLabel([NSString stringWithFormat:@"播放时长 %@", [_formatter stringFromTimeInterval:play] ?: @"0 秒"], UIFontTextStyleFootnote, UIColor.secondaryLabelColor)];
            [text addArrangedSubview:row];
        }
    }
    return cell;
}
@end
