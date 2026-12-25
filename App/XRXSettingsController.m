#import "XRXSettingsController.h"
#import "XRXLang.h"
#import <CoreLocation/CoreLocation.h>
#import "XRXAbout.h"
#import "XRXBestSlider.h"
#import "XRXCities.h"
#import "XRXCityController.h"
#import "XRXFlash.h"
#import "XRXNow.h"
#import "XRXOutside.h"
#import "XRXPaneWindow.h"
#import "XRXPaper.h"
#import "XRXPrefs.h"
#import "XRXPreviewController.h"

static UIImage *XRXTrack(BOOL night) {   // 滑块的轨道：从亮到暗
    CGSize s = CGSizeMake(200, 3);
    UIImage *img = [[[UIGraphicsImageRenderer alloc] initWithSize:s] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        UIColor *a = [UIColor colorWithRed:.85 green:.70 blue:.50 alpha:1], *b = night ? [UIColor colorWithRed:.05 green:.05 blue:.08 alpha:1] : [UIColor colorWithRed:.36 green:.30 blue:.29 alpha:1];
        CGGradientRef g = CGGradientCreateWithColors(space, (__bridge CFArrayRef)@[ (id)a.CGColor, (id)b.CGColor ], NULL);
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, s.width, s.height) cornerRadius:1.5] addClip];
        CGContextDrawLinearGradient(ctx.CGContext, g, CGPointZero, CGPointMake(s.width, 0), 0);
        CGGradientRelease(g);
        CGColorSpaceRelease(space);
    }];
    return [img resizableImageWithCapInsets:UIEdgeInsetsMake(0, 2, 0, 2) resizingMode:UIImageResizingModeStretch];
}

@interface XRXSettingsController ()
@property (nonatomic, strong) NSTimeZone *placeZone;   // 「停在某个时刻」按这里的当地时间，和插件算太阳用的是同一个地点
@property (nonatomic, copy) NSString *placeName;
@property (nonatomic, strong) CLGeocoder *geocoder;
@end

@implementation XRXSettingsController {
    XRXPaperView *_paper;
    UIScrollView *_scroll;
    UIStackView *_page;
    UIStackView *_column;   // 正在往里摆的那一栏：整页，或某一节的右栏
    XRXPaneWindow *_window;
    UILabel *_nowWeather, *_nowTime, *_nowDetail;
    BOOL _night;
    double _dusk;
    NSTimer *_timer;
    BOOL _checking;   // 正在查新版本，别连点
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = XRXT(@"西窗");
    self.navigationItem.backButtonDisplayMode = UINavigationItemBackButtonDisplayModeMinimal;
    _paper = [[XRXPaperView alloc] initWithFrame:self.view.bounds];
    _paper.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_paper];
    _scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    _scroll.autoresizingMask = _paper.autoresizingMask;
    _scroll.showsVerticalScrollIndicator = NO;
    _scroll.alwaysBounceVertical = YES;
    [self.view addSubview:_scroll];
    _page = [UIStackView new];
    _page.axis = UILayoutConstraintAxisVertical;
    _page.translatesAutoresizingMaskIntoConstraints = NO;
    [_scroll addSubview:_page];
    UILayoutGuide *c = _scroll.contentLayoutGuide, *f = _scroll.frameLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_page.topAnchor constraintEqualToAnchor:c.topAnchor constant:14],
        [_page.bottomAnchor constraintEqualToAnchor:c.bottomAnchor constant:-36],
        [_page.leadingAnchor constraintEqualToAnchor:f.leadingAnchor constant:34],
        [_page.trailingAnchor constraintEqualToAnchor:f.trailingAnchor constant:-34],
    ]];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:UIApplicationWillEnterForegroundNotification object:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:YES animated:animated];
    [self refresh];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.navigationController setNavigationBarHidden:NO animated:animated];
}

- (UIStatusBarStyle)preferredStatusBarStyle { return _night ? UIStatusBarStyleLightContent : UIStatusBarStyleDarkContent; }

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    // 开着这页天慢慢黑了：纸色跟着沉，入夜那一下整页化过去
    __weak typeof(self) weak = self;
    [_timer invalidate];
    _timer = [NSTimer scheduledTimerWithTimeInterval:30 repeats:YES block:^(NSTimer *t) { [weak followTime]; }];
    _timer.tolerance = 10;
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [_timer invalidate];
    _timer = nil;
}

- (XRXOutside)outside {
#if XRX_DEBUG
    return XRXLookOutside(self.pretend);
#else
    return XRXLookOutside(nil);
#endif
}

