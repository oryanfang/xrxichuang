// 雨后水珠（桌面）：画法在 Effects/XRXDropCore.m，这里只管 SpringBoard 这边——
// 什么时候铺、看不见时藏起来、翻页、手指划过时擦。
// 什么时候算雨后见 Shared/XRXAfterRain。调试版可以用 fake-drops 文件硬指定（优先于真实天气）：写 1 / 2 / 3（小 / 中 / 大雨后），或 cycle（三档轮着换，period=秒数），
// 0 不要；删掉文件恢复跟着天气走。
// 调试版热替换：drops-engine 文件里写一个 dylib 的路径，内容一变就载入它的引擎换上（tools/drops-hot.sh）
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import "XRXDebug.h"
#import "XRXScheduler.h"
#import "XRXDropCore.h"
#import "XRXPrefs.h"
#import "XRXWeather.h"
#import "XRXAfterRain.h"
#import "XRXClock.h"

@interface SBHomeScreenView : UIView
@end
@interface SBIconContentView : UIView
@end
@interface SBHomeScreenWindow : UIWindow
@end
#define XRX_AFTER_RAIN_FILE @"/var/mobile/Library/Caches/com.xyrith.xrxichuang.after-rain.plist"
#define XRX_ENGINE_FILE @"/var/mobile/Library/Caches/com.xyrith.xrxichuang.drops-engine"
#define XRX_FAKE_DROPS_FILE @"/var/mobile/Library/Caches/com.xyrith.xrxichuang.fake-drops"
// 保险：动手铺珠子前留个记号，8 秒没事再删。启动时记号还在，说明上次崩在铺的时候，这次起不再画
#define XRX_DROPS_MARK @"/var/mobile/Library/Caches/com.xyrith.xrxichuang.drops-running"

static __weak UIView *gHome;
static __weak UIView *gContent;
static BOOL gDisabled;
static int gWantTier;   // 0 = 不要
static int gFakeTier = -1;   // 调试文件硬指定的档；-1 = 没有，跟着天气走
static const XRXDropEngine *gEngine;

// 翻页时告诉引擎，停下 0.3 秒后重取快照。
// 盯桌面翻页的那个 UIScrollView 的 contentOffset：拖动和松手后的减速期间每帧都在变，停了就不变，用最后一次变化的时间去抖。
@interface XRXDropsScrollWatcher : NSObject
@end
static __weak UIScrollView *gPager;
static CFTimeInterval gLastScroll;
static XRXDropsScrollWatcher *gWatcher;

@implementation XRXDropsScrollWatcher
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (object != gPager) return;
    CGPoint old = [change[NSKeyValueChangeOldKey] CGPointValue], now = [change[NSKeyValueChangeNewKey] CGPointValue];
    if (fabs(now.x - old.x) < 0.5) return;   // 只看横向翻页，竖向不管
    gLastScroll = CACurrentMediaTime();
    gEngine->scrolling(YES);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (CACurrentMediaTime() - gLastScroll >= 0.29) gEngine->scrolling(NO);
    });
}
@end

static UIScrollView *XRXFindPager(UIView *v, CGFloat width, int depth) {
    if ([v isKindOfClass:UIScrollView.class]) {
        UIScrollView *s = (UIScrollView *)v;
        if (s.pagingEnabled && fabs(s.bounds.size.width - width) < 1) return s;
    }
    if (depth <= 0) return nil;
    for (UIView *sub in v.subviews) {
        UIScrollView *found = XRXFindPager(sub, width, depth - 1);
        if (found) return found;
    }
    return nil;
}

static void XRXDropsWatchPager(UIView *home) {
    if (gPager && gPager.window) return;   // 已经在盯了
    UIScrollView *pager = XRXFindPager(home, home.bounds.size.width, 6);
    if (!pager) {
        static BOOL logged;
        if (!logged) { logged = YES; XRXDebugLog(@"[Drop] 没找到翻页的 UIScrollView"); }
        return;
    }
    if (!gWatcher) gWatcher = [XRXDropsScrollWatcher new];
    if (gPager) @try { [gPager removeObserver:gWatcher forKeyPath:@"contentOffset"]; } @catch (NSException *e) {}
    gPager = pager;
    [pager addObserver:gWatcher forKeyPath:@"contentOffset" options:NSKeyValueObservingOptionOld | NSKeyValueObservingOptionNew context:NULL];
    XRXDebugLog(@"[Drop] 盯着翻页：%@ contentSize=%@", NSStringFromClass(pager.class), NSStringFromCGSize(pager.contentSize));
}

