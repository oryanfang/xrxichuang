// 雨、飘雪和雾（桌面）：画法在 Effects/XRXRainCore.m、XRXSnowCore.m、XRXFogCore.m（和 App 预览共用），这里只管 SpringBoard 这边——
// 挂在 SBHomeScreenView 里、图标层（SBIconContentView）下面；窗台从 Dock 找；看不看得见听调度器；下不下雨听天气。
// 看不见（熄屏、锁屏、在 App 里）时整层撤掉，回桌面的动画一开始就画上；多任务界面用桌面快照当背景时（SBIconContentView 藏起，
// 见 XRXNight.x）也撤掉，免得快照里一份、实时一份。

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "XRXDebug.h"
#import "XRXScheduler.h"
#import "XRXPrefs.h"
#import "XRXWeather.h"
#import "XRXCondition.h"
#import "XRXRainCore.h"
#import "XRXClock.h"
#import "XRXSunMoon.h"
#import "XRXShadowMath.h"
#import "XRXSnowCore.h"
#import "XRXFogCore.h"
#import "XRXSnow.h"

@interface SBHomeScreenView : UIView
@end
@interface SBIconContentView : UIView
@end
@interface SBHomeScreenWindow : UIWindow
@end

#define XRX_FAKE_RAIN_FILE @"/var/mobile/Library/Caches/com.xyrith.xrxichuang.fake-rain"

static __weak UIView *gHomeView;
static __weak UIView *gIconContent;

// 从 App 回桌面时，图标层先露出来，「回到主屏幕」的信号要等动画结束（晚 1～2 秒）才到。
// 只等信号的话，这段时间桌面上没有雨，所以图标层露着就先画上。
// 信号迟迟不来（图标层没藏但人其实在 App 里）就撤掉，不在后台一直跑。
#define XRX_TRANSITION_LIMIT 5.0
static NSTimer *gTransitionTimer;
static BOOL gTransitionExpired;

static BOOL XRXIconsExposed(void) {
    UIView *content = gIconContent;
    return content && gHomeView && content.superview == gHomeView && !content.hidden;
}

static BOOL XRXInTransition(void) {
    // 负一屏、资源库、通知中心挡着时图标层也露着，但不是在回桌面
    return !XRXSchedulerVisible() && XRXSchedulerAwake() && XRXIconsExposed() && !XRXSchedulerCovered() && !gTransitionExpired;
}

// 窗台：Dock 背景的上沿，换算到 SBHomeScreenView 里。
//   Dock 背景看得见（系统毛玻璃，或 xrkit 的深色 / 浅色背景）→ 一整块 Dock 背景，带它的圆角；
//   Dock 背景透明（xrkit「透明」样式）→ Dock 里每个图标各是一块，雨砸在图标头顶；
//   Dock 整个藏起来 → 没有窗台，雨一直落到底、不溅。
// 只读 ivar 和 frame，不调 getter（valueForKey 会让 xrkit 的透明 Dock 变回系统样式）
static id XRXReadIvar(id obj, const char *name) {
    Ivar iv = class_getInstanceVariable(object_getClass(obj), name);
    return iv ? object_getIvar(obj, iv) : nil;
}
static BOOL XRXShowing(UIView *v) { return v && !v.hidden && v.alpha > 0.01; }

static UIView *XRXFindDock(UIView *home) {
    Class dockClass = objc_getClass("SBDockView");
    if (!dockClass) return nil;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:home];
    for (int depth = 0; depth < 6 && queue.count; depth++) {   // 只往下找几层，别全树遍历
        NSMutableArray *next = [NSMutableArray array];
        for (UIView *v in queue) for (UIView *c in v.subviews) {
            if ([c isKindOfClass:dockClass]) return c;
            [next addObject:c];
        }
        queue = next;
    }
    return nil;
}

static NSArray<NSValue *> *XRXSillsNow(UIView *dock, UIView *home, double *sillRadius, NSString *__autoreleasing *sillKind) {
    // 1. 系统背景
    UIView *material = XRXReadIvar(dock, "_backgroundView");
    if ([material isKindOfClass:UIView.class] && XRXShowing(material) && material.bounds.size.width > 10) {
        *sillKind = @"Dock 背景";
        CGRect rect = [material convertRect:material.bounds toView:home];
        double radius = material.layer.cornerRadius;
        if (radius < 1) radius = MIN(rect.size.height / 2, 32);
        *sillRadius = MIN(radius, MIN(rect.size.width, rect.size.height) / 2);
        return @[ [NSValue valueWithCGRect:rect] ];
    }
    // 2. xrkit 的深色 / 浅色背景：Dock 里一个看得见的 UIVisualEffectView
    for (UIView *c in dock.subviews) {
        if ([c isKindOfClass:UIVisualEffectView.class] && XRXShowing(c) && c.bounds.size.width > 10) {
            *sillKind = @"Dock 背景（xrkit）";
            CGRect rect = [c convertRect:c.bounds toView:home];
            double radius = c.layer.cornerRadius;
            if (radius < 1) radius = MIN(rect.size.height / 2, 32);
            *sillRadius = MIN(radius, MIN(rect.size.width, rect.size.height) / 2);
            return @[ [NSValue valueWithCGRect:rect] ];
        }
    }
    // 3. 背景透明：Dock 里的每个图标
    UIView *list = XRXReadIvar(dock, "_iconListView");
    Class iconClass = objc_getClass("SBIconView");
    NSMutableArray<NSValue *> *rects = [NSMutableArray array];
    if ([list isKindOfClass:UIView.class] && iconClass) {
        for (UIView *icon in list.subviews) {
            if (![icon isKindOfClass:iconClass] || !XRXShowing(icon)) continue;
            UIView *image = XRXReadIvar(icon, "_iconImageView");
            UIView *target = [image isKindOfClass:UIView.class] ? image : icon;
            CGRect rect = [target convertRect:target.bounds toView:home];
            if (rect.size.width < 10) continue;
            [rects addObject:[NSValue valueWithCGRect:rect]];
            *sillRadius = rect.size.width * 0.225;   // 图标的连续圆角，近似成圆弧
        }
    }
    *sillKind = rects.count ? @"Dock 图标" : @"Dock 里没找到图标";
    return rects;
}

