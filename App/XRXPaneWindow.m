#import "XRXPaneWindow.h"
#import "XRXLang.h"
#import "XRXPaper.h"
#import "XRXPrefs.h"
#import "XRXShutter.h"

typedef NS_ENUM(NSInteger, XRXPaneKind) { XRXPaneShadow, XRXPaneRim, XRXPaneMoon, XRXPaneRain, XRXPaneSnow, XRXPaneFog, XRXPaneCount };
static NSString *XRXPaneKey(XRXPaneKind k) { return @[ kXRXShadows, kXRXRim, kXRXMoonlight, kXRXRain, kXRXSnow, kXRXFog ][k]; }
static NSString *XRXPaneName(XRXPaneKind k) { return @[ XRXT(@"影子"), XRXT(@"亮边"), XRXT(@"月光"), XRXT(@"雨"), XRXT(@"雪"), XRXT(@"雾") ][k]; }
static NSString *XRXPaneHint(XRXPaneKind k) {
    return @[ XRXT(@"太阳照进来时，图标投下的影子"), XRXT(@"图标朝光一侧的细亮边"), XRXT(@"天黑后，按月亮的方位和圆缺投下的影子"),
              XRXT(@"下雨时的雨丝，和雨停后窗上的水珠"), XRXT(@"飘雪，久了会积在图标上"), XRXT(@"从上往下压的雾") ][k];
}
static UIColor *XRXRGBA(int v, CGFloat a) { return [UIColor colorWithRed:(v >> 16) / 255. green:(v >> 8 & 255) / 255. blue:(v & 255) / 255. alpha:a]; }

@interface XRXPane : UIControl
@property (nonatomic) XRXPaneKind kind;
@property (nonatomic) BOOL night;
- (void)setOpen:(BOOL)open animated:(BOOL)animated;
@end

@implementation XRXPane {
    UIImageView *_picture;
    XRXShutter *_shutter;
    UIView *_dusk;
    UILabel *_name;
    BOOL _open;
}
- (instancetype)initWithKind:(XRXPaneKind)kind {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _kind = kind;
    _open = YES;
    self.clipsToBounds = YES;
    self.layer.cornerRadius = 2;
    // 画面由 tools/home/panes.py 算好：同一面墙、同一只铁铃的影子，六种光
    _picture = [[UIImageView alloc] initWithImage:[UIImage imageNamed:[NSString stringWithFormat:@"pane-%ld.jpg", (long)kind]]];
    _picture.contentMode = UIViewContentModeScaleAspectFill;
    _shutter = [XRXShutter new];
    _dusk = [UIView new];
    _dusk.backgroundColor = XRXRGBA(0x14141F, 1);
    _name = XRXLabel(XRXPaneName(kind), 16, nil);
    for (UIView *v in @[ _picture, _shutter, _dusk, _name ]) { v.userInteractionEnabled = NO; [self addSubview:v]; }
    _name.layer.shadowOffset = CGSizeZero;
    _name.layer.shadowRadius = 3;
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = XRXPaneName(kind);
    self.accessibilityHint = XRXPaneHint(kind);
    [self tint];
    return self;
}
- (UIAccessibilityTraits)accessibilityTraits { return UIAccessibilityTraitButton; }
- (NSString *)accessibilityValue { return _open ? XRXT(@"开着") : XRXT(@"关着"); }
- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize s = self.bounds.size;
    if (s.width < 1) return;
    _picture.frame = _dusk.frame = _shutter.frame = self.bounds;
    CGSize n = [_name sizeThatFits:s];
    _name.frame = CGRectMake(15, s.height - n.height - 5, n.width, n.height);
}
// 夜里压暗；窗板本来就浅，再多压一点
- (void)darken { _dusk.alpha = _night ? (_open ? .4 : .6) : 0; }
- (void)tint {
    BOOL pale = _night || _open;   // 画面左下角都压暗过，窗板是浅的
    _name.textColor = pale ? XRXRGBA(0xF3ECE0, _open ? 1 : .8) : XRXRGBA(0x33291F, _open ? 1 : .78);
    _name.layer.shadowOpacity = pale ? .55 : 0;
}
- (void)setNight:(BOOL)night { _night = night; [self darken]; [self tint]; }
- (void)setOpen:(BOOL)open animated:(BOOL)animated {
    _open = open;
    if (animated && UIAccessibilityIsReduceMotionEnabled()) {
        [UIView transitionWithView:self duration:.3 options:UIViewAnimationOptionTransitionCrossDissolve animations:^{
            [self->_shutter setClosed:!open animated:NO];
            [self darken];
            [self tint];
        } completion:nil];
        return;
    }
    [_shutter setClosed:!open animated:animated];
    if (!animated) { [self darken]; [self tint]; return; }
    [UIView animateWithDuration:.6 animations:^{ [self darken]; }];
    [UIView transitionWithView:_name duration:.45 options:UIViewAnimationOptionTransitionCrossDissolve animations:^{ [self tint]; } completion:nil];
}
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    [UIView animateWithDuration:.15 animations:^{ self->_picture.alpha = highlighted ? .85 : 1; }];
}
@end