- (void)followTime {
    XRXOutside out = [self outside];
    [self writeNow:out];
    if (out.night != _night) {
        [UIView transitionWithView:self.view duration:1.2 options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction animations:^{ [self refresh]; } completion:nil];
    } else if (fabs(out.dusk - _dusk) > .01) {
        _dusk = out.dusk;
        [_paper setNight:_night dusk:_dusk look:out.look];
    }
}

- (void)refresh {
    XRXOutside out = [self outside];
    _night = out.night;
    _dusk = out.dusk;
    self.overrideUserInterfaceStyle = _night ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    [_paper setNight:_night dusk:_dusk look:out.look];
    [self resolvePlaceZone];
    [self rebuild];
    [self setNeedsStatusBarAppearanceUpdate];
}

#pragma mark - 摆一页

- (void)rebuild {
    for (UIView *v in _page.arrangedSubviews) [v removeFromSuperview];
    _column = _page;
    UILabel *name = XRXLabel(XRXT(@"西窗"), 33, XRXInk(_night));
    name.attributedText = XRXSet(XRXT(@"西窗"), 33, 4.6, 46);
    name.accessibilityTraits = UIAccessibilityTraitHeader;
    [self add:[self line:name right:[self toggle:kXRXEnabled fallback:YES label:XRXT(@"启用西窗") then:^(BOOL on) { [self showEnabled:on animated:YES]; }] height:52] after:8];
    [self add:[self nowView] after:16];

    _window = [XRXPaneWindow new];
    _window.night = _night;
    __weak typeof(self) weak = self;
    _window.changed = ^{ typeof(self) me = weak; if (me) [me writeNow:[me outside]]; };
    [self add:_window after:15];
    UILabel *tip = [self small:XRXT(@"轻点窗格即可开关")];
    tip.textAlignment = NSTextAlignmentCenter;
    [self add:tip after:14];

    // 主行说清楚这一项做什么，小字只补一句关掉或打开后的结果；看主行就懂的不加小字
    [self section:XRXT(@"光影") with:^{
        [self add:[self row:XRXT(@"影子深浅") hint:nil right:nil] after:0];
        [self add:[self slider:kXRXShadowStrength min:XRX_SHADOW_LEAST max:XRX_SHADOW_MOST best:XRX_SHADOW_BEST label:XRXT(@"影子深浅")] after:0];
        [self add:[self row:XRXT(@"日出日落时的暖光") hint:XRXT(@"太阳较低时，桌面一侧变暖") right:[self toggle:kXRXGoldenHour fallback:NO label:XRXT(@"日出日落时的暖光") then:nil]] after:0];
            UIView *moment = [self momentRow];
        [self add:[self row:XRXT(@"固定光影时间") hint:nil right:[self toggle:kXRXFixedTime fallback:NO label:XRXT(@"固定光影时间") then:^(BOOL on) {
            // 第一次打开时还没选过，先停在此刻
            if (on && XRXPrefDouble(kXRXFixedTimeAt, 0) <= 0) {
                XRXWritePref(kXRXFixedTimeAt, @(NSDate.date.timeIntervalSince1970), YES);
            }
            [self show:moment when:on];
        }]] after:0];
        moment.hidden = !XRXPrefBool(kXRXFixedTime, NO);
        [self add:moment after:0];
    }];

    [self section:XRXT(@"天气") with:^{
        NSString *place = XRXPrefString(kXRXHereName);
        double lat, lon;
        BOOL have = XRXPrefHere(&lat, &lon);
        [self add:[self link:XRXT(@"城市") note:have && place.length ? place : XRXT(@"选一座城市") hint:XRXT(@"光影和天气以此为准") action:@selector(openCities)] after:0];
        [self add:[self row:XRXT(@"跟随当地天气") hint:nil right:[self toggle:kXRXWeatherLink fallback:YES label:XRXT(@"跟随当地天气，关闭后始终为晴天") then:nil]] after:0];
        UIView *stay = [self stayControl];
        [self add:[self row:XRXT(@"雨后保留水珠") hint:nil right:[self toggle:kXRXAfterRainDrops fallback:YES label:XRXT(@"雨后保留水珠") then:^(BOOL on) { [self show:stay when:on]; }]] after:0];
        stay.hidden = !XRXPrefBool(kXRXAfterRainDrops, YES);
        [self add:stay after:0];
        [self add:[self row:XRXT(@"手指擦除水珠") hint:nil right:[self toggle:kXRXFingerWipe fallback:YES label:XRXT(@"手指擦除水珠") then:nil]] after:0];
        [self add:[self link:XRXT(@"预览") note:nil hint:nil action:@selector(openPreview)] after:0];
    }];

    [self section:XRXT(@"夜晚") with:^{
        UIView *dim = [self slider:kXRXDimStrength min:XRX_DIM_MIN max:XRX_DIM_MAX best:XRX_DIM_DEFAULT label:XRXT(@"天黑后调暗的程度")];
        [self add:[self row:XRXT(@"天黑后调暗桌面") hint:nil right:[self toggle:kXRXNightDim fallback:YES label:XRXT(@"天黑后调暗桌面") then:^(BOOL on) { [self show:dim when:on]; }]] after:0];
        dim.hidden = !XRXPrefBool(kXRXNightDim, YES);
        [self add:dim after:0];
    }];

    [self section:XRXT(@"节日") with:^{
        [self add:[self row:XRXT(@"节日装饰") hint:nil right:[self toggle:kXRXHolidays fallback:YES label:XRXT(@"节日装饰") then:nil]] after:0];
    }];

    [self section:XRXT(@"电量") with:^{
        [self add:[self row:XRXT(@"低电量模式下暂停动画") hint:XRXT(@"不显示雨、雪、雾和水珠") right:[self toggle:kXRXLowPowerPause fallback:YES label:XRXT(@"低电量模式下，暂停雨、雪、雾和水珠") then:nil]] after:0];
        [self add:[self row:XRXT(@"水珠流畅度") hint:nil right:nil] after:0];
        [self add:[self rateControl] after:0];
        [self gap:8];
    }];

    [self section:XRXT(@"关于") with:^{
        BOOL dimmed = XRXSystemDimsFlashing();
        UISwitch *flash = [self toggle:kXRXLightning fallback:YES label:XRXT(@"雷雨亮度变化，光敏患者建议关闭") then:nil];
        if (dimmed) { flash.on = NO; flash.enabled = NO; }
        [self add:[self row:XRXT(@"雷雨亮度变化") hint:dimmed ? XRXT(@"已跟随系统“调暗闪烁灯光”关闭") : XRXT(@"光敏患者建议关闭\n仅影响雷雨画面，不影响使用") right:flash] after:0];
        [self add:[self languageControl] after:0];
        [self add:[self link:XRXT(@"检查更新") note:XRXVersionTitle() hint:nil action:@selector(checkUpdate)] after:0];
        [self add:[self link:XRXT(@"反馈问题") note:nil hint:nil action:@selector(openFeedback)] after:0];
        [self add:[self link:@"Discord" note:nil hint:nil action:@selector(openDiscord)] after:0];
        [self add:[self link:XRXT(@"复制问题信息") note:nil hint:XRXT(@"含版本、机型和设置，不含城市") action:@selector(copyInfo)] after:0];
        [self add:[self link:XRXT(@"恢复默认设置") note:nil hint:XRXT(@"不影响城市和光敏设置") action:@selector(askReset)] after:0];
    }];

    if (XRXEnglish()) [self addPoem];   // 名字不翻译，在最底下说它从哪里来
    [self showEnabled:XRXPrefBool(kXRXEnabled, YES) animated:NO];
}