// Dock 到 home 之间有没有哪一层在缩放 / 移动（开关 App 时整个桌面会缩到 0.88 倍左右再放回来）
static BOOL XRXDockMoving(UIView *dock, UIView *home) {
    for (UIView *v = dock; v && v != home; v = v.superview)
        if (!CATransform3DIsIdentity(v.layer.transform)) return YES;
    return NO;
}

// 开关 App 的动画里桌面是缩着的，这时量出来的 Dock 比真的高四十来 pt：从 App 回桌面时，
// 雨照着它落，会先在半空「不存在的 Dock」上溅一下，等动画完了才落回图标上。
// 所以桌面在动的时候用上次停稳时量的窗台；从来没量过才现量
static NSArray<NSValue *> *gSteadySills;
static double gSteadyRadius;
static NSString *gSteadyKind;
static NSArray<NSValue *> *XRXSills(UIView *home, double *sillRadius, NSString *__autoreleasing *sillKind) {
    UIView *dock = XRXFindDock(home);
    if (!dock || !dock.window || !XRXShowing(dock)) { *sillKind = @"没有 Dock"; return @[]; }
    if ((XRXInTransition() || XRXDockMoving(dock, home)) && gSteadySills) {
        *sillRadius = gSteadyRadius;
        *sillKind = gSteadyKind;
        return gSteadySills;
    }
    NSArray<NSValue *> *rects = XRXSillsNow(dock, home, sillRadius, sillKind);
    if (!XRXInTransition() && !XRXDockMoving(dock, home)) { gSteadySills = rects; gSteadyRadius = *sillRadius; gSteadyKind = *sillKind; }
    return rects;
}


static void XRXUpdateRain(BOOL animated) {
    UIView *home = gHomeView;
    BOOL enabled = XRXPrefBool(kXRXEnabled, YES) && XRXPrefBool(kXRXWeatherLink, YES);
    XRXCondition wanted = enabled ? XRXWeatherCurrent() : XRXConditionUnknown;
    if ((XRXConditionIsRain(wanted) && !XRXPrefBool(kXRXRain, YES)) || (XRXConditionIsSnow(wanted) && !XRXPrefBool(kXRXSnow, YES)) ||
        (wanted == XRXConditionFog && !XRXPrefBool(kXRXFog, YES)))
        wanted = XRXConditionUnknown;
    XRXSnowCapsUpdate(wanted, animated);
    UIView *content = gIconContent;
    BOOL snapshotted = content && content.superview == home && content.hidden;
    // 到了桌面、或者图标层藏起来，这一次进出就结束了，下次重新计时
    if (XRXSchedulerVisible() || snapshotted) {
        [gTransitionTimer invalidate];
        gTransitionTimer = nil;
        gTransitionExpired = NO;
    }
    BOOL transition = XRXInTransition();
    if (transition && !gTransitionTimer) {
        gTransitionTimer = [NSTimer scheduledTimerWithTimeInterval:XRX_TRANSITION_LIMIT repeats:NO block:^(NSTimer *t) {
            gTransitionTimer = nil;
            gTransitionExpired = YES;
            XRXDebugLog(@"[Rain] 图标层露着，但一直没等到「回到主屏幕」，撤掉");
            XRXUpdateRain(NO);
        }];
    }
    BOOL show = home && home.window && (XRXSchedulerVisible() || transition) && !snapshotted && !XRXSchedulerLowPower();
    if (!show) {
        // 看不见时直接撤；被挡住、开了低电量时桌面可能还透得出来，淡掉
        BOOL fade = XRXSchedulerCovered() || (XRXSchedulerVisible() && XRXSchedulerLowPower());
        XRXRainCoreRemove(fade);
        XRXSnowCoreShow(nil, nil, XRXConditionUnknown, fade ? 0.6 : 0);
        XRXFogCoreShow(nil, nil, XRXConditionUnknown, 0, fade ? 0.6 : 0);
        return;
    }
    XRXRainCoreSetHost(home, content);
    double lat, lon, night = 0;
    if ((wanted == XRXConditionThunder || wanted == XRXConditionFog) && XRXClockLocation(&lat, &lon))
        night = XRXNightness(XRXSunPosition(XRXClockNow(), lat, lon).altitude);
    XRXRainCoreSetNight(night);
    if (transition) {
        if (!XRXRainCoreIsShowing() && XRXConditionIsRain(wanted)) XRXDebugLog(@"[Rain] 图标层先回来了，提前画上");
        XRXRainCoreShowInstantly(wanted);
        XRXSnowCoreShow(home, content, wanted, 0);
        XRXFogCoreShow(home, content, wanted, night, 0);
        return;
    }
    // 看得见时：雨停了慢慢淡出，换档交叉过渡
    XRXRainCoreShow(wanted, animated);
    XRXSnowCoreShow(home, content, wanted, animated ? XRX_WEATHER_FADE_SECONDS : 0.6);
    XRXFogCoreShow(home, content, wanted, night, animated ? XRX_WEATHER_FADE_SECONDS : 0.6);
}

