// 图标积雪（桌面）：中雪、大雪时每个图标头顶慢慢积起雪，摇一摇抖下来。画法在 Effects/XRXSnowCore.m。
//
// 厚度全桌面一个数，按真实时间涨：进 App、锁屏时也在积，隔一阵回来就厚了一截；越厚涨得越慢。
// 只在内存里记，注销后重新积。天气数据过期时先藏起来、不清零，取到新天气还是雪就接着积。
// 雪挂在图标图片里（同影子、亮边，见 XRXShadows.x），翻页、拖动、开文件夹都跟着图标走。
//
// 摇一摇自己看加速度（Shared/XRXShake）：系统的摇动事件要摇得很用力才来，而且只说「摇了」，不说每一下的轻重和方向。
// 加速度计只在看着桌面、而且雪够厚时开，25Hz。开不了时退回系统事件（停在主屏幕时送到 SBHomeScreenWindow）。
#import <UIKit/UIKit.h>
#import <CoreMotion/CoreMotion.h>
#import <objc/runtime.h>
#import "XRXDebug.h"
#import "XRXScheduler.h"
#import "XRXSnow.h"
#import "XRXSnowCore.h"
#import "XRXShake.h"

@interface SBIconView : UIView
@end
@interface SBHomeScreenWindow : UIWindow
@end

// 涨到约 63% 厚要多久（秒）
static const double kSnowTau = 25 * 60, kHeavySnowTau = 12 * 60;
// 抖到最后留下的薄薄一层；积到 kShakeFrom 才值得抖，才开加速度计
static const double kShakeLeft = 0.5, kShakeFrom = 1.0;
// 两下之间至少隔多久；最后一下之后多久内不按时间更新厚度
static const double kShakeGap = 0.16, kShakeQuiet = XRX_SNOW_SHED_SECONDS + 0.3;

static NSHashTable<UIView *> *gIconViews;
static Ivar gImageIvar, gIconIvar;
static Class gIconListClass, gPlainImageClass;
static double gThickness;        // 现在积了多厚（pt）
static double gLastTime;         // 上次算到哪一刻；0 = 没在下
static double gTau;
static BOOL gCapsOn;
static NSTimer *gTimer;
static double gLastShake;
static double gSpeed = 1;
static NSUInteger gWear;          // 抖过几下，雪的起伏跟着换
static CMMotionManager *gMotion;
static XRXShakeDetector gDetector;
static void XRXUpdateMotion(void);

#if XRX_DEBUG
// 调试版：fake-snow 写「speed=30 start=6 shake=0.7」，积雪快多少倍、从多厚开始（只在文件变了时用一次）、要晃多大力（g）
#define XRX_FAKE_SNOW_FILE @"/var/mobile/Library/Caches/com.xyrith.xrxichuang.fake-snow"
static void XRXReloadFakeSnow(void) {
    static NSString *last;
    NSString *text = [NSString stringWithContentsOfFile:XRX_FAKE_SNOW_FILE encoding:NSUTF8StringEncoding error:nil] ?: @"";
    if ([text isEqualToString:last]) return;
    last = text;
    gSpeed = 1;
    gDetector.peakNeeded = 0;
    for (NSString *part in [text componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]) {
        NSArray *kv = [part componentsSeparatedByString:@"="];
        if (kv.count != 2) continue;
        if ([kv[0] isEqualToString:@"speed"]) gSpeed = MAX(0, MIN(1000, [kv[1] doubleValue]));
        else if ([kv[0] isEqualToString:@"shake"]) gDetector.peakNeeded = MAX(0.2, MIN(4, [kv[1] doubleValue]));
        else if ([kv[0] isEqualToString:@"start"]) gThickness = MAX(0, MIN(XRX_SNOW_MAX, [kv[1] doubleValue]));
    }
    XRXDebugLog(@"[Snow] fake-snow 快 %.0f 倍，厚 %.1f", gSpeed, gThickness);
}
#else
static void XRXReloadFakeSnow(void) {}
#endif

static UIView *XRXImageView(UIView *iconView) {
    id v = object_getIvar(iconView, gImageIvar);
    return [v isKindOfClass:UIView.class] ? v : nil;
}

