// 夜晚调暗：天黑后整个主屏幕（壁纸、图标、Dock）盖一层半透明黑色，暗多少跟太阳落下去多深走。
//
// 挂法：壁纸在自己的窗口（_SBWallpaperSecureWindow，层级 −3），主屏幕在
// SBHomeScreenWindow（−2），通知中心、App 切换器、状态栏都在更上面的窗口里。所以暗色层挂在
// SBHomeScreenView 的最上面：盖得住它下面的壁纸窗口和主屏幕内容，又碰不到通知中心和打开的 App。
// 纯 CALayer，不参与 hitTest、不挡触摸。SBHomeScreenView 会临时加子视图（比如拖动图标时），
// 排在它后面就会盖在暗色上、露出没调暗的颜色，所以给它一个很高的 zPosition，同层的兄弟永远在它下面。
//
// 多任务界面：进去约 1 秒后系统把 SBIconContentView 藏起来，背景改用一张桌面快照来模糊。
// 快照是连同暗色层一起拍的，再垫在暗色层下面就成了两层暗，
// 画面会突然变暗一截。所以图标层藏着的时候撤掉暗色层，由快照里那一层来暗；图标层回来时再盖上。
//
// 打开 App / 回桌面的缩放动画：在多任务窗口（层级 5）里，比主屏幕高，
// 暗色层盖不到。缩小时 App 画面本身是透明的，看到的是 SBFluidSwitcherIconOverlayView 里的一个 SBIconView，
// 系统随大小把它淡入淡出。所以给这个图标层挂一个 multiplyColor 滤镜（乘灰色），RGB 乘 (1 − 暗度)，和盖一层同样不透明度的黑一样暗；
// 由 render server 画，不逐帧算，形状就是图标本身，不会露角。

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "XRXDebug.h"
#import "XRXClock.h"
#import "XRXScheduler.h"
#import "XRXPrefs.h"
#import "XRXShadowMath.h"
#import "XRXSunMoon.h"
#import "XRXWeather.h"
#import "XRXCondition.h"
#import "XRXLayerUtil.h"

@interface SBHomeScreenView : UIView
@end

#define XRX_FAKE_DIM_FILE @"/var/mobile/Library/Caches/com.xyrith.xrxichuang.fake-dim"
#define XRX_FAKE_TINT_FILE @"/var/mobile/Library/Caches/com.xyrith.xrxichuang.fake-tint"

// 黄金时刻的暖光：日出后、日落前太阳很低的那一阵，现实里照进屋的光是金色的，整间都染上一点暖。
// 只在这时候有——白天大部分时间桌面不变色，不改用户壁纸的颜色，也不跟系统的原彩 / 夜览抢。
// 挂在暗色层正下方，按「多低」和天况（晴天最满，阴天没有）给。
// 颜色用淡琥珀、滤色混合。早先用的香槟白盖在深色壁纸上是一层灰雾，看不出是夕阳。三种样式（调试版 fake-tint「样式 强度」可切）：
//   beam  从迎光一侧斜照进来的一片光，越往背光一侧越淡（默认）
//   soft  柔光混合，整屏
//   wash  普通叠加，整屏
typedef NS_ENUM(NSInteger, XRXTintStyle) { XRXTintNone, XRXTintWash, XRXTintSoft, XRXTintBeam };
// 要不要由 App 里的开关决定（kXRXGoldenHour，默认关）
#define XRX_TINT_DEFAULT_STYLE    XRXTintBeam
#define XRX_TINT_DEFAULT_STRENGTH 0.45
static XRXTintStyle gTintStyle = XRX_TINT_DEFAULT_STYLE;
static double gTintStrength = XRX_TINT_DEFAULT_STRENGTH;
static double gTint;          // 此刻该有的不透明度
static double gLightX, gLightY = -1;  // 光从哪边来（屏幕坐标的单位向量）
static CAGradientLayer *gTintLayer;

// 夜里最暗时黑层的不透明度：App 里的滑块（XRX_DIM_MIN～MAX）；调试版 fake-dim 文件在时以它为准
static double gDimStrength = XRX_DIM_DEFAULT;
#if XRX_DEBUG
static BOOL gHasFakeDim;
#endif

static void XRXReadDimStrength(void) {
#if XRX_DEBUG
    if (gHasFakeDim) return;
#endif
    double value = XRXPrefDouble(kXRXDimStrength, XRX_DIM_DEFAULT);
    gDimStrength = MAX(XRX_DIM_MIN, MIN(XRX_DIM_MAX, value));
}
static double gDim;  // 此刻该有的不透明度
static CALayer *gDimLayer;
static __weak UIView *gHomeView;
static __weak UIView *gIconContent;  // SBHomeScreenView 里的 SBIconContentView