@implementation XRXPaneWindow {
    NSMutableArray<XRXPane *> *_panes;
    UIView *_frame;
    CAGradientLayer *_sill;
}
static const CGFloat kBar = 9, kEdge = 11, kPaneHeight = 118, kSill = 13;

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _panes = [NSMutableArray array];
    _frame = [UIView new];
    _frame.layer.cornerRadius = 9;
    self.layer.shadowColor = XRXRGBA(0x3A2C20, 1).CGColor;
    self.layer.shadowOffset = CGSizeMake(0, 12);
    self.layer.shadowRadius = 14;
    self.layer.shadowOpacity = .2;
    [self addSubview:_frame];
    _sill = [CAGradientLayer layer];
    _sill.cornerRadius = 3;
    [self.layer addSublayer:_sill];
    for (int i = 0; i < XRXPaneCount; i++) {
        XRXPane *p = [[XRXPane alloc] initWithKind:i];
        [p addTarget:self action:@selector(tap:) forControlEvents:UIControlEventTouchUpInside];
        [_panes addObject:p];
        [_frame addSubview:p];
    }
    [self setNight:NO];
    [self reload];
    return self;
}
- (CGSize)intrinsicContentSize { return CGSizeMake(UIViewNoIntrinsicMetric, kEdge * 2 + kBar * 2 + kPaneHeight * 3 + kSill); }
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height - kSill, pw = (w - kEdge * 2 - kBar) / 2;
    _frame.frame = CGRectMake(0, 0, w, h);
    for (int i = 0; i < XRXPaneCount; i++) _panes[i].frame = CGRectMake(kEdge + (i % 2) * (pw + kBar), kEdge + (i / 2) * (kPaneHeight + kBar), pw, kPaneHeight);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _sill.frame = CGRectMake(-10, h, w + 20, kSill);
    self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, w, h + kSill) cornerRadius:9].CGPath;
    [CATransaction commit];
}
- (void)setNight:(BOOL)night {
    _night = night;
    _frame.backgroundColor = night ? XRXRGBA(0x574C44, 1) : XRXRGBA(0xFBF5EA, 1);
    _sill.colors = night ? @[ (id)XRXRGBA(0x665A50, 1).CGColor, (id)XRXRGBA(0x453B34, 1).CGColor ] : @[ (id)XRXRGBA(0xFFFAF0, 1).CGColor, (id)XRXRGBA(0xE6D9C6, 1).CGColor ];
    for (XRXPane *p in _panes) p.night = night;
}
- (void)reload { for (XRXPane *p in _panes) [p setOpen:XRXPrefBool(XRXPaneKey(p.kind), YES) animated:NO]; }
- (void)tap:(XRXPane *)pane {
    BOOL open = !XRXPrefBool(XRXPaneKey(pane.kind), YES);
    XRXWritePref(XRXPaneKey(pane.kind), @(open), YES);
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleSoft] impactOccurred];
    [pane setOpen:open animated:YES];
    if (_changed) _changed();
}
@end