// 图标视图会回收复用，雪的形状跟着图标本身走
static NSUInteger XRXCapSeed(UIView *iconView) {
    id icon = gIconIvar ? object_getIvar(iconView, gIconIvar) : nil;
    NSUInteger shape = ((uintptr_t)(__bridge void *)(icon ?: iconView) >> 4) * 2654435761u >> 7;
    return shape % 8 + 8 * ((shape / 8 + gWear) % 4);
}

static void XRXApplyCap(UIView *iconView, BOOL animated) {
    UIView *image = XRXImageView(iconView);
    // 和影子同样的判断：只给摆在页上、Dock、文件夹里的图标；拖动时留下的空位不画
    BOOL onPage = iconView.window && [iconView.superview isKindOfClass:gIconListClass];
    BOOL empty = object_getClass(image) == gPlainImageClass && image.layer.contents == nil;
    if (!gCapsOn || !image.superview || !onPage || empty) {
        XRXSnowCapHide(iconView, animated);
        return;
    }
    XRXSnowCapApply(iconView, image, gThickness, XRXCapSeed(iconView), animated);
}

static void XRXApplyAll(BOOL animated) {
    for (UIView *iconView in gIconViews.allObjects) XRXApplyCap(iconView, animated);
}

static void XRXGrow(void) {
    XRXReloadFakeSnow();
    double now = NSDate.date.timeIntervalSince1970;
    if (gLastTime > 0 && now > gLastTime && gTau > 0)
        gThickness = XRX_SNOW_MAX - (XRX_SNOW_MAX - gThickness) * exp(-(now - gLastTime) * gSpeed / gTau);
    gLastTime = now;
}

void XRXSnowCapsUpdate(XRXCondition condition, BOOL animated) {
    if (!gIconViews) return;
    BOOL on = condition == XRXConditionSnow || condition == XRXConditionHeavySnow;
    if (on) {
        XRXGrow();
        gTau = condition == XRXConditionHeavySnow ? kHeavySnowTau : kSnowTau;
    } else if (condition != XRXConditionUnknown) {
        gThickness = 0;
        gLastTime = 0;
    }
    if (on != gCapsOn) XRXDebugLog(@"[Snow] 积雪%@ 厚 %.2f 图标 %lu", on ? @"开始" : @"收起", gThickness, (unsigned long)gIconViews.count);
    if (on || gCapsOn) {
        gCapsOn = on;
        XRXApplyAll(animated);
    }
    XRXUpdateMotion();
    // 看着桌面时隔一会儿加厚一点；看不见时不跑，回来那次一起补上
    if (on && XRXSchedulerVisible()) {
        double interval = MAX(0.5, MIN(20, gTau / MAX(gSpeed, 0.01) / 60));
        if (gTimer && fabs(gTimer.timeInterval - interval) < 0.01) return;
        [gTimer invalidate];
        gTimer = [NSTimer scheduledTimerWithTimeInterval:interval repeats:YES block:^(NSTimer *t) {
            if (CACurrentMediaTime() - gLastShake < kShakeQuiet) return;   // 正在抖，别抢先变薄；少算的下次补上
            XRXGrow();
            XRXApplyAll(NO);
            XRXUpdateMotion();
        }];
        gTimer.tolerance = interval * 0.2;
    } else {
        [gTimer invalidate];
        gTimer = nil;
    }
}

// 晃了一下。force 是这一下的力（g），direction 往哪边甩
static void XRXShakeOnce(double force, double direction) {
    double now = CACurrentMediaTime();
    if (!gCapsOn || !XRXSchedulerVisible() || now - gLastShake < kShakeGap || gThickness <= kShakeLeft) return;
    double k = MAX(0.15, MIN(1, force / 2.0)), before = gThickness;
    gLastShake = now;
    gLastTime = NSDate.date.timeIntervalSince1970;
    gThickness = MAX(kShakeLeft, gThickness * (1 - (0.15 + 0.35 * k)));   // 轻轻晃掉两成，用力晃掉一半
    gWear++;
    XRXDebugLog(@"[Snow] 晃一下 %.2fg 方向 %+.1f 厚 %.2f → %.2f", force, direction, before, gThickness);
    Class homeClass = objc_getClass("SBHomeScreenView");
    for (UIView *iconView in gIconViews.allObjects) {
        if (!XRXSnowCapAttached(iconView)) continue;
        UIView *home = iconView.superview;
        while (home && ![home isKindOfClass:homeClass]) home = home.superview;
        double delay = arc4random_uniform(120) / 1000.0;   // 不同时松
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIView *image = XRXImageView(iconView);
            BOOL shed = gCapsOn && home && image && iconView.window && XRXSnowCapAttached(iconView);
            if (shed) XRXSnowCapShed(iconView, home, image, gThickness, XRXCapSeed(iconView), k, direction);
            else XRXApplyCap(iconView, NO);
        });
    }
    static UIImpactFeedbackGenerator *haptic;
    if (!haptic) haptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleSoft];
    [haptic impactOccurredWithIntensity:0.3 + 0.5 * k];
}