#pragma mark - 名字的来处

// 原诗竖排、从右往左读，只有「西窗」两个字颜色深一些；下面是译文，再下面解释
- (void)addPoem {
    UIView *rule = [UIView new];
    rule.backgroundColor = [XRXInk(_night) colorWithAlphaComponent:.13];
    [rule.heightAnchor constraintEqualToConstant:1 / UIScreen.mainScreen.scale * 2].active = YES;
    [self add:rule after:34];

    NSArray<NSString *> *lines = @[@"夜雨寄北　李商隐", @"君问归期未有期", @"巴山夜雨涨秋池", @"何当共剪西窗烛", @"却话巴山夜雨时"];
    UIStackView *poem = [UIStackView new];
    poem.alignment = UIStackViewAlignmentTop;
    poem.spacing = 20;
    for (NSString *line in lines) {
        BOOL title = line == lines.firstObject;
        NSMutableArray *chars = [NSMutableArray array];
        for (NSUInteger i = 0; i < line.length; i++) [chars addObject:[line substringWithRange:NSMakeRange(i, 1)]];
        NSMutableAttributedString *text = [XRXSet([chars componentsJoinedByString:@"\n"], title ? 13.5 : 20, 0, title ? 21 : 31) mutableCopy];
        [text addAttribute:NSForegroundColorAttributeName value:[XRXInk(_night) colorWithAlphaComponent:title ? .5 : .62] range:NSMakeRange(0, text.length)];
        NSRange name = [text.string rangeOfString:@"西\n窗"];
        if (name.location != NSNotFound) [text addAttribute:NSForegroundColorAttributeName value:XRXInk(_night) range:name];
        UILabel *column = [UILabel new];
        column.numberOfLines = 0;
        column.attributedText = text;
        [column.widthAnchor constraintEqualToConstant:title ? 15 : 22].active = YES;   // 列宽写死，列距才不会被撑开
        [poem insertArrangedSubview:column atIndex:0];
    }
    poem.isAccessibilityElement = YES;
    poem.accessibilityLabel = [lines componentsJoinedByString:@"，"];
    poem.accessibilityLanguage = @"zh-CN";
    UIStackView *center = [[UIStackView alloc] initWithArrangedSubviews:@[poem]];
    center.axis = UILayoutConstraintAxisVertical;
    center.alignment = UIStackViewAlignmentCenter;
    [center.heightAnchor constraintEqualToAnchor:poem.heightAnchor].active = YES;
    [self add:center after:26];

    UILabel *translation = [UILabel new];
    translation.numberOfLines = 0;
    translation.attributedText = XRXSet(XRXT(@"西窗的诗"), 15, .1, 25);
    translation.textColor = [XRXInk(_night) colorWithAlphaComponent:.86];
    translation.textAlignment = NSTextAlignmentCenter;
    [self add:translation after:24];

    UILabel *meaning = [UILabel new];
    meaning.numberOfLines = 0;
    meaning.attributedText = XRXSet(XRXT(@"西窗的意思"), 13.5, .1, 21);
    meaning.textColor = [XRXInk(_night) colorWithAlphaComponent:.68];
    meaning.textAlignment = NSTextAlignmentCenter;
    [self add:meaning after:12];
}

