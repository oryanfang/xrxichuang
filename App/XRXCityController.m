#import "XRXCityController.h"
#import "XRXLang.h"
#import "XRXCities.h"
#import "XRXDebug.h"
#import "XRXOutside.h"
#import "XRXPaper.h"
#import "XRXPrefs.h"

@implementation XRXCityController {
    NSArray<XRXSavedLocation *> *_cities;
    UILabel *_note;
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
    NSString *text = error ?: _cities.count ? XRXT(@"这里是“天气”App 里收藏的城市。\n西窗只记下名字和坐标，不使用定位。") : XRXT(@"“天气”App 里还没有收藏的城市。\n请先在“天气”App 里添加，再回来选择。");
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

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return (NSInteger)_cities.count; }

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    XRXSavedLocation *city = _cities[indexPath.row];
    BOOL on = [self isSelected:city];
    cell.backgroundColor = UIColor.clearColor;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    UIStackView *s = [[UIStackView alloc] initWithArrangedSubviews:@[ XRXLabel(city.name, 19, XRXInk(self.night)) ]];
    if (city.fullName.length && ![city.fullName isEqualToString:city.name])
        [s addArrangedSubview:XRXLabel(city.fullName, 13.5, [XRXInk(self.night) colorWithAlphaComponent:.68])];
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
    XRXSavedLocation *city = _cities[indexPath.row];
    // 几个值写完再发一次通知，SpringBoard 不会读到写了一半的地点
    XRXWritePref(kXRXHereName, city.name, NO);
    XRXWritePref(kXRXHereTimeZone, city.timeZone, NO);
    XRXWritePref(kXRXHereLat, @(city.latitude), NO);
    XRXWritePref(kXRXHereLon, @(city.longitude), YES);
    [tableView reloadData];
}
@end
