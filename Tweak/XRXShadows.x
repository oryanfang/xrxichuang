// 光影时钟：每个主屏幕图标下面一叠淡影、迎光一侧一道细亮边，白天跟太阳、夜里跟月亮的真实位置
// （窗朝南的约定见 Shared/XRXShadowMath.h），晴阴的样子见 XRXShadowStackFor。
//
// 每个图标上几层怎么挂、怎么画在 Effects/XRXIconLightCore.m（预览页共用）；这里管 SpringBoard 这边：找图标、算天上的光、天况过渡。
//
// 挂法：图标内部是 SBIconView → SBFTouchPassThroughView → [名字, SBIconImageView]。
// 影子和亮边都是纯 CALayer（不参与 hitTest、不挡触摸），都挂进 SBIconImageView 自己的层里，因为：
// - 影子垫在最底下（index 0）。系统拖动图标时只把图片的 alpha 调成 0 留出空位，开文件夹时把图片
//   临时挪到别的容器里做动画；挂在图片里面，影子就跟着一起变透明、一起走，不会留在原地或跟丢。
//   图片层不裁边（角标本来就伸在图标外面），影子露得出来；图标本身那块用遮罩挖空，不会盖到图标。
// - 亮边在图片内容之上、子视图（红色角标等）之下，不然会压在角标上。
// 图标怎么动（翻页、编辑抖动、文件夹）都跟着动，不用自己算位置。
// 层的 zPosition 保持 0：按 xrkit 的 100 / 200 约定会改变上下次序。
//
// SpringBoard 会回收复用 SBIconView（闲置的放进隐藏的 SBRecycledViewsContainer），
// 所以每次图标换窗口、换父视图、重新布局时都重新判断该不该显示，不能只在第一次出现时加一下。
//
// 不 hook setFrame: / setCenter: / setAlpha:（xrkit 在用）；位置一律取 _iconImageView 的 frame。
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "XRXDebug.h"
#import "XRXClock.h"
#import "XRXScheduler.h"
#import "XRXShadowMath.h"
#import "XRXPrefs.h"
#import "XRXWeather.h"
#import "XRXIconLightCore.h"
#import "XRXLiveIcon.h"

@interface SBIconView : UIView
- (id)icon;
- (void)setIcon:(id)icon;
@end

@interface NSObject (XRXIcon)
- (NSString *)applicationBundleID;
@end

// 几何偏移的上限（以图标「离墙高度」为单位）；屏幕上的长度再按 XRXShadowLookFor 映射到图标边长的 8%～22%
static const double kXRXMaxLength = 3.0;
// 整体浓淡：各层的浓淡在 XRXShadowStackFor 里定好，这里留一个总倍数，将来接 App 里的「影子浓淡」滑块
static const double kXRXIntensity = 1.0;

static NSHashTable<UIView *> *gIconViews;
static Ivar gImageIvar;
static Class gIconListClass;
static Class gPlainImageClass;  // SBIconImageView 本身（不含文件夹图标等子类）
static Class gOpenFolderClass;  // SBFloatyFolderView：打开的文件夹
static XRXShadowStack gStack;
// 天况带来的变化：阴天、下雨时影子没有方向、变散（Shared/XRXCondition）。gDiffuse 是此刻画出来的样子
static XRXDiffuse gDiffuse = { 1, 1, 0 };

// 天况换了（且正看着桌面）时不一下切过去，而是在 XRX_WEATHER_FADE_SECONDS 里慢慢从有方向融成软影。
// 插值在代码里做、每一小步交给一段短动画：过渡期间碰上定时刷新也不会被打断或跳回去
static const double kXRXFadeStep = 0.25;
static XRXDiffuse gFadeFrom, gFadeTo = { 1, 1, 0 };
static double gFadeStart;  // 0 = 没在过渡
static NSTimer *gFadeTimer;
static void XRXUpdateAll(BOOL animated);

static UIView *XRXImageView(UIView *iconView) {
    id v = object_getIvar(iconView, gImageIvar);
    return [v isKindOfClass:UIView.class] ? v : nil;
}