#pragma mark - 此刻

- (UIView *)nowView {
    _nowWeather = XRXLabel(@"", 18, nil);
    _nowTime = XRXLabel(@"", 18, nil);
    _nowDetail = [self small:@""];
    for (UILabel *l in @[ _nowWeather, _nowTime ]) { l.font = XRXSerif(18); l.textColor = XRXInk(_night); }
    _nowDetail.font = XRXSerif(13.5);
    _nowDetail.textColor = [XRXInk(_night) colorWithAlphaComponent:.68];
    _nowDetail.numberOfLines = 0;
    UIStackView *s = [[UIStackView alloc] initWithArrangedSubviews:@[ [self line:_nowWeather right:_nowTime height:26], _nowDetail ]];
    s.axis = UILayoutConstraintAxisVertical;
    s.spacing = 2;
    [self writeNow:[self outside]];
    return s;
}

- (void)writeNow:(XRXOutside)out {
    if (!out.state.hasPlace) {
        _nowWeather.text = XRXT(@"还没有选择城市");
        _nowTime.text = nil;
        _nowDetail.text = XRXT(@"在下方“天气”里选择后，桌面才会显示光影和天气");
        return;
    }
    NSDateFormatter *f = [NSDateFormatter new];
    f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    f.timeZone = self.placeZone ?: NSTimeZone.localTimeZone;
    f.dateFormat = @"HH:mm";
    NSString *(^clock)(double) = ^(double t) { return [f stringFromDate:[NSDate dateWithTimeIntervalSince1970:t]]; };
    NSString *place = XRXPrefString(kXRXHereName);
    _nowWeather.text = [NSString stringWithFormat:@"%@  %@", place.length ? place : XRXT(@"当地"), XRXT(XRXNowWeatherName(out.state.condition))];
    _nowTime.text = clock(out.time);
    double fixed = XRXPrefBool(kXRXFixedTime, NO) ? XRXPrefDouble(kXRXFixedTimeAt, 0) : 0;
    XRXNowState now = { fixed > 0 ? fixed : out.time, out.latitude, out.longitude, out.state.condition, out.state.after, NSProcessInfo.processInfo.lowPowerModeEnabled };
    NSString *sun = nil;
    if (fixed > 0) sun = [NSString stringWithFormat:XRXT(@"光影固定在 %@"), clock(fixed)];
    else {
        BOOL rise = NO;
        double at = XRXNextSunEvent(out.time, out.latitude, out.longitude, &rise);
        if (at > 0) sun = [NSString stringWithFormat:@"%@ %@", rise ? XRXT(@"日出") : XRXT(@"日落"), clock(at)];
    }
    NSMutableArray *effects = [NSMutableArray array];
    for (NSString *e in XRXNowEffects(now)) [effects addObject:XRXEnglish() ? XRXT(e).lowercaseString : e];
    NSString *shown = !out.state.enabled ? XRXT(@"西窗已关闭") : effects.count ? [XRXT(@"桌面效果：") stringByAppendingString:[effects componentsJoinedByString:XRXEnglish() ? @", " : @"、"]] : XRXT(@"桌面效果：无");
    _nowDetail.text = sun ? [NSString stringWithFormat:@"%@    %@", sun, shown] : shown;
}

- (void)add:(UIView *)view after:(CGFloat)gap {
    [_column addArrangedSubview:view];
    [_column setCustomSpacing:gap afterView:view];
}

- (void)gap:(CGFloat)height {
    UIView *v = [UIView new];
    [v.heightAnchor constraintEqualToConstant:height].active = YES;
    [self add:v after:0];
}