// 按天气算现在该铺哪档。每次看桌面、天气变了、定时刷新都来问一次；状态变了才写盘
static int XRXAfterRainWant(double *elapsed) {
    static XRXAfterRain state;
    static BOOL loaded;
    if (!loaded) { loaded = YES; state = XRXAfterRainFromDictionary([NSDictionary dictionaryWithContentsOfFile:XRX_AFTER_RAIN_FILE]); }
    double now = NSDate.date.timeIntervalSince1970;
    double lat, lon;
    if (!XRXPrefBool(kXRXEnabled, YES) || !XRXClockLocation(&lat, &lon)) return 0;
    XRXAfterRain next = XRXAfterRainFeed(XRXAfterRainAt(state, lat, lon), XRXWeatherCurrent(), now);
    BOOL turned = next.tier != state.tier || (next.stoppedAt > 0) != (state.stoppedAt > 0);
    static double savedAt;
    if (turned || (next.lastRainAt != state.lastRainAt && now - savedAt > 300)) {   // 一直在下时 5 分钟记一次就够
        savedAt = now;
        [XRXAfterRainToDictionary(next) writeToFile:XRX_AFTER_RAIN_FILE atomically:YES];
        if (turned) XRXDebugLog(@"[Drop] 雨后状态：第 %d 档，%@", next.tier, next.stoppedAt > 0 ? @"雨停了" : @"在下");
    }
    state = next;
    if (!XRXPrefBool(kXRXWeatherLink, YES) || !XRXPrefBool(kXRXRain, YES) || !XRXPrefBool(kXRXAfterRainDrops, YES) || XRXSchedulerLowPower()) return 0;
    return XRXAfterRainNowStay(state, now, XRXDropStay(), elapsed);
}

static void XRXDropsUpdate(void) {
    double elapsed = 0;
    gWantTier = XRXAfterRainWant(&elapsed);
    if (gFakeTier >= 0) { gWantTier = gFakeTier; elapsed = 0; }
    UIView *home = gHome, *content = gContent;
    if (gWantTier <= 0) { gEngine->remove(); return; }
    // 在桌面上才画；在 App 里、锁屏、图标层藏起来（多任务快照）时藏着
    if (gDisabled || !home.window || !content || content.hidden || !XRXSchedulerVisible()) { gEngine->hide(); return; }
    if (!gEngine->showing()) {
        [@"1" writeToFile:XRX_DROPS_MARK atomically:YES encoding:NSUTF8StringEncoding error:nil];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            [NSFileManager.defaultManager removeItemAtPath:XRX_DROPS_MARK error:nil];
        });
    }
    gEngine->startAt(elapsed);
    if (!gEngine->show(home, content, gWantTier)) gDisabled = YES;
    else XRXDropsWatchPager(home);
}