// 只给摆在主屏幕某一页、Dock、文件夹里的图标加影子；回收池里的不加
static BOOL XRXIconOnPage(UIView *iconView) {
    return iconView.window && gIconListClass && [iconView.superview isKindOfClass:gIconListClass];
}

static BOOL XRXStackVisible(void) {
    for (int i = 0; i < XRX_SHADOW_LAYERS; i++) if (gStack.layers[i].opacity > 0) return YES;
    return gStack.rimOpacity > 0;
}

// 拖动图标时，系统在原位留一个图片没有内容的图标视图当空位。
// 那里不能画，不然会出现一个只有亮边和底影、中间透出壁纸的「空图标」。
// 只认普通图标的图片类：文件夹图标的图片由子视图拼成，本来就没有自己的 contents
static BOOL XRXImageEmpty(UIView *image) {
    return gPlainImageClass && object_getClass(image) == gPlainImageClass && image.layer.contents == nil;
}

// 在打开的文件夹里：文件夹像一把伞，挡住了光，里面的图标没有亮边，只留影子
static BOOL XRXInOpenFolder(UIView *iconView) {
    if (!gOpenFolderClass) return NO;
    int depth = 0;
    for (UIView *v = iconView.superview; v && depth < 12; v = v.superview, depth++)
        if ([v isKindOfClass:gOpenFolderClass]) return YES;
    return NO;
}

// 西窗自己的图标是活的（Shared/XRXLiveIconMath.h）。没有地点、总开关关着时不盖，露出原来那张
static XRXLiveIconLook gLiveLook;
static BOOL gLiveOn, gLiveUsable;

static BOOL XRXIsOwnIcon(UIView *iconView) {
    static BOOL known, usable;
    if (!known) { known = YES; usable = [iconView respondsToSelector:@selector(icon)]; }
    if (!usable) return NO;
    id icon = [(SBIconView *)iconView icon];
    return [icon respondsToSelector:@selector(applicationBundleID)] && [[icon applicationBundleID] isEqual:@"com.xyrith.xrxichuang"];
}

// 不限定在主屏幕上：打开、收起 App 时飞着的那个图标，拖在手指下的替身，都要是同一个样子，不然会闪回原图。
// 图标视图会被回收去装别的 App，所以每次都重新认
static void XRXApplyLive(UIView *iconView, UIView *image, BOOL animated, double step) {
    if (gLiveOn && iconView.window && image && !XRXImageEmpty(image) && XRXIsOwnIcon(iconView)) XRXLiveIconApply(iconView, image, gLiveLook, animated, step);
    else XRXLiveIconRemove(iconView);
}

static double XRXStep(void) {
    // 过渡时长跟着更新间隔走：快速预览时一步接一步连成连续的移动，正常时 1 秒；天况过渡中按小步走
    return gFadeStart > 0 ? kXRXFadeStep : MIN(1.0, XRXSchedulerInterval() > 0 ? XRXSchedulerInterval() : 1.0);
}

static void XRXApplyIcon(UIView *iconView, BOOL animated) {
    UIView *image = XRXImageView(iconView);
    BOOL show = XRXStackVisible() && image.superview && XRXIconOnPage(iconView) && !XRXImageEmpty(image);
    if (!show) {
        XRXIconLightHide(iconView, animated);
        XRXApplyLive(iconView, image, animated, XRXStep());
        return;
    }
    double step = XRXStep();
    XRXShadowStack stack = gStack;
    if (XRXInOpenFolder(iconView)) stack.rimOpacity = 0;
    XRXIconLightApply(iconView, image, stack, kXRXIntensity * gDiffuse.opacity, animated, step);
    XRXApplyLive(iconView, image, animated, step);   // 在影子之后：要排在影子上面
}

static BOOL XRXDiffuseEqual(XRXDiffuse a, XRXDiffuse b) {
    return a.opacity == b.opacity && a.direction == b.direction && a.haze == b.haze;
}

static void XRXStopFade(void) {
    [gFadeTimer invalidate];
    gFadeTimer = nil;
    gFadeStart = 0;
}

