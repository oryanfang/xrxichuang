#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <notify.h>
#import "XRXScheduler.h"
#import "XRXClock.h"
#import "XRXDebug.h"
#import "XRXPrefs.h"

static NSMutableArray<XRXTickBlock> *gTicks;
static BOOL gScreenOn = YES;
static BOOL gUnlocked = NO;
static BOOL gHomeInFront = YES;
static BOOL gVisible = NO;
static NSTimer *gTimer;
static double gInterval;
static NSMutableArray *gVisibilityObservers;
static __weak UIView *gRootFolderView;
static BOOL gLowPower;

static BOOL XRXAsk(id obj, SEL sel) {
    return obj && [obj respondsToSelector:sel] && ((BOOL (*)(id, SEL))objc_msgSend)(obj, sel);
}

// 停在主屏幕、但桌面被别的东西整个挡住：负一屏、App 资源库、通知中心。
// 下划搜索、打开的文件夹透得过去，照旧算看得见；控制中心是半透明的，也照旧（一般开得很短）
static NSString *XRXCoverReason(void) {
    UIView *root = gRootFolderView;
    if (XRXAsk(root, @selector(isOnLeadingCustomPage))) return @"负一屏";
    if (XRXAsk(root, @selector(isOnTrailingCustomPage))) return @"App 资源库";
    if (XRXAsk(root, @selector(isOccludedByOverlay))) return @"负一屏浮层";
    Class cs = objc_getClass("SBCoverSheetPresentationManager");
    id sheet = [cs respondsToSelector:@selector(sharedInstanceIfExists)] ? ((id (*)(id, SEL))objc_msgSend)(cs, @selector(sharedInstanceIfExists)) : nil;
    // 收起中（解锁那一下往上滑）不算挡住，雨先画上
    SEL shown = [sheet respondsToSelector:@selector(isVisibleAndNotDisappearing)] ? @selector(isVisibleAndNotDisappearing) : @selector(isVisible);
    if (XRXAsk(sheet, shown)) return @"通知中心";
    return nil;
}

static void XRXRunTicks(BOOL animated) {
    for (XRXTickBlock tick in gTicks) tick(animated);
}

// 正常 5 分钟一次（太阳 5 分钟只走约 1°）；调试时时间加快就按比例缩短，最短 0.5 秒
static double XRXWantedInterval(void) {
    return MAX(0.5, 300.0 / MAX(XRXClockSpeed(), 1.0));
}

static void XRXStartTimer(void) {
    double interval = XRXWantedInterval();
    if (gTimer && gInterval == interval) return;
    [gTimer invalidate];
    gInterval = interval;
    gTimer = [NSTimer scheduledTimerWithTimeInterval:interval repeats:YES block:^(NSTimer *t) {
        XRXRunTicks(YES);
    }];
    gTimer.tolerance = interval * 0.2;
}

static void XRXStopTimer(void) {
    [gTimer invalidate];
    gTimer = nil;
    gInterval = 0;
}

static void XRXReevaluate(NSString *reason) {
    NSString *cover = gScreenOn && gUnlocked && gHomeInFront ? XRXCoverReason() : nil;
    BOOL visible = gScreenOn && gUnlocked && gHomeInFront && !cover;
    if (visible == gVisible) return;
    gVisible = visible;
    XRXDebugLog(@"[Sched] %@ → visible=%d (screen=%d unlocked=%d home=%d cover=%@)", reason, visible, gScreenOn, gUnlocked, gHomeInFront, cover ?: @"无");
    if (visible) {
        XRXStartTimer();
        XRXRunTicks(NO);
    } else {
        XRXStopTimer();
    }
    for (void (^observer)(BOOL) in gVisibilityObservers) observer(visible);
}

static BOOL XRXNotifyState(int token, uint64_t *state) {
    return notify_get_state(token, state) == NOTIFY_STATUS_OK;
}