#if XRX_DEBUG
static NSString *XRXReadLine(NSString *path) {
    return [[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

static void XRXDropsReadEngine(void) {
    static NSString *current;
    NSString *path = XRXReadLine(XRX_ENGINE_FILE);
    if (!path.length || [path isEqualToString:current]) return;
    BOOL live = current != nil || gEngine->showing();   // 正跑着时换的；启动时载入的要服从「上次崩过就不画」
    current = path;
    void *lib = dlopen(path.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL);
    const XRXDropEngine *(*get)(void) = lib ? dlsym(lib, "XRXDropEngineGet") : NULL;
    if (!get) { XRXDebugLog(@"[Drop] 引擎载入失败：%s", dlerror()); return; }
    gEngine->remove();
    gEngine = get();
    if (live) gDisabled = NO;
    XRXDebugLog(@"[Drop] 换上引擎 %@", path.lastPathComponent);
}

static void XRXDropsReadFake(void) {
    NSString *text = XRXReadLine(XRX_FAKE_DROPS_FILE);
    NSArray *words = [text componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    NSString *first = words.firstObject;
    int tier = MAX(0, MIN(3, first.intValue));
    static CFTimeInterval cycleStart;
    if ([first isEqualToString:@"cycle"]) {   // 小雨后 → 中雨后 → 大雨后轮着换，每档停 period 秒（默认 25）
        double period = 25;
        for (NSString *w in words) if ([w hasPrefix:@"period="]) period = MAX(5, [[w substringFromIndex:7] doubleValue]);
        if (cycleStart == 0) cycleStart = CACurrentMediaTime();
        tier = (int)((CACurrentMediaTime() - cycleStart) / period) % 3 + 1;
    } else {
        cycleStart = 0;
    }
    if (!text.length) tier = -1;
    if (tier != gFakeTier) { gFakeTier = tier; XRXDebugLog(@"[Drop] fake-drops → %@", tier < 0 ? @"没有，跟着天气走" : [NSString stringWithFormat:@"第 %d 档", tier]); }
}
#endif

%group XRXDrops
%hook SBHomeScreenView
- (void)didMoveToWindow {
    %orig;
    if (!self.window) return;
    gHome = self;
    Class contentClass = objc_getClass("SBIconContentView");
    for (UIView *v in self.subviews) if (contentClass && [v isKindOfClass:contentClass]) gContent = v;
    XRXDropsUpdate();
}
%end

%hook SBIconContentView
- (void)setHidden:(BOOL)hidden {
    BOOL was = self.hidden;
    %orig;
    if (was == hidden || !gHome || self.superview != gHome) return;
    gContent = self;
    XRXDropsUpdate();
}
%end

// 手指擦：和大雨窗户同一套旁听办法，只看第一根手指，不改、不吃事件
%hook SBHomeScreenWindow
- (void)sendEvent:(UIEvent *)event {
    %orig;
    static __weak UITouch *wipeTouch;
    UIView *home = gHome;
    if (event.type != UIEventTypeTouches || !home || !gEngine->showing() || !XRXSchedulerVisible() || !XRXPrefBool(kXRXFingerWipe, YES)) { wipeTouch = nil; return; }
    for (UITouch *t in event.allTouches) {
        CGPoint p = [t locationInView:home];
        switch (t.phase) {
            case UITouchPhaseBegan:
                if (!wipeTouch) { wipeTouch = t; gEngine->wipe(p, 0); }
                break;
            case UITouchPhaseMoved:
                if (t == wipeTouch) gEngine->wipe(p, 1);
                break;
            case UITouchPhaseEnded:
            case UITouchPhaseCancelled:
                if (t == wipeTouch) { gEngine->wipe(p, 2); wipeTouch = nil; }
                break;
            default:
                break;
        }
    }
}
%end
%end

%ctor {
    if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
    if (XRXModuleOff(@"drops")) return;
    Class home = objc_getClass("SBHomeScreenView");
    if (!home || !class_getInstanceMethod(home, @selector(didMoveToWindow))) {
        XRXDebugLog(@"[Drop] 缺 SBHomeScreenView，不启用");
        return;
    }
    gEngine = XRXDropEngineGet();
    gDisabled = [NSFileManager.defaultManager fileExistsAtPath:XRX_DROPS_MARK];
    if (gDisabled) XRXDebugLog(@"[Drop] 上次没撑过 8 秒，这次不画");
    [NSFileManager.defaultManager removeItemAtPath:XRX_DROPS_MARK error:nil];
    %init(XRXDrops);
    XRXDebugLog(@"[Drop] 已启用");
    dispatch_async(dispatch_get_main_queue(), ^{
        XRXSchedulerAddVisibilityObserver(^(BOOL visible) { XRXDropsUpdate(); });
        XRXSchedulerAddTick(^(BOOL animated) { XRXDropsUpdate(); });
        XRXWeatherAddObserver(^{ XRXDropsUpdate(); });
#if XRX_DEBUG
        [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *t) { XRXDropsReadEngine(); XRXDropsReadFake(); XRXDropsUpdate(); }];
#endif
    });
}