// 算出此刻该画的天况样子。animated = NO（刚回到桌面、初次绘制）或看不见时直接到终点
static void XRXStepDiffuse(XRXCondition condition, BOOL animated) {
    XRXDiffuse target = XRXDiffuseForCondition(condition);
    BOOL live = animated && XRXSchedulerVisible();
    if (!XRXDiffuseEqual(target, gFadeTo)) {
        gFadeTo = target;
        if (live) {
            // 过渡途中又换了天况：从此刻画着的样子接着过，不跳
            gFadeFrom = gDiffuse;
            gFadeStart = CACurrentMediaTime();
            if (!gFadeTimer) {
                gFadeTimer = [NSTimer scheduledTimerWithTimeInterval:kXRXFadeStep repeats:YES block:^(NSTimer *t) {
                    XRXUpdateAll(YES);
                }];
                gFadeTimer.tolerance = kXRXFadeStep * 0.1;
            }
            XRXDebugLog(@"[Shadow] 天况过渡开始 → %@", XRXConditionName(condition));
        }
    }
    if (gFadeStart > 0 && live) {
        double progress = (CACurrentMediaTime() - gFadeStart) / XRX_WEATHER_FADE_SECONDS;
        gDiffuse = XRXDiffuseBlend(gFadeFrom, gFadeTo, progress);
        if (progress >= 1) {
            XRXStopFade();
            XRXDebugLog(@"[Shadow] 天况过渡结束");
        }
    } else {
        if (gFadeStart > 0) XRXStopFade();
        gDiffuse = gFadeTo;
    }
}

static void XRXUpdateAll(BOOL animated) {
    double lat, lon;
    // 不跟天气：一直按晴天画（天况过渡照样走，开关切换时也是慢慢变过去）
    XRXCondition condition = XRXPrefBool(kXRXWeatherLink, YES) ? XRXWeatherCurrent() : XRXConditionClear;
    XRXStepDiffuse(condition, animated);
    gLiveOn = NO;
    if (!XRXPrefBool(kXRXEnabled, YES)) {
        gStack = (XRXShadowStack){ 0 };
        XRXDebugLog(@"[Shadow] 总开关关着，不画影子");
    } else if (XRXClockLocation(&lat, &lon)) {
        double now = XRXClockNow();
        XRXSkyPosition sun = XRXSunPosition(now, lat, lon);
        XRXSkyPosition moon = XRXMoonPosition(now, lat, lon);
        XRXSky sky = { XRXShadowForLight(sun, lat, kXRXMaxLength), sun.altitude,
                       XRXShadowForLight(moon, lat, kXRXMaxLength), moon.altitude, XRXMoonIlluminatedFraction(now) };
        if (!XRXPrefBool(kXRXMoonlight, YES)) sky.moonFraction = 0;  // 不要月光：夜里就像没有月亮
        gLiveLook = XRXLiveIconLookFor(sky, kXRXMaxLength, gDiffuse, condition);
        gLiveOn = gLiveUsable;
        gStack = XRXSkyStackFor(sky, kXRXMaxLength, gDiffuse.direction, gDiffuse.haze);
        if (!XRXPrefBool(kXRXShadows, YES))
            for (int i = 0; i < XRX_SHADOW_LAYERS; i++) gStack.layers[i].opacity = 0;
        double strength = XRXShadowStrength();
        for (int i = 0; i < XRX_SHADOW_LAYERS; i++) gStack.layers[i].opacity = MIN(1, gStack.layers[i].opacity * strength);
        if (!XRXPrefBool(kXRXRim, YES)) gStack.rimOpacity = 0;
        if (!gFadeTimer) XRXDebugLog(@"[LiveIcon] 光=(%.2f,%.2f) 对比=%.2f 低=%.2f 月=%.2f 夜=%.2f 地点=%.2f,%.2f",
                    gLiveLook.lightX, gLiveLook.lightY, gLiveLook.contrast, gLiveLook.low, gLiveLook.moon, gLiveLook.night, lat, lon);
        if (!gFadeTimer) XRXDebugLog(@"[Shadow] %@ sun az=%.1f° alt=%.1f° moon az=%.1f° alt=%.1f° %.0f%% night=%.2f → near=(%.3f,%.3f r%.3f o%.2f) rim=%.2f warm=%.2f dir=%.2f haze=%.2f weather=%@ icons=%lu",
                    [NSDate dateWithTimeIntervalSince1970:now], sun.azimuth * 180 / M_PI + 180, sun.altitude * 180 / M_PI,
                    moon.azimuth * 180 / M_PI + 180, moon.altitude * 180 / M_PI, sky.moonFraction * 100, XRXNightness(sun.altitude),
                    gStack.layers[0].dx, gStack.layers[0].dy, gStack.layers[0].radius, gStack.layers[0].opacity,
                    gStack.rimOpacity, gStack.rimWarmth, gDiffuse.direction, gDiffuse.haze, XRXConditionName(condition),
                    (unsigned long)gIconViews.count);
    } else {
        gStack = (XRXShadowStack){ 0 };
        XRXDebugLog(@"[Shadow] 没有地点，不画影子");
    }
    for (UIView *iconView in gIconViews.allObjects) XRXApplyIcon(iconView, animated);
}

