#import "XRXCityController.h"
#import "XRXLang.h"
#import "XRXCities.h"
#import "XRXDebug.h"
#import "XRXLocator.h"
#import "XRXOutside.h"
#import "XRXPaper.h"
#import "XRXPrefs.h"

@implementation XRXCityController {
    NSArray<XRXSavedLocation *> *_cities;
    UILabel *_note;
    XRXLocator *_locator;
    NSString *_problem;   // 上一次定位没成的原因
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = XRXT(@"选择城市");
    self.overrideUserInterfaceStyle = self.night ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    XRXPaperView *paper = [[XRXPaperView alloc] initWithFrame:self.view.bounds];
    [paper setNight:self.night dusk:self.dusk look:XRXLookOutside(nil).look];
    self.tableView.backgroundView = paper;
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    UINavigationBarAppearance *bar = [UINavigationBarAppearance new];
    [bar configureWithTransparentBackground];
    bar.titleTextAttributes = @{ NSFontAttributeName: XRXSerif(18), NSForegroundColorAttributeName: XRXInk(self.night) };
    UINavigationBarAppearance *scrolled = [bar copy];
    [scrolled configureWithDefaultBackground];
    scrolled.titleTextAttributes = bar.titleTextAttributes;
    self.navigationItem.scrollEdgeAppearance = bar;
    self.navigationItem.standardAppearance = scrolled;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reload) name:UIApplicationWillEnterForegroundNotification object:nil];
    [self reload];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.navigationController.navigationBar.tintColor = XRXInk(self.night);
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    XRXDebugLog(@"[City] 页面在前台 状态=%ld", (long)UIApplication.sharedApplication.applicationState);
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    self.navigationController.navigationBar.tintColor = nil;
}

- (UIStatusBarStyle)preferredStatusBarStyle { return self.night ? UIStatusBarStyleLightContent : UIStatusBarStyleDarkContent; }

// 回到前台时重读：可能刚在「天气」App 里加了城市
- (void)reload {
    NSString *error = nil;
    _cities = XRXLoadSavedCities(&error);
    NSString *text = _cities.count ? XRXT(@"以上城市来自“天气”App 的收藏。\n西窗只记下名字和坐标，不会在后台定位。") : XRXT(@"也可以在“天气”App 里搜索并添加城市，再回来选择。");
    UILabel *l = XRXLabel(error ?: text, 13.5, [XRXInk(self.night) colorWithAlphaComponent:.68]);
    _note = l;
    [self.tableView reloadData];
    [self placeNote];
}

// 说明文字放在列表下面。进来之前页面还没有宽度，要等排好版再算换行
- (void)placeNote {
    CGFloat w = self.tableView.bounds.size.width - 68;
    if (w <= 0) return;
    CGSize s = [_note sizeThatFits:CGSizeMake(w, CGFLOAT_MAX)];
    UIView *old = self.tableView.tableFooterView;
    if (_note.superview && _note.superview == old && old.frame.size.width == w + 68 && old.frame.size.height == s.height + 40) return;
    UIView *foot = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w + 68, s.height + 40)];
    _note.frame = CGRectMake(34, 14, w, s.height);
    [foot addSubview:_note];
    self.tableView.tableFooterView = foot;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self placeNote];
}

- (BOOL)isSelected:(XRXSavedLocation *)city {
    double lat, lon;
    return XRXPrefHere(&lat, &lon) && fabs(lat - city.latitude) < 1e-4 && fabs(lon - city.longitude) < 1e-4;
}

// 现在的地点不在收藏里，就是定位来的
- (BOOL)usesLocation {
    double lat, lon;
    if (!XRXPrefHere(&lat, &lon)) return NO;
    for (XRXSavedLocation *city in _cities) if ([self isSelected:city]) return NO;
    return YES;
}

- (NSString *)locationHint {
    if (_locator.busy) return XRXT(@"正在定位…");
    if (_problem) return _problem;
    NSString *name = XRXPrefString(kXRXHereName);
    if (self.usesLocation && name.length) return [NSString stringWithFormat:XRXT(@"%@，再点一次可以更新"), name];
    return XRXT(@"只定位一次，记下大概位置");
}