@interface SBIconContentView : UIView
@end

#pragma mark - 缩放动画里的图标

@interface SBFluidSwitcherIconOverlayView : UIView
@end

@interface CAFilter : NSObject
+ (instancetype)filterWithType:(NSString *)type;
@end

static NSHashTable<UIView *> *gZoomIcons;  // 见过的 SBFluidSwitcherIconOverlayView（弱引用）

static void XRXDimZoomIcon(UIView *overlay) {
    float k = 1 - (float)gDim;
    if (k >= 0.999f) {
        if (overlay.layer.filters.count) overlay.layer.filters = nil;
        return;
    }
    // 乘一个灰色：RGB × k，透明度不变
    CAFilter *filter = [objc_getClass("CAFilter") filterWithType:@"multiplyColor"];
    [filter setValue:(id)[UIColor colorWithWhite:k alpha:1].CGColor forKey:@"inputColor"];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    overlay.layer.filters = @[ filter ];
    [CATransaction commit];
    XRXDebugLog(@"[Night] 缩放图标 %p 挂滤镜 k=%.2f filter=%@ → filters=%lu", overlay, k, filter, (unsigned long)overlay.layer.filters.count);
}

static void XRXDimZoomIcons(void) {
    for (UIView *overlay in gZoomIcons.allObjects) XRXDimZoomIcon(overlay);
}