%group XRXShadows
%hook SBIconView

- (void)didMoveToWindow {
    %orig;
    [gIconViews addObject:self];
    XRXApplyIcon(self, NO);
}

- (void)didMoveToSuperview {
    %orig;
    XRXApplyIcon(self, NO);
}

- (void)layoutSubviews {
    %orig;
    // 只同步位置，不做重活
    if (XRXIconLightAttached(self) || XRXLiveIconAttached(self) || (gLiveOn && XRXIsOwnIcon(self))) XRXApplyIcon(self, NO);
}

%end
%end

// 视图换去装别的 App 的那一刻就还原：原图是藏着的，晚一步别的 App 会缺图标
%group XRXLiveIconReuse
%hook SBIconView
- (void)setIcon:(id)icon {
    %orig;
    if (XRXLiveIconAttached(self) && !XRXIsOwnIcon(self)) XRXLiveIconRemove(self);
}
%end
%end

%ctor {
    if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
    if (XRXModuleOff(@"shadows")) return;
    Class iconView = objc_getClass("SBIconView");
    gIconListClass = objc_getClass("SBIconListView");
    gPlainImageClass = objc_getClass("SBIconImageView");
    gOpenFolderClass = objc_getClass("SBFloatyFolderView");
    gImageIvar = iconView ? class_getInstanceVariable(iconView, "_iconImageView") : NULL;
    if (!iconView || !gIconListClass || !gImageIvar ||
        !class_getInstanceMethod(iconView, @selector(didMoveToWindow)) ||
        !class_getInstanceMethod(iconView, @selector(layoutSubviews))) {
        XRXDebugLog(@"[Shadow] 缺类或 ivar，不启用 iconView=%d list=%d ivar=%d", !!iconView, !!gIconListClass, !!gImageIvar);
        return;
    }
    gIconViews = [NSHashTable weakObjectsHashTable];
    XRXClockReload();
    %init(XRXShadows);
    gLiveUsable = class_getInstanceMethod(iconView, @selector(setIcon:)) != NULL;
    if (gLiveUsable) %init(XRXLiveIconReuse);
    else XRXDebugLog(@"[LiveIcon] 没有 setIcon:，不启用");
    XRXDebugLog(@"[Shadow] 已启用");

    // 启动时先算一次，图标陆续出现时直接用；之后交给调度器：只在亮屏、解锁、停在主屏幕时刷新
    dispatch_async(dispatch_get_main_queue(), ^{
        XRXUpdateAll(NO);
        XRXSchedulerAddTick(^(BOOL animated) {
            XRXUpdateAll(animated);
        });
        // 天气是异步取回来的，到了就马上换样子（不可见时不画，等回到主屏幕那次刷新）
        XRXWeatherAddObserver(^{
            if (XRXSchedulerVisible()) XRXUpdateAll(YES);
        });
#if XRX_DEBUG
        XRXIconLightReloadFakeRim();
        [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *t) {
            if (XRXSchedulerVisible() && XRXIconLightReloadFakeRim()) XRXUpdateAll(NO);
        }];
#endif
    });
}