static void XRXStartListening(void) {
    static int blankToken, lockToken;
    uint64_t state;

    notify_register_dispatch("com.apple.springboard.hasBlankedScreen", &blankToken, dispatch_get_main_queue(), ^(int t) {
        uint64_t s = 0;
        XRXNotifyState(t, &s);
        gScreenOn = (s == 0);
        XRXReevaluate(gScreenOn ? @"亮屏" : @"熄屏");
    });
    if (XRXNotifyState(blankToken, &state)) gScreenOn = (state == 0);

    notify_register_dispatch("com.apple.springboard.lockstate", &lockToken, dispatch_get_main_queue(), ^(int t) {
        uint64_t s = 1;
        XRXNotifyState(t, &s);
        gUnlocked = (s == 0);
        if (gUnlocked) {
            // 调试版的假数据在解锁时重读；时间流速可能变了，定时器间隔跟着改
            XRXClockReload();
            if (gTimer) XRXStartTimer();
        }
        XRXReevaluate(gUnlocked ? @"解锁" : @"锁屏");
    });
    if (XRXNotifyState(lockToken, &state)) gUnlocked = (state == 0);

    // App 改了设置：重读；正停在主屏幕时马上刷新（App 在前台时，等回到主屏幕那一刻自然会刷新）
    static int prefsToken;
    notify_register_dispatch(XRX_PREFS_CHANGED, &prefsToken, dispatch_get_main_queue(), ^(int t) {
        XRXPrefsReload();
        XRXDebugLog(@"[Sched] 偏好已更新 enabled=%d here=%@", XRXPrefBool(kXRXEnabled, YES), XRXPrefString(kXRXHereName) ? @"有" : @"无");
        if (gVisible) XRXRunTicks(YES);
    });

#if XRX_DEBUG
    // 调试版：看着桌面时每秒看一眼 fake-time / fake-location 的修改时间，改了就当场重读，
    // 电脑上换时刻、换地点截对比图时不用再解锁一次
    // 两个文件各自「在不在 + 修改时间」拼成一串比较：新建、修改、删掉 / 改名都算变了
    static NSString *lastStamp;
    [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *t) {
        if (!gVisible) return;
        NSMutableString *stamp = [NSMutableString string];
        for (NSString *name in @[@"fake-time", @"fake-location"]) {
            NSString *path = [@"/var/mobile/Library/Caches/com.xyrith.xrxichuang." stringByAppendingString:name];
            NSDate *m = [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil].fileModificationDate;
            [stamp appendFormat:@"%.3f;", m ? m.timeIntervalSince1970 : -1.0];
        }
        if (!lastStamp) { lastStamp = stamp; return; }
        if ([stamp isEqualToString:lastStamp]) return;
        lastStamp = stamp;
        XRXClockReload();
        if (gTimer) XRXStartTimer();
        XRXDebugLog(@"[Sched] 假时间 / 假地点改了，重读");
        XRXRunTicks(NO);
    }];
#endif

    // 低电量模式：用户自己要省电，下落的雨雪雾都停（积雪是静止的图，留着）
    gLowPower = NSProcessInfo.processInfo.lowPowerModeEnabled;
    [NSNotificationCenter.defaultCenter addObserverForName:NSProcessInfoPowerStateDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
        BOOL low = NSProcessInfo.processInfo.lowPowerModeEnabled;
        if (low == gLowPower) return;
        gLowPower = low;
        XRXDebugLog(@"[Sched] 低电量模式 %@", low ? @"开" : @"关");
        for (void (^observer)(BOOL) in gVisibilityObservers) observer(gVisible);
    }];

    XRXReevaluate(@"启动");
}

void XRXSchedulerAddTick(XRXTickBlock tick) {
    if (!gTicks) gTicks = [NSMutableArray array];
    [gTicks addObject:[tick copy]];
    if (gTicks.count == 1) XRXStartListening();
    else if (gVisible) tick(NO);
}

void XRXSchedulerAddVisibilityObserver(void (^observer)(BOOL visible)) {
    if (!gVisibilityObservers) gVisibilityObservers = [NSMutableArray array];
    [gVisibilityObservers addObject:[observer copy]];
}