// 看着桌面、雪够厚才开；抖干净了过一会儿关，等再积起来
static void XRXUpdateMotion(void) {
    BOOL want = gCapsOn && XRXSchedulerVisible() && !XRXSchedulerLowPower() && gThickness >= (gMotion.accelerometerActive ? kShakeLeft + 0.1 : kShakeFrom);
    if (want == (BOOL)gMotion.accelerometerActive) return;
    if (!want) {
        [gMotion stopAccelerometerUpdates];
        XRXDebugLog(@"[Snow] 加速度计 关");
        return;
    }
    if (!gMotion) gMotion = [CMMotionManager new];
    if (!gMotion.accelerometerAvailable) return;
    double need = gDetector.peakNeeded;
    gDetector = (XRXShakeDetector){ .peakNeeded = need };
    gMotion.accelerometerUpdateInterval = 1.0 / 25;
    [gMotion startAccelerometerUpdatesToQueue:NSOperationQueue.mainQueue withHandler:^(CMAccelerometerData *data, NSError *error) {
        if (!data || !gMotion.accelerometerActive) return;
        double direction = 0, force = XRXShakeFeed(&gDetector, data.acceleration.x, data.acceleration.y, data.acceleration.z, data.timestamp, &direction);
        if (force > 0) XRXShakeOnce(force, direction);
    }];
    XRXDebugLog(@"[Snow] 加速度计 开 厚 %.2f", gThickness);
}

%group XRXSnow
%hook SBIconView

- (void)didMoveToWindow {
    %orig;
    [gIconViews addObject:self];
    if (gCapsOn) XRXApplyCap(self, NO);
}

- (void)didMoveToSuperview {
    %orig;
    if (gCapsOn) XRXApplyCap(self, NO);
}

- (void)layoutSubviews {
    %orig;
    if (gCapsOn && XRXSnowCapAttached(self) && CACurrentMediaTime() - gLastShake > kShakeQuiet) XRXApplyCap(self, NO);
}

%end
%end

%group XRXShake
%hook SBHomeScreenWindow
- (void)motionBegan:(UIEventSubtype)motion withEvent:(UIEvent *)event {
    %orig;
    if (motion == UIEventSubtypeMotionShake && !gMotion.accelerometerActive) XRXShakeOnce(2, 0);
}
%end
%end

%ctor {
    if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
    if (XRXModuleOff(@"snow")) return;
    Class iconView = objc_getClass("SBIconView");
    gIconListClass = objc_getClass("SBIconListView");
    gPlainImageClass = objc_getClass("SBIconImageView");
    gImageIvar = iconView ? class_getInstanceVariable(iconView, "_iconImageView") : NULL;
    gIconIvar = iconView ? class_getInstanceVariable(iconView, "_icon") : NULL;
    if (!gIconListClass || !gImageIvar || !class_getInstanceMethod(iconView, @selector(didMoveToWindow)) ||
        !class_getInstanceMethod(iconView, @selector(layoutSubviews))) {
        XRXDebugLog(@"[Snow] 缺类或 ivar，不启用积雪");
        return;
    }
    gIconViews = [NSHashTable weakObjectsHashTable];
    %init(XRXSnow);
    Class window = objc_getClass("SBHomeScreenWindow");
    BOOL shake = window && class_getInstanceMethod(window, @selector(motionBegan:withEvent:));
    if (shake) { %init(XRXShake); }
    XRXDebugLog(@"[Snow] 已启用 图标ivar=%d 摇一摇=%d", gIconIvar != NULL, shake);
}