#if XRX_DEBUG
// 调试版：fake-tint 写「wash|soft|beam|none 强度」盖过默认，没有文件就用默认
static void XRXReloadFakeTint(void) {
    NSString *text = [NSString stringWithContentsOfFile:XRX_FAKE_TINT_FILE encoding:NSUTF8StringEncoding error:nil];
    if (!text.length) {
        gTintStyle = XRX_TINT_DEFAULT_STYLE;
        gTintStrength = XRX_TINT_DEFAULT_STRENGTH;
        return;
    }
    NSArray *parts = [[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsSeparatedByString:@" "];
    NSString *name = parts.firstObject;
    XRXTintStyle style = [name isEqualToString:@"wash"] ? XRXTintWash : [name isEqualToString:@"soft"] ? XRXTintSoft
                       : [name isEqualToString:@"beam"] ? XRXTintBeam : XRXTintNone;
    double strength = parts.count > 1 ? MAX(0.0, MIN(1.0, [parts[1] doubleValue])) : 0;
    if (style != gTintStyle || strength != gTintStrength) XRXDebugLog(@"[Night] 暖光 %@ %.2f", name ?: @"关", strength);
    gTintStyle = style;
    gTintStrength = strength;
}

// 调试版：fake-dim 写一个 0～0.9 的数，盖过 App 里的最暗程度，方便挑档位；删掉文件就回到 App 的设置
static void XRXReloadFakeDim(void) {
    NSString *text = [NSString stringWithContentsOfFile:XRX_FAKE_DIM_FILE encoding:NSUTF8StringEncoding error:nil];
    gHasFakeDim = text.length > 0;
    if (!gHasFakeDim) { XRXReadDimStrength(); return; }
    double value = text.doubleValue;
    if (value < 0) value = 0;
    if (value > 0.9) value = 0.9;
    if (value != gDimStrength) XRXDebugLog(@"[Night] 最暗程度 %.2f", value);
    gDimStrength = value;
}

// 第一次挂上时把 SBHomeScreenView 的位置和子视图记下来，确认层级
static void XRXLogHome(UIView *home) {
    static BOOL logged;
    if (logged) return;
    logged = YES;
    NSMutableArray *names = [NSMutableArray array];
    for (UIView *v in home.subviews)
        [names addObject:[NSString stringWithFormat:@"%@ z=%.0f %@", NSStringFromClass(v.class), v.layer.zPosition, NSStringFromCGRect(v.frame)]];
    XRXDebugLog(@"[Night] SBHomeScreenView frame=%@ window=%@ 子视图：%@", NSStringFromCGRect(home.frame),
                NSStringFromClass(home.window.class), [names componentsJoinedByString:@" | "]);
}
#endif

static void XRXApplyTint(UIView *home, BOOL snapshotted, BOOL animated) {
    if ((gTintStyle == XRXTintNone || gTint <= 0) && !gTintLayer) return;   // 没用到就不建层
    if (!gTintLayer) {
        gTintLayer = [CAGradientLayer layer];
        gTintLayer.opacity = 0;
        gTintLayer.zPosition = 9999;
        XRXNoHitTest(gTintLayer);
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (gTintLayer.superlayer != home.layer) [home.layer insertSublayer:gTintLayer below:gDimLayer];
    gTintLayer.frame = home.bounds;
    UIColor *amber = [UIColor colorWithRed:1.0 green:0.80 blue:0.52 alpha:1];
    switch (gTintStyle) {
        case XRXTintSoft:
            gTintLayer.compositingFilter = @"softLightBlendMode";
            gTintLayer.colors = @[ (id)amber.CGColor, (id)amber.CGColor ];
            break;
        case XRXTintBeam: {
            gTintLayer.compositingFilter = @"screenBlendMode";
            // 先快后慢地褪，末尾没有一道看得见的边
            gTintLayer.colors = @[ (id)amber.CGColor, (id)[amber colorWithAlphaComponent:.56].CGColor, (id)[amber colorWithAlphaComponent:.25].CGColor, (id)[amber colorWithAlphaComponent:.06].CGColor, (id)[amber colorWithAlphaComponent:0].CGColor ];
            // 从迎光一侧的屏幕边缘照进来，过了屏幕中间一点就褪完
            gTintLayer.startPoint = CGPointMake(0.5 + 0.7 * gLightX, 0.5 + 0.7 * gLightY);
            gTintLayer.endPoint = CGPointMake(0.5 - 0.2 * gLightX, 0.5 - 0.2 * gLightY);
            break;
        }
        default:
            gTintLayer.compositingFilter = nil;
            gTintLayer.colors = @[ (id)amber.CGColor, (id)amber.CGColor ];
            break;
    }
    [CATransaction commit];
    float target = snapshotted || gTintStyle == XRXTintNone ? 0 : (float)gTint;
    if (gTintLayer.opacity == target) return;
    [CATransaction begin];
    [CATransaction setDisableActions:!animated || snapshotted];
    [CATransaction setAnimationDuration:1.0];
    gTintLayer.opacity = target;
    [CATransaction commit];
}

static void XRXApplyDim(BOOL animated) {
    UIView *home = gHomeView;
    if (!home || !home.window) return;
    if (!gDimLayer) {
        gDimLayer = [CALayer layer];
        gDimLayer.backgroundColor = UIColor.blackColor.CGColor;
        gDimLayer.opacity = 0;
        gDimLayer.zPosition = 10000;
        XRXNoHitTest(gDimLayer);   // 不然夜里盖住下划搜索，点建议里的 App 没反应（见 XRXLayerUtil.h）
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (gDimLayer.superlayer != home.layer || home.layer.sublayers.lastObject != gDimLayer) {
        [home.layer addSublayer:gDimLayer];
    }
    gDimLayer.frame = home.bounds;
    [CATransaction commit];

    // 图标层被系统藏起来（多任务界面用快照当背景）时，快照里已经有一层暗了
    UIView *content = gIconContent;
    BOOL snapshotted = content && content.superview == home && content.hidden;
    XRXApplyTint(home, snapshotted, animated);
    float target = snapshotted ? 0 : (float)gDim;
    if (gDimLayer.opacity == target) return;
    [CATransaction begin];
    [CATransaction setDisableActions:!animated || snapshotted || gDimLayer.opacity == 0];
    [CATransaction setAnimationDuration:MIN(1.0, XRXSchedulerInterval() > 0 ? XRXSchedulerInterval() : 1.0)];
    gDimLayer.opacity = target;
    [CATransaction commit];
}

// 太阳高度 4° 以下最满，到 9° 褪完；地平线附近由 XRXShadowForLight 的强度负责淡入淡出
static double XRXGoldenHour(double altitude) {
    double lo = 4 * M_PI / 180, hi = 9 * M_PI / 180;
    double t = MAX(0.0, MIN(1.0, (altitude - lo) / (hi - lo)));
    return 1 - t * t * (3 - 2 * t);
}

static void XRXUpdateNight(BOOL animated) {
    double lat, lon;
    XRXReadDimStrength();
    if (!XRXPrefBool(kXRXEnabled, YES) || !XRXPrefBool(kXRXNightDim, YES) || !XRXClockLocation(&lat, &lon)) {
        gDim = 0;
    } else {
        XRXSkyPosition sun = XRXSunPosition(XRXClockNow(), lat, lon);
        gDim = XRXNightness(sun.altitude) * gDimStrength;
    }
    // 暖光：太阳在地平线上、照得进窗时才有；阴天没有直射光就没有
    gTint = 0;
    if (XRXPrefBool(kXRXEnabled, YES) && XRXPrefBool(kXRXGoldenHour, NO) && XRXClockLocation(&lat, &lon)) {
        XRXSkyPosition sun = XRXSunPosition(XRXClockNow(), lat, lon);
        XRXShadow light = XRXShadowForLight(sun, lat, 3.0);
        XRXCondition condition = XRXPrefBool(kXRXWeatherLink, YES) ? XRXWeatherCurrent() : XRXConditionClear;
        double direction = XRXDiffuseForCondition(condition).direction;
        gTint = light.strength * direction * XRXGoldenHour(sun.altitude) * gTintStrength;
        double len = hypot(light.dx, light.dy);
        if (len > 1e-6) { gLightX = -light.dx / len; gLightY = -light.dy / len; }
    }
    XRXApplyDim(animated);
    XRXDimZoomIcons();
}

%group XRXNight
%hook SBHomeScreenView

- (void)didMoveToWindow {
    %orig;
    if (!self.window) return;
    gHomeView = self;
    Class contentClass = objc_getClass("SBIconContentView");
    for (UIView *v in self.subviews) if (contentClass && [v isKindOfClass:contentClass]) gIconContent = v;
#if XRX_DEBUG
    XRXLogHome(self);
#endif
    XRXApplyDim(NO);
}

- (void)layoutSubviews {
    %orig;
    if (gHomeView != self) return;
#if XRX_DEBUG
    static NSUInteger lastCount;
    if (self.subviews.count != lastCount) {
        lastCount = self.subviews.count;
        NSMutableArray *names = [NSMutableArray array];
        for (UIView *v in self.subviews) [names addObject:NSStringFromClass(v.class)];
        XRXDebugLog(@"[Night] SBHomeScreenView 子视图变了：%@", [names componentsJoinedByString:@" | "]);
    }
#endif
    XRXApplyDim(NO);
}

- (void)didAddSubview:(UIView *)subview {
    %orig;
    if ([subview isKindOfClass:objc_getClass("SBIconContentView")]) gIconContent = subview;
    if (gHomeView == self) XRXDebugLog(@"[Night] SBHomeScreenView 加了子视图 %@ %@", NSStringFromClass(subview.class), NSStringFromCGRect(subview.frame));
}

%end

%hook SBIconContentView
- (void)setHidden:(BOOL)hidden {
    BOOL was = self.hidden;
    %orig;
    if (was == hidden || self.superview != gHomeView || !gHomeView) return;
    gIconContent = self;
    XRXApplyDim(NO);
    XRXDebugLog(@"[Night] 图标层 %@ → 暗色层 %.2f", hidden ? @"藏起（快照背景）" : @"回来", gDimLayer.opacity);
}
%end

%hook SBFluidSwitcherIconOverlayView
- (void)didMoveToWindow {
    %orig;
    if (!self.window) return;
    if (!gZoomIcons) gZoomIcons = [NSHashTable weakObjectsHashTable];
    [gZoomIcons addObject:self];
    XRXDebugLog(@"[Night] 缩放图标层进窗口 %p %@ gDim=%.2f", self, NSStringFromClass(self.window.class), gDim);
    XRXDimZoomIcon(self);
}
%end

%end

%ctor {
    if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
    if (XRXModuleOff(@"night")) return;
    Class home = objc_getClass("SBHomeScreenView");
    if (!home || !class_getInstanceMethod(home, @selector(didMoveToWindow)) ||
        !class_getInstanceMethod(home, @selector(layoutSubviews))) {
        XRXDebugLog(@"[Night] 没有 SBHomeScreenView，不启用");
        return;
    }
    %init(XRXNight);
    XRXDebugLog(@"[Night] 已启用");
    dispatch_async(dispatch_get_main_queue(), ^{
#if XRX_DEBUG
        XRXReloadFakeDim();
        XRXReloadFakeTint();
        // 看着桌面时每秒重读 fake-dim，改了文件当场看到明暗
        [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *t) {
            if (!XRXSchedulerVisible()) return;
            double before = gDimStrength, tintBefore = gTintStrength;
            XRXTintStyle styleBefore = gTintStyle;
            XRXReloadFakeDim();
            XRXReloadFakeTint();
            if (before != gDimStrength || tintBefore != gTintStrength || styleBefore != gTintStyle) XRXUpdateNight(YES);
        }];
#endif
        XRXUpdateNight(NO);
        XRXSchedulerAddTick(^(BOOL animated) {
            XRXUpdateNight(animated);
            XRXDebugLog(@"[Night] dim=%.2f（最暗 %.2f）", gDim, gDimStrength);
        });
    });
}
