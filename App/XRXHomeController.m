#import "XRXHomeController.h"
#import "XRXChristmas.h"
#import "XRXLang.h"
#import "XRXOutside.h"
#import "XRXPrefs.h"
#import "XRXPaper.h"

#define XRX_STAY_SECONDS 2.0   // 停多久再进设置页

// 一串灯沿一道弧挂着，远近虚实不一；位置是写死的，每次看都一样
static UIImage *XRXLightsImage(CGFloat width) {
    static const struct { double x, y, r, v; } bulbs[] = { { .02, 6, 6.6, .55 }, { .165, 13, 9.4, .66 }, { .28, 25, 6.4, .56 }, { .385, 24, 8.4, .62 }, { .49, 31, 7.4, .48 },
        { .61, 30, 11.6, .86 }, { .71, 26, 9.8, .78 }, { .835, 13, 10.6, .84 }, { .975, 3, 7.4, .74 } };
    CGFloat pad = 40;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(width, 40 + pad * 2)] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        for (size_t i = 0; i < sizeof bulbs / sizeof *bulbs; i++) {
            CGPoint at = CGPointMake(bulbs[i].x * width, pad + bulbs[i].y);
            double r = bulbs[i].r, v = bulbs[i].v * .46;
            UIColor *warm = [UIColor colorWithRed:1 green:.74 blue:.42 alpha:1];
            NSArray *halo = @[ (id)[warm colorWithAlphaComponent:v * .26].CGColor, (id)[warm colorWithAlphaComponent:v * .10].CGColor, (id)[warm colorWithAlphaComponent:0].CGColor ];
            NSArray *core = @[ (id)[warm colorWithAlphaComponent:v].CGColor, (id)[warm colorWithAlphaComponent:v].CGColor, (id)[warm colorWithAlphaComponent:0].CGColor ];
            CGGradientRef a = CGGradientCreateWithColors(space, (__bridge CFArrayRef)halo, (CGFloat[]){ 0, .45, 1 });
            CGGradientRef b = CGGradientCreateWithColors(space, (__bridge CFArrayRef)core, (CGFloat[]){ 0, .74, 1 });
            CGContextDrawRadialGradient(ctx.CGContext, a, at, 0, at, r * 3.4, 0);
            CGContextDrawRadialGradient(ctx.CGContext, b, at, 0, at, r * 1.12, 0);
            CGGradientRelease(a);
            CGGradientRelease(b);
        }
        CGColorSpaceRelease(space);
    }];
}

@implementation XRXHomeController {
    XRXWallLight *_wall;
    UILabel *_name, *_place, *_title;
    UIView *_veil;
    UIImageView *_lights;   // 圣诞那三天，天黑后墙上一串虚掉的灯
    BOOL _darkTop, _leaving;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = XRXT(@"西窗");
    self.view.backgroundColor = UIColor.blackColor;
    _wall = [[XRXWallLight alloc] initWithFrame:self.view.bounds];
    _wall.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _wall.isAccessibilityElement = NO;
    [self.view addSubview:_wall];
    _veil = [[UIView alloc] initWithFrame:self.view.bounds];
    _veil.autoresizingMask = _wall.autoresizingMask;
    _veil.backgroundColor = [UIColor colorWithRed:.07 green:.07 blue:.11 alpha:1];
    [self.view addSubview:_veil];

    _lights = [UIImageView new];
    _lights.hidden = YES;
    [self.view addSubview:_lights];

    _name = [UILabel new];
    _name.numberOfLines = 0;
    _name.attributedText = XRXSet(@"西\n窗", 20, 0, 28);
    _name.accessibilityLabel = XRXT(@"西窗");
    _place = [UILabel new];
    _title = [UILabel new];
    _title.adjustsFontSizeToFitWidth = YES;
    _title.accessibilityTraits = UIAccessibilityTraitHeader;
    UIStackView *words = [[UIStackView alloc] initWithArrangedSubviews:@[ _title, _place ]];
    words.axis = UILayoutConstraintAxisVertical;
    words.alignment = UIStackViewAlignmentLeading;
    [words setCustomSpacing:7 afterView:_title];
    for (UIView *v in @[ _name, words ]) { v.translatesAutoresizingMaskIntoConstraints = NO; [self.view addSubview:v]; }
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_name.topAnchor constraintEqualToAnchor:safe.topAnchor constant:14],
        [_name.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-38],
        [words.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:38],
        [words.trailingAnchor constraintLessThanOrEqualToAnchor:safe.trailingAnchor constant:-30],
        [words.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-72],
    ]];
    self.view.accessibilityViewIsModal = YES;
    [self.view addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(leave)]];
}