- (UILabel *)small:(NSString *)text { return XRXLabel(text, 13.5, [XRXInk(_night) colorWithAlphaComponent:.68]); }

// 一节：左边竖着写节名，右边是这一节的内容，上面一道细线
- (void)section:(NSString *)title with:(void (^)(void))fill {
    UIView *rule = [UIView new];
    rule.backgroundColor = [XRXInk(_night) colorWithAlphaComponent:.13];
    [rule.heightAnchor constraintEqualToConstant:1 / UIScreen.mainScreen.scale * 2].active = YES;
    [self add:rule after:12];

    NSMutableArray *chars = [NSMutableArray array];
    [title enumerateSubstringsInRange:NSMakeRange(0, title.length) options:NSStringEnumerationByComposedCharacterSequences usingBlock:^(NSString *c, NSRange a, NSRange b, BOOL *stop) { [chars addObject:c]; }];
    UILabel *name = [UILabel new];
    name.numberOfLines = 0;
    name.attributedText = XRXSet([chars componentsJoinedByString:@"\n"], 16, 0, 24);
    name.textColor = [XRXInk(_night) colorWithAlphaComponent:.7];
    name.accessibilityLabel = title;
    name.accessibilityTraits = UIAccessibilityTraitHeader;
    name.translatesAutoresizingMaskIntoConstraints = NO;
    UIStackView *body = [UIStackView new];
    body.axis = UILayoutConstraintAxisVertical;
    if (XRXEnglish()) {   // 英文竖着排读不了，小标题放在这一节上面
        name.attributedText = XRXSet(title, 16, .3, 24);
        name.textColor = [XRXInk(_night) colorWithAlphaComponent:.7];
        [self add:name after:0];
        [self add:body after:12];
        _column = body;
        fill();
        _column = _page;
        return;
    }
    UIView *spine = [UIView new];
    [spine addSubview:name];
    [NSLayoutConstraint activateConstraints:@[
        [spine.widthAnchor constraintEqualToConstant:44],
        [name.leadingAnchor constraintEqualToAnchor:spine.leadingAnchor],
        [name.topAnchor constraintEqualToAnchor:spine.topAnchor constant:13],   // 第一个字和右边第一行齐
        [name.bottomAnchor constraintLessThanOrEqualToAnchor:spine.bottomAnchor],
    ]];
    UIStackView *both = [[UIStackView alloc] initWithArrangedSubviews:@[ spine, body ]];
    both.alignment = UIStackViewAlignmentFill;
    [self add:both after:12];
    _column = body;
    fill();
    _column = _page;
}