// 第一组只有「用我现在的位置」，第二组是收藏的城市
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 2; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return section == 0 ? 1 : (NSInteger)_cities.count; }

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    XRXSavedLocation *city = indexPath.section == 0 ? nil : _cities[indexPath.row];
    BOOL on = city ? [self isSelected:city] : self.usesLocation;
    NSString *title = city ? city.name : XRXT(@"用我现在的位置");
    NSString *detail = city ? city.fullName : self.locationHint;
    cell.backgroundColor = UIColor.clearColor;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    UIStackView *s = [[UIStackView alloc] initWithArrangedSubviews:@[ XRXLabel(title, 19, XRXInk(self.night)) ]];
    if (detail.length && ![detail isEqualToString:title])
        [s addArrangedSubview:XRXLabel(detail, 13.5, [XRXInk(self.night) colorWithAlphaComponent:.68])];
    s.axis = UILayoutConstraintAxisVertical;
    s.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *lamp = [UIView new];   // 选中的城市点一盏小灯
    lamp.translatesAutoresizingMaskIntoConstraints = NO;
    lamp.layer.cornerRadius = 6.5;
    lamp.backgroundColor = on ? XRXAmber(self.night) : UIColor.clearColor;
    lamp.layer.borderWidth = on ? 0 : 1.2;
    lamp.layer.borderColor = [XRXInk(self.night) colorWithAlphaComponent:.3].CGColor;
    lamp.layer.shadowColor = XRXAmber(self.night).CGColor;
    lamp.layer.shadowOffset = CGSizeZero;
    lamp.layer.shadowRadius = 7;
    lamp.layer.shadowOpacity = on ? .9 : 0;
    [cell.contentView addSubview:s];
    [cell.contentView addSubview:lamp];
    UIView *v = cell.contentView;
    [NSLayoutConstraint activateConstraints:@[
        [s.leadingAnchor constraintEqualToAnchor:v.leadingAnchor constant:34],
        [s.topAnchor constraintEqualToAnchor:v.topAnchor constant:11], [s.bottomAnchor constraintEqualToAnchor:v.bottomAnchor constant:-11],
        [s.trailingAnchor constraintLessThanOrEqualToAnchor:lamp.leadingAnchor constant:-14],
        [lamp.trailingAnchor constraintEqualToAnchor:v.trailingAnchor constant:-38], [lamp.centerYAnchor constraintEqualToAnchor:v.centerYAnchor],
        [lamp.widthAnchor constraintEqualToConstant:13], [lamp.heightAnchor constraintEqualToConstant:13],
    ]];
    cell.accessibilityTraits = UIAccessibilityTraitButton | (on ? UIAccessibilityTraitSelected : 0);
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0) {
        [self locate];
        return;
    }
    XRXSavedLocation *city = _cities[indexPath.row];
    _problem = nil;
    [self saveName:city.name timeZone:city.timeZone latitude:city.latitude longitude:city.longitude];
}

- (void)locate {
    if (_locator.busy) return;
    if (!_locator) _locator = [XRXLocator new];
    _problem = nil;
    __weak typeof(self) weakSelf = self;
    [_locator locateOnce:^(XRXLocateResult result, CLLocationCoordinate2D where, CLPlacemark *place) {
        [weakSelf located:result where:where place:place];
    }];
    [self.tableView reloadData];
}

- (void)located:(XRXLocateResult)result where:(CLLocationCoordinate2D)where place:(CLPlacemark *)place {
    if (result == XRXLocateOK) {
        // 先用区县：国内的 locality 是地级市，范围太大。
        // 没查到地名时照样能用：人就在这里，手机的时区就是当地时区
        NSString *name = place.subLocality ?: place.locality ?: place.administrativeArea ?: XRXT(@"我的位置");
        NSTimeZone *zone = place.timeZone ?: NSTimeZone.localTimeZone;
        [self saveName:name timeZone:zone.name latitude:where.latitude longitude:where.longitude];
        return;
    }
    _problem = result == XRXLocateDenied ? XRXT(@"定位没有打开。请到“设置”›“隐私与安全性”›“定位服务”打开，并允许西窗使用。") : XRXT(@"没有定位成功，请稍后再点一次。");
    [self.tableView reloadData];
}

// 几个值写完再发一次通知，SpringBoard 不会读到写了一半的地点
- (void)saveName:(NSString *)name timeZone:(NSString *)timeZone latitude:(double)latitude longitude:(double)longitude {
    XRXWritePref(kXRXHereName, name, NO);
    XRXWritePref(kXRXHereTimeZone, timeZone, NO);
    XRXWritePref(kXRXHereLat, @(latitude), NO);
    XRXWritePref(kXRXHereLon, @(longitude), YES);
    [self.tableView reloadData];
}
@end
