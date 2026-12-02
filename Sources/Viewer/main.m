#import <UIKit/UIKit.h>
#import <notify.h>
#import <math.h>
#import "AUSShared.h"

@interface NSObject (AUSRegisteredViewer)
+ (id)applicationProxyForIdentifier:(NSString *)identifier;
- (NSURL *)dataContainerURL;
@end
static NSURL *RegisteredContainer(void) {
    Class cls = NSClassFromString(@"LSApplicationProxy");
    id proxy = [cls respondsToSelector:@selector(applicationProxyForIdentifier:)] ? [cls applicationProxyForIdentifier:NSBundle.mainBundle.bundleIdentifier] : nil;
    return [proxy respondsToSelector:@selector(dataContainerURL)] ? [proxy dataContainerURL] : nil;
}
static NSURL *SnapshotURL(NSURL *registered, NSURL *support) {
    NSURL *dir = registered.isFileURL ? [registered URLByAppendingPathComponent:@"Library/Application Support" isDirectory:YES] : support;
    return [dir URLByAppendingPathComponent:AUSSnapshotName];
}
static NSDictionary *ReadSnapshot(NSURL *file, NSURL *(^container)(void), NSString **failure) {
    NSError *error = nil;
    NSData *bytes = file ? [NSData dataWithContentsOfURL:file options:0 error:&error] : nil;
    if (!bytes) {
        NSURL *registered = container();
        NSString *match = @"无法核对";
        if (registered.isFileURL && file.isFileURL) {
            NSURL *expected = [[registered URLByAppendingPathComponent:@"Library/Application Support"] URLByAppendingPathComponent:AUSSnapshotName];
            // Resolve the existing directory, since the snapshot itself can be missing.
            NSString *a = file.URLByDeletingLastPathComponent.URLByResolvingSymlinksInPath.path.stringByStandardizingPath;
            NSString *b = expected.URLByDeletingLastPathComponent.URLByResolvingSymlinksInPath.path.stringByStandardizingPath;
            match = [a isEqual:b] ? @"匹配" : @"不匹配";
        }
        BOOL missing = [error.domain isEqual:NSCocoaErrorDomain] && error.code == NSFileReadNoSuchFileError;
        *failure = [NSString stringWithFormat:@"%@\n构建：%s\n查找位置：%@\n与采集端注册容器：%@", missing ? @"未找到统计副本" : (error.localizedDescription ?: @"无法定位统计目录"), APELIN_BUILD_ID, file.path ?: @"未知", match];
        return nil;
    }
    id root = [NSPropertyListSerialization propertyListWithData:bytes options:NSPropertyListImmutable format:NULL error:&error];
    if (![root isKindOfClass:NSDictionary.class]) { *failure = @"统计文件格式错误"; return nil; }
    for (NSString *bid in root) {
        NSDictionary *entry = root[bid];
        if (!bid.length || ![entry isKindOfClass:NSDictionary.class]) { *failure = @"应用统计记录无效"; return nil; }
        for (NSString *field in @[@"total", @"today", @"week", @"month"]) {
            NSNumber *n = entry[field];
            if (![n isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)n) == CFBooleanGetTypeID() || !isfinite(n.doubleValue) || n.doubleValue < 0) { *failure = @"统计时长无效"; return nil; }
        }
        for (NSString *key in @[@"dayKey", @"weekKey", @"monthKey"]) {
            if (entry[key] && ![entry[key] isKindOfClass:NSString.class]) { *failure = @"统计周期格式错误"; return nil; }
        }
    }
    return root;
}