- (UIView *)line:(UIView *)left right:(UIView *)right height:(CGFloat)height {
    UIStackView *s = [[UIStackView alloc] initWithArrangedSubviews:right ? @[ left, right ] : @[ left ]];
    s.alignment = UIStackViewAlignmentCenter;
    s.spacing = 14;
    [left setContentHuggingPriority:UILayoutPriorityDefaultLow - 1 forAxis:UILayoutConstraintAxisHorizontal];
    [left setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [right setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [s.heightAnchor constraintGreaterThanOrEqualToConstant:height].active = YES;
    return s;
}

- (UIView *)row:(NSString *)text hint:(NSString *)hint right:(UIView *)right {
    UILabel *l = XRXLabel(text, 18, XRXInk(_night));
    if (right) l.isAccessibilityElement = NO;   // 开关自己会念
    if (!hint) return [self line:l right:right height:50];
    UIStackView *two = [[UIStackView alloc] initWithArrangedSubviews:@[ l, [self small:hint] ]];
    two.axis = UILayoutConstraintAxisVertical;
    two.spacing = 1;
    UIStackView *s = (UIStackView *)[self line:two right:right height:[hint containsString:@"\n"] ? 90 : 64];
    s.layoutMarginsRelativeArrangement = YES;   // 字换了行也不贴着上下两行
    s.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(8, 0, 8, 0);
    return s;
}

- (UIView *)link:(NSString *)text note:(NSString *)note hint:(NSString *)hint action:(SEL)action {
    UIColor *soft = [XRXInk(_night) colorWithAlphaComponent:.68];
    UIImageView *arrow = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightRegular]]];
    arrow.tintColor = soft;
    UILabel *value = XRXLabel(note ?: @"", 16, soft);
    value.textAlignment = NSTextAlignmentRight;
    [value setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [arrow setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *right = [[UIStackView alloc] initWithArrangedSubviews:note ? @[ value, arrow ] : @[ arrow ]];
    right.alignment = UIStackViewAlignmentCenter;
    right.spacing = 7;
    UIControl *c = [UIControl new];
    UIView *row = [self row:text hint:hint right:right];
    row.userInteractionEnabled = NO;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [c addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
        [row.topAnchor constraintEqualToAnchor:c.topAnchor], [row.bottomAnchor constraintEqualToAnchor:c.bottomAnchor],
        [row.leadingAnchor constraintEqualToAnchor:c.leadingAnchor], [row.trailingAnchor constraintEqualToAnchor:c.trailingAnchor],
    ]];
    [c addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    c.isAccessibilityElement = YES;
    c.accessibilityTraits = UIAccessibilityTraitButton;
    c.accessibilityLabel = note ? [NSString stringWithFormat:XRXEnglish() ? @"%@, %@" : @"%@，%@", text, note] : text;
    c.accessibilityHint = hint;
    return c;
}

- (UISwitch *)toggle:(NSString *)key fallback:(BOOL)fallback label:(NSString *)label then:(void (^)(BOOL on))then {
    UISwitch *s = [UISwitch new];
    s.on = XRXPrefBool(key, fallback);
    s.onTintColor = XRXAmber(_night);
    s.thumbTintColor = [UIColor colorWithRed:1 green:.98 blue:.94 alpha:1];
    s.accessibilityLabel = label;
    [s addAction:[UIAction actionWithHandler:^(UIAction *action) {
        BOOL on = ((UISwitch *)action.sender).on;
        XRXWritePref(key, @(on), YES);
        if (then) then(on);
        [self writeNow:[self outside]];
    }] forControlEvents:UIControlEventValueChanged];
    return s;
}

- (void)show:(UIView *)view when:(BOOL)on {
    [UIView animateWithDuration:.35 animations:^{
        view.hidden = !on;
        view.alpha = on ? 1 : 0;
        [self->_page layoutIfNeeded];
    }];
}

// 总开关关着时，整扇窗暗下去；仍然可以先摆好
- (void)showEnabled:(BOOL)on animated:(BOOL)animated {
    XRXPaneWindow *w = _window;
    [UIView animateWithDuration:animated ? .4 : 0 animations:^{ w.alpha = on ? 1 : .45; }];
}

- (UIView *)slider:(NSString *)key min:(double)min max:(double)max best:(double)best label:(NSString *)label {
    XRXBestSlider *slider = [[XRXBestSlider alloc] initWithMin:min max:max best:best track:XRXTrack(_night) ink:XRXInk(_night) label:label];
    slider.value = XRXPrefDouble(key, best);
    // 松手才写：拖动途中不用一直通知 SpringBoard
    slider.done = ^(double value) { XRXWritePref(key, @(value), YES); };
    return slider;
}

// 几档选一个，每档正下方写一句说明
- (UIView *)choices:(NSArray<NSString *> *)names notes:(NSArray<NSString *> *)notes picked:(NSInteger)picked label:(NSString *)label then:(void (^)(NSInteger i))then {
    UISegmentedControl *s = [[UISegmentedControl alloc] initWithItems:names];
    s.selectedSegmentIndex = picked;
    s.selectedSegmentTintColor = _night ? [UIColor colorWithWhite:1 alpha:.16] : [UIColor colorWithRed:1 green:.98 blue:.94 alpha:1];
    s.backgroundColor = [XRXInk(_night) colorWithAlphaComponent:.07];
    [s setTitleTextAttributes:@{ NSFontAttributeName: XRXSerif(16), NSForegroundColorAttributeName: XRXInk(_night) } forState:UIControlStateNormal];
    s.accessibilityLabel = label;
    [s.heightAnchor constraintEqualToConstant:40].active = YES;
    [s addAction:[UIAction actionWithHandler:^(UIAction *action) { then(((UISegmentedControl *)action.sender).selectedSegmentIndex); }] forControlEvents:UIControlEventValueChanged];
    UIStackView *under = [UIStackView new];
    under.distribution = UIStackViewDistributionFillEqually;
    for (NSString *note in notes) {
        UILabel *l = [self small:note];
        l.textAlignment = NSTextAlignmentCenter;
        [under addArrangedSubview:l];
    }
    UIStackView *all = [[UIStackView alloc] initWithArrangedSubviews:@[ s, under ]];
    all.axis = UILayoutConstraintAxisVertical;
    all.spacing = 6;
    return all;
}

- (UIView *)languageControl {
    NSArray *codes = @[ @"", @"zh", @"en" ];
    NSUInteger now = [codes indexOfObject:XRXPrefString(kXRXLanguage) ?: @""];
    UIView *pick = [self choices:@[ XRXT(@"跟随系统"), @"中文", @"English" ] notes:@[] picked:now == NSNotFound ? 0 : now label:XRXT(@"语言") then:^(NSInteger i) {
        XRXWritePref(kXRXLanguage, codes[i], NO);
        // 等选中的那块滑到位再换整页的字
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [UIView transitionWithView:self.view duration:.35 options:UIViewAnimationOptionTransitionCrossDissolve animations:^{ [self rebuild]; } completion:nil];
        });
    }];
    UIStackView *s = [[UIStackView alloc] initWithArrangedSubviews:@[ [self row:XRXT(@"语言") hint:nil right:nil], pick ]];
    s.axis = UILayoutConstraintAxisVertical;
    s.layoutMarginsRelativeArrangement = YES;
    s.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, 0, 8, 0);
    return s;
}