static NSMutableArray<void (^)(NSString *)> *gAppObservers;
void XRXSchedulerAddAppObserver(void (^observer)(NSString *bundleID)) {
    if (!gAppObservers) gAppObservers = [NSMutableArray array];
    [gAppObservers addObject:[observer copy]];
}

BOOL XRXSchedulerVisible(void) { return gVisible; }
BOOL XRXSchedulerAwake(void) { return gScreenOn && gUnlocked; }
BOOL XRXSchedulerCovered(void) { return gScreenOn && gUnlocked && gHomeInFront && XRXCoverReason() != nil; }
BOOL XRXSchedulerLowPower(void) { return gLowPower && XRXPrefBool(kXRXLowPowerPause, YES); }
double XRXSchedulerInterval(void) { return gInterval; }

%group XRXFrontDisplay
%hook SpringBoard

- (void)frontDisplayDidChange:(id)display {
    %orig;
    BOOL home = (display == nil);
    if (gAppObservers.count && [display respondsToSelector:@selector(bundleIdentifier)]) {
        NSString *app = [display bundleIdentifier];
        if (app.length) for (void (^observer)(NSString *) in gAppObservers) observer(app);
    }
    if (home == gHomeInFront) return;
    gHomeInFront = home;
    XRXReevaluate(home ? @"回到主屏幕" : @"进入 App");
}

%end
%end

// 挡住桌面的几样东西变了就重新判断。只在开关前后各问一次，不轮询
%group XRXRootFolder
%hook SBRootFolderView

- (void)_currentPageIndexDidChange {
    %orig;
    gRootFolderView = (UIView *)self;
    XRXReevaluate(@"翻页");
}

- (void)setOccludedByOverlay:(BOOL)occluded {
    %orig;
    gRootFolderView = (UIView *)self;
    XRXReevaluate(@"负一屏浮层");
}

%end
%end

%group XRXCoverSheet
%hook SBCoverSheetPresentationManager

- (void)_notifyDelegateWillPresent { %orig; XRXReevaluate(@"通知中心出现"); }
- (void)_notifyDelegateDidPresent { %orig; XRXReevaluate(@"通知中心出现"); }
- (void)_notifyDelegateWillDismiss { %orig; XRXReevaluate(@"通知中心收起"); }
- (void)_notifyDelegateDidDismiss { %orig; XRXReevaluate(@"通知中心收起"); }

%end
%end

static BOOL XRXHas(const char *cls, NSArray<NSString *> *sels) {
    Class c = objc_getClass(cls);
    if (!c) return NO;
    for (NSString *s in sels) if (!class_getInstanceMethod(c, NSSelectorFromString(s))) return NO;
    return YES;
}

%ctor {
    if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
    if (XRXModuleOff(@"sched")) return;
    Class sb = objc_getClass("SpringBoard");
    if (sb && class_getInstanceMethod(sb, @selector(frontDisplayDidChange:))) {
        %init(XRXFrontDisplay);
    } else {
        // 没有这个信号就只看亮屏和锁屏：进 App 时会多跑一点，但不会出错
        XRXDebugLog(@"[Sched] 缺 -[SpringBoard frontDisplayDidChange:]，不判断前台 App");
    }
    // 方法名按 iOS 17.3.1 符号核对过；缺了就不判断那一样，照旧当看得见
    BOOL root = XRXHas("SBRootFolderView", @[@"_currentPageIndexDidChange", @"setOccludedByOverlay:", @"isOnLeadingCustomPage", @"isOnTrailingCustomPage", @"isOccludedByOverlay"]);
    BOOL sheet = XRXHas("SBCoverSheetPresentationManager", @[@"_notifyDelegateWillPresent", @"_notifyDelegateDidPresent", @"_notifyDelegateWillDismiss", @"_notifyDelegateDidDismiss", @"isVisible"]);
    if (root) %init(XRXRootFolder);
    if (sheet) %init(XRXCoverSheet);
    XRXDebugLog(@"[Sched] 挡住判断：负一屏 / 资源库=%d 通知中心=%d", root, sheet);
}