// 灯挂在「西窗」两个字下面，不压着字
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat w = self.view.bounds.size.width;
    if (_lights.hidden || w < 1) return;
    if (_lights.image.size.width != w) _lights.image = XRXLightsImage(w);
    _lights.frame = CGRectMake(0, self.view.safeAreaInsets.top + 52, w, _lights.image.size.height);
}

- (void)coverController:(UIViewController *)parent {
    [parent addChildViewController:self];
    self.view.frame = parent.view.bounds;
    self.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [parent.view addSubview:self.view];
    [self didMoveToParentViewController:parent];
    [self lookOutside];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [_wall arrive];
#if XRX_DEBUG
    if ([self.pretend containsString:@"hold"]) return;
#endif
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(XRX_STAY_SECONDS * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self leave]; });
}

- (void)leave {
    if (_leaving) return;
    _leaving = YES;
    self.view.userInteractionEnabled = NO;
    [self.parentViewController setNeedsStatusBarAppearanceUpdate];
    [UIView animateWithDuration:.5 delay:0 options:UIViewAnimationOptionCurveEaseInOut animations:^{ self.view.alpha = 0; } completion:^(BOOL done) {
        [self willMoveToParentViewController:nil];
        [self.view removeFromSuperview];
        [self removeFromParentViewController];
        UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, nil);
    }];
}

- (BOOL)leaving { return _leaving; }
- (UIStatusBarStyle)preferredStatusBarStyle { return _darkTop ? UIStatusBarStyleDarkContent : UIStatusBarStyleLightContent; }

- (void)lookOutside {
#if XRX_DEBUG
    XRXOutside out = XRXLookOutside(self.pretend);
#else
    XRXOutside out = XRXLookOutside(nil);
#endif
    XRXHomeState s = out.state;
    XRXWallLook look = out.look;
    _wall.look = look;
    BOOL veiled = out.night && XRXWallLuminance(look, NO) > .5;   // 窗外是白天，这边却是晚上：别晃眼
    _veil.alpha = veiled ? .68 : 0;
    NSString *place = s.hasPlace ? XRXPrefString(kXRXHereName) : nil;
    _place.hidden = !place.length;
    _place.attributedText = XRXSet(place ?: @"", 16, 1.6, 22);
    int christmas = XRXChristmasToday();
    _lights.hidden = !christmas || !out.night;
    [self.view setNeedsLayout];
    NSString *words = XRXT(XRXHomeWordsFor(s));
    if (s.hasPlace && christmas) words = christmas == 24 ? XRXT(@"平安夜快乐") : XRXT(@"圣诞快乐");
    else if (s.hasPlace && XRXNewYearToday()) words = XRXT(@"元旦快乐");
    _title.attributedText = XRXSet(words, 32, XRXEnglish() ? .3 : 3.2, 42);

    UIColor *deep = [UIColor colorWithRed:.20 green:.16 blue:.13 alpha:1], *pale = [UIColor colorWithRed:.98 green:.92 blue:.86 alpha:1];
    UIColor *low = !veiled && XRXWallLuminance(look, YES) > .47 ? deep : pale;
    BOOL darkTop = !veiled && XRXWallLuminance(look, NO) > .5;
    _name.textColor = [darkTop ? deep : pale colorWithAlphaComponent:.8];
    _title.textColor = low;
    _place.textColor = [low colorWithAlphaComponent:.7];
    if (darkTop != _darkTop) { _darkTop = darkTop; [self setNeedsStatusBarAppearanceUpdate]; }
}
@end