- (UIView *)stayControl {
    static const double times[3] = { .5, 1, 2 };
    double now = XRXDropStay();
    UIView *pick = [self choices:@[ XRXT(@"短"), XRXT(@"标准"), XRXT(@"长") ] notes:@[ XRXT(@"最多 45 分钟"), XRXT(@"最多 90 分钟"), XRXT(@"最多 3 小时") ] picked:now < .75 ? 0 : now > 1.5 ? 2 : 1 label:XRXT(@"水珠停留时间") then:^(NSInteger i) {
        XRXWritePref(kXRXDropStay, @(times[i]), YES);
    }];
    UIStackView *s = [[UIStackView alloc] initWithArrangedSubviews:@[ [self row:XRXT(@"水珠停留时间") hint:nil right:nil], pick ]];
    s.axis = UILayoutConstraintAxisVertical;
    s.layoutMarginsRelativeArrangement = YES;
    s.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, 0, 8, 0);
    return s;
}

// 三档帧率，正下方写推荐程度
- (UIView *)rateControl {
    static const int rates[3] = { 30, 60, 120 };
    BOOL fast = UIScreen.mainScreen.maximumFramesPerSecond >= 120;   // 屏幕到不了 120 的机型只给两档
    NSArray<NSString *> *words = fast ? @[ XRXT(@"强烈推荐"), XRXT(@"可选"), XRXT(@"不推荐") ] : @[ XRXT(@"强烈推荐"), XRXT(@"可选") ];
    double now = XRXPrefDouble(kXRXDropRate, 30);
    UIStackView *all = (UIStackView *)[self choices:fast ? @[ @"30", @"60", @"120" ] : @[ @"30", @"60" ] notes:words picked:now <= 30 ? 0 : now >= 120 && fast ? 2 : 1 label:XRXT(@"水珠流畅度，每秒帧数") then:^(NSInteger i) {
        XRXWritePref(kXRXDropRate, @(rates[i]), YES);
    }];
    if (fast) {
        [all addArrangedSubview:[self small:XRXT(@"120 的耗电约为 30 的三倍")]];
        [all setCustomSpacing:10 afterView:all.arrangedSubviews[1]];
    }
    return all;
}

- (UIView *)momentRow {
    UIDatePicker *picker = [UIDatePicker new];
    picker.datePickerMode = UIDatePickerModeDateAndTime;
    picker.preferredDatePickerStyle = UIDatePickerStyleCompact;
    picker.tintColor = XRXAmber(_night);
    picker.locale = [NSLocale localeWithLocaleIdentifier:XRXEnglish() ? @"en" : @"zh_CN"];
    picker.timeZone = self.placeZone ?: NSTimeZone.localTimeZone;   // 按光影所在地的当地时间，不按手机时区
    double at = XRXPrefDouble(kXRXFixedTimeAt, 0);
    picker.date = at > 0 ? [NSDate dateWithTimeIntervalSince1970:at] : NSDate.date;
    [picker addAction:[UIAction actionWithHandler:^(UIAction *action) {
        XRXWritePref(kXRXFixedTimeAt, @(((UIDatePicker *)action.sender).date.timeIntervalSince1970), YES);
    }] forControlEvents:UIControlEventValueChanged];
    UILabel *note = [self small:[NSString stringWithFormat:XRXT(@"当地时间\n%@"), self.placeName.length ? self.placeName : XRXT(@"本机")]];
    UILabel *why = [self small:XRXT(@"光影会停在这个时刻，关闭后恢复随时间变化")];
    why.numberOfLines = 0;
    UIStackView *s = [[UIStackView alloc] initWithArrangedSubviews:@[ [self line:note right:picker height:48], why ]];
    s.axis = UILayoutConstraintAxisVertical;
    s.spacing = 4;
    s.layoutMarginsRelativeArrangement = YES;
    s.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, 0, 10, 0);
    return s;
}

#pragma mark - 去别处