@interface AUSViewer : UITableViewController
@end
@implementation AUSViewer {
    UISegmentedControl *_period;
    NSDictionary *_stats;
    NSString *_failure;
    NSArray<NSString *> *_ids;
    NSDictionary<NSString *, NSNumber *> *_times;
    NSDateComponentsFormatter *_formatter;
    BOOL _reading, _pending, _registered;
    int _token;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"应用使用统计";
    _period = [[UISegmentedControl alloc] initWithItems:@[@"今日", @"本周", @"本月", @"累计"]];
    _period.selectedSegmentIndex = 0;
    [_period addTarget:self action:@selector(render) forControlEvents:UIControlEventValueChanged];
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.tableView.bounds.size.width, 60)];
    _period.frame = CGRectInset(header.bounds, 16, 12);
    _period.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [header addSubview:_period];
    self.tableView.tableHeaderView = header;
    self.tableView.allowsSelection = NO;
    self.refreshControl = [UIRefreshControl new];
    [self.refreshControl addTarget:self action:@selector(refresh) forControlEvents:UIControlEventValueChanged];
    _formatter = [NSDateComponentsFormatter new];
    _formatter.allowedUnits = NSCalendarUnitHour | NSCalendarUnitMinute | NSCalendarUnitSecond;
    _formatter.unitsStyle = NSDateComponentsFormatterUnitsStyleAbbreviated;
    __weak AUSViewer *weakSelf = self;
    _registered = notify_register_dispatch("com.test.appusagestats/changed", &_token, dispatch_get_main_queue(), ^(int token){ (void)token; [weakSelf refresh]; }) == NOTIFY_STATUS_OK;
    for (NSString *name in @[UIApplicationDidBecomeActiveNotification, UIApplicationSignificantTimeChangeNotification, NSCalendarDayChangedNotification, NSSystemTimeZoneDidChangeNotification]) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(onChange:) name:name object:nil];
    }
    [self refresh];
}
- (void)dealloc {
    if (_registered) notify_cancel(_token);
    [NSNotificationCenter.defaultCenter removeObserver:self];
}
- (void)onChange:(NSNotification *)note { dispatch_async(dispatch_get_main_queue(), ^{ [self refresh]; }); }
- (void)refresh {
    if (_reading) { _pending = YES; return; }
    _reading = YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *failure = nil;
        NSURL *support = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
        NSURL *registered = RegisteredContainer();
        NSDictionary *stats = ReadSnapshot(SnapshotURL(registered, support), ^{ return registered; }, &failure);
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_reading = NO;
            self->_failure = failure;
            self->_stats = stats;
            [self render];
            if (self->_pending) { self->_pending = NO; [self refresh]; }
            else [self.refreshControl endRefreshing];
        });
    });
}
- (void)render {
    NSUInteger p = _period.selectedSegmentIndex;
    NSString *field = @[@"today", @"week", @"month", @"total"][p];
    NSArray *keys = AUSPeriodKeys([NSDate date]);
    NSMutableDictionary *times = [NSMutableDictionary dictionary];
    for (NSString *bid in _stats) {
        NSDictionary *e = _stats[bid];
        BOOL current = p == 3 || [keys[p] isEqual:e[@[@"dayKey", @"weekKey", @"monthKey"][p]]];
        times[bid] = current ? e[field] : @0;
    }
    _times = [times copy];
    _ids = [times.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b){
        NSComparisonResult order = [times[b] compare:times[a]];
        return order == NSOrderedSame ? [a compare:b] : order;
    }];
    if (!_ids.count) {
        UILabel *label = [UILabel new]; label.numberOfLines = 0; label.textAlignment = NSTextAlignmentCenter;
        label.textColor = UIColor.secondaryLabelColor;
        label.text = _failure ?: (_stats ? @"已读取统计副本，内有 0 条记录" : @"正在读取…");
        self.tableView.backgroundView = label;
    } else self.tableView.backgroundView = nil;
    [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)section { return _ids.count; }
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"app"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"app"];
    NSString *bid = _ids[ip.row];
    UIListContentConfiguration *content = [cell defaultContentConfiguration];
    content.text = bid;
    content.textProperties.numberOfLines = 0;
    content.secondaryText = [_formatter stringFromTimeInterval:floor(_times[bid].doubleValue)] ?: @"0 秒";
    cell.contentConfiguration = content;
    return cell;
}
@end

@interface AUSViewerDelegate : UIResponder <UIApplicationDelegate>
@property(nonatomic, strong) UIWindow *window;
@end
@implementation AUSViewerDelegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:[[AUSViewer alloc] initWithStyle:UITableViewStylePlain]];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc, char *argv[]) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(AUSViewerDelegate.class)); }
}