%group XRXRain
%hook SBHomeScreenView

- (void)didMoveToWindow {
    %orig;
    if (!self.window) return;
    gHomeView = self;
    Class contentClass = objc_getClass("SBIconContentView");
    for (UIView *v in self.subviews) if (contentClass && [v isKindOfClass:contentClass]) gIconContent = v;
    XRXUpdateRain(NO);
}

- (void)layoutSubviews {
    %orig;
    // 转屏、尺寸变了：按新尺寸重建
    if (gHomeView == self && XRXRainCoreNeedsRelayout()) XRXRainCoreRebuild();
}

%end

// 手指擦水气：主屏幕的触摸都经过这里。只旁听第一根手指，不改、不吃事件，
// 翻页、长按、点图标照常；大雨窗户不在时 XRXRainCoreFingerWipe 什么都不做
%hook SBHomeScreenWindow
- (void)sendEvent:(UIEvent *)event {
    %orig;
    static __weak UITouch *wipeTouch;
    UIView *home = gHomeView;
    if (event.type != UIEventTypeTouches || !home || !XRXRainCoreIsShowing() || !XRXSchedulerVisible() || !XRXPrefBool(kXRXFingerWipe, YES)) { wipeTouch = nil; return; }
    for (UITouch *t in event.allTouches) {
        CGPoint p = [t locationInView:home];
        switch (t.phase) {
            case UITouchPhaseBegan:
                if (!wipeTouch) { wipeTouch = t; XRXRainCoreFingerWipe(p, 0); }
                break;
            case UITouchPhaseMoved:
                if (t == wipeTouch) XRXRainCoreFingerWipe(p, 1);
                break;
            case UITouchPhaseEnded:
            case UITouchPhaseCancelled:
                if (t == wipeTouch) { XRXRainCoreFingerWipe(p, 2); wipeTouch = nil; }
                break;
            default:
                break;
        }
    }
}
%end

%hook SBIconContentView
- (void)setHidden:(BOOL)hidden {
    BOOL was = self.hidden;
    %orig;
    if (was == hidden || !gHomeView || self.superview != gHomeView) return;
    gIconContent = self;
    XRXUpdateRain(NO);
}
%end
%end

%ctor {
    if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
    if (XRXModuleOff(@"rain")) return;
    Class home = objc_getClass("SBHomeScreenView");
    if (!home || !class_getInstanceMethod(home, @selector(didMoveToWindow)) ||
        !class_getInstanceMethod(home, @selector(layoutSubviews)) || !objc_getClass("CAEmitterLayer")) {
        XRXDebugLog(@"[Rain] 缺 SBHomeScreenView / CAEmitterLayer，不启用");
        return;
    }
    XRXRainCoreSetSillProvider(^NSArray<NSValue *> *(UIView *h, double *radius, NSString *__autoreleasing *kind) {
        return XRXSills(h, radius, kind);
    });
    XRXRainCoreSetVisibleProvider(^BOOL { return XRXSchedulerVisible() || XRXInTransition(); });
    %init(XRXRain);
    XRXDebugLog(@"[Rain] 已启用");
    dispatch_async(dispatch_get_main_queue(), ^{
#if XRX_DEBUG
        XRXRainCoreApplyTuning([NSString stringWithContentsOfFile:XRX_FAKE_RAIN_FILE encoding:NSUTF8StringEncoding error:nil]);
        [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *t) {
            if (!XRXSchedulerVisible()) return;
            NSString *text = [NSString stringWithContentsOfFile:XRX_FAKE_RAIN_FILE encoding:NSUTF8StringEncoding error:nil];
            // 参数变了：按新参数重建
            if (XRXRainCoreApplyTuning(text)) XRXRainCoreRebuild();
        }];
#endif
        XRXSchedulerAddVisibilityObserver(^(BOOL visible) { XRXUpdateRain(NO); });
        XRXSchedulerAddTick(^(BOOL animated) { XRXUpdateRain(NO); });
        XRXWeatherAddObserver(^{ XRXUpdateRain(YES); });
        XRXUpdateRain(NO);
    });
}