- (void)say:(NSString *)title body:(NSString *)body action:(NSString *)name style:(UIAlertActionStyle)style then:(void (^)(void))then {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:body preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:then ? XRXT(@"取消") : XRXT(@"好") style:UIAlertActionStyleCancel handler:nil]];
    if (then) [a addAction:[UIAlertAction actionWithTitle:name style:style handler:^(UIAlertAction *x) { then(); }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)checkUpdate {
    if (_checking) return;
    _checking = YES;
    __weak typeof(self) weak = self;
    XRXCheckUpdate(^(NSString *message, NSURL *page) {
        typeof(self) me = weak;
        if (!me) return;
        me->_checking = NO;
        if (!me.view.window || me.presentedViewController) return;
        [me say:message body:nil action:XRXT(@"查看") style:UIAlertActionStyleDefault then:page ? ^{ [UIApplication.sharedApplication openURL:page options:@{} completionHandler:nil]; } : nil];
    });
}

- (void)openDiscord { [UIApplication.sharedApplication openURL:XRXDiscordURL() options:@{} completionHandler:nil]; }
- (void)openFeedback { [UIApplication.sharedApplication openURL:XRXFeedbackURL() options:@{} completionHandler:nil]; }

- (void)copyInfo {
    UIPasteboard.generalPasteboard.string = XRXProblemInfo();
    [self say:XRXT(@"已复制") body:XRXT(@"可以粘贴到反馈里，不含城市信息") action:nil style:UIAlertActionStyleDefault then:nil];
}

- (void)askReset {
    [self say:XRXT(@"恢复默认设置？") body:XRXT(@"开关和滑块将恢复默认，已选的城市和光敏设置保持不变") action:XRXT(@"恢复") style:UIAlertActionStyleDestructive then:^{
        XRXResetSettings();
        [UIView transitionWithView:self.view duration:.5 options:UIViewAnimationOptionTransitionCrossDissolve animations:^{ [self rebuild]; } completion:nil];
    }];
}

- (void)openPreview {
    XRXPreviewController *p = [XRXPreviewController new];
    p.night = _night;
    p.dusk = _dusk;
    [self.navigationController pushViewController:p animated:YES];
}
- (void)openCities {
    XRXCityController *c = [XRXCityController new];
    c.night = _night;
    c.dusk = _dusk;
    [self.navigationController pushViewController:c animated:YES];
}

#pragma mark - 时区

// 插件算太阳用的地点：调试版有假地点文件就用它，否则「我这里」。时区按顺序找：
// 存下的「我这里」时区 → 收藏里同一个城市的时区 → 按坐标反查（要联网）→ 手机时区
- (void)resolvePlaceZone {
    double lat = 0, lon = 0;
    BOOL have = NO;
    NSString *zoneName = nil, *savedName = nil;
#if XRX_DEBUG
    NSString *fake = [NSString stringWithContentsOfFile:@"/var/mobile/Library/Caches/com.xyrith.xrxichuang.fake-location"
                                               encoding:NSUTF8StringEncoding error:nil];
    NSArray *parts = [[fake stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsSeparatedByString:@","];
    if (parts.count == 2) { lat = [parts[0] doubleValue]; lon = [parts[1] doubleValue]; have = YES; }
#endif
    if (!have && XRXPrefHere(&lat, &lon)) {
        have = YES;
        zoneName = XRXPrefString(kXRXHereTimeZone);
        savedName = XRXPrefString(kXRXHereName);
    }
    // 收藏里坐标最接近（0.3° 以内）的城市
    XRXSavedLocation *city = nil;
    double best = 0.3;
    if (have) for (XRXSavedLocation *c in XRXLoadSavedCities(&(NSString *){ nil })) {
        double d = hypot(c.latitude - lat, c.longitude - lon);
        if (d < best) { best = d; city = c; }
    }
    if (!zoneName) zoneName = city.timeZone;
    NSTimeZone *zone = zoneName ? [NSTimeZone timeZoneWithName:zoneName] : nil;
    // 存下的名字优先：定位来的地点附近可能正好收藏着另一座城市
    self.placeName = savedName ?: city.name ?: (have ? XRXPrefString(kXRXHereName) : XRXT(@"本机"));
    self.placeZone = zone ?: NSTimeZone.localTimeZone;
    if (zone || !have) return;
    // 收藏里没有这个地点：先按手机时区显示，反查到了再换
    if (!self.geocoder) self.geocoder = [CLGeocoder new];
    [self.geocoder cancelGeocode];
    __weak typeof(self) weakSelf = self;
    [self.geocoder reverseGeocodeLocation:[[CLLocation alloc] initWithLatitude:lat longitude:lon]
                        completionHandler:^(NSArray<CLPlacemark *> *marks, NSError *error) {
        CLPlacemark *mark = marks.firstObject;
        if (!mark.timeZone) return;
        weakSelf.placeZone = mark.timeZone;
        weakSelf.placeName = mark.locality;
        [weakSelf rebuild];
    }];
}
@end
