#import "XRXWeather.h"
#import <CoreLocation/CoreLocation.h>
#import "XRXWeatherState.h"
#import "XRXScheduler.h"
#import "XRXClock.h"
#import "XRXPrefs.h"
#import "XRXDebug.h"

#define XRX_STATE_FILE         @"/var/mobile/Library/Caches/com.xyrith.xrxichuang.weather.plist"
#define XRX_FAKE_WEATHER_FILE  @"/var/mobile/Library/Caches/com.xyrith.xrxichuang.fake-weather"
// 真机上一般几秒就回来；60 秒还没回来就算失败
#define XRX_FETCH_TIMEOUT      60.0

// 在 XRXWeatherKit.swift
@interface XRXWeatherKitFetcher : NSObject
+ (void)fetchWithLatitude:(double)latitude longitude:(double)longitude
               completion:(void (^)(NSString *condition, NSString *error))completion;
@end

static XRXWeatherSample gSample;
static XRXCondition gLastReported = XRXConditionUnknown;
static double gLastAttempt;          // 上一次发请求的真实时刻
static double gAttemptLat, gAttemptLon;
static BOOL gFetching;               // 有一个请求还没回来
static NSUInteger gRequestSerial;
static NSMutableArray<dispatch_block_t> *gObservers;
static BOOL gHasFake;
static XRXCondition gFake;

static double XRXRealNow(void) {
    return NSDate.date.timeIntervalSince1970;
}

static void XRXLoadState(void);
static void XRXReloadFake(void);
static BOOL gLoaded;

// 状态文件和假天气在第一次有人问天气时就读好：影子模块启动时可能比本模块先跑，
// 不能让它先按「没数据」画一遍、等到下一次定时刷新（最长 5 分钟）才变对
static void XRXWeatherEnsureLoaded(void) {
    if (gLoaded) return;
    gLoaded = YES;
    XRXLoadState();
    XRXReloadFake();
}

XRXCondition XRXWeatherCurrent(void) {
    XRXWeatherEnsureLoaded();
    if (!XRXPrefBool(kXRXEnabled, YES)) return XRXConditionUnknown;
    if (gHasFake) return gFake;
    double lat, lon;
    if (!XRXClockLocation(&lat, &lon)) return XRXConditionUnknown;
    return XRXWeatherEffective(gSample, XRXRealNow(), lat, lon);
}

void XRXWeatherAddObserver(dispatch_block_t block) {
    if (!gObservers) gObservers = [NSMutableArray array];
    [gObservers addObject:[block copy]];
}

// 只在「该怎么画」真的变了时通知，过期、换地点也走这里
static void XRXReportIfChanged(NSString *reason) {
    XRXCondition now = XRXWeatherCurrent();
    if (now == gLastReported) return;
    XRXDebugLog(@"[Weather] %@：%@ → %@", reason, XRXConditionName(gLastReported), XRXConditionName(now));
    gLastReported = now;
    for (dispatch_block_t block in gObservers) block();
}

static void XRXLoadState(void) {
    gSample = XRXWeatherSampleFromDictionary([NSDictionary dictionaryWithContentsOfFile:XRX_STATE_FILE]);
    XRXDebugLog(@"[Weather] 状态文件：%@ 取于 %@", XRXConditionName(gSample.condition),
                gSample.fetchedAt > 0 ? [NSDate dateWithTimeIntervalSince1970:gSample.fetchedAt] : nil);
}

// 只在取到新结果时写一次盘
static void XRXSaveState(void) {
    [XRXWeatherSampleToDictionary(gSample) writeToFile:XRX_STATE_FILE atomically:YES];
}

#if XRX_DEBUG
static void XRXReloadFake(void) {
    NSString *text = [NSString stringWithContentsOfFile:XRX_FAKE_WEATHER_FILE encoding:NSUTF8StringEncoding error:nil];
    XRXCondition c = XRXConditionUnknown;
    BOOL has = text && XRXConditionParse(text, &c);
    if (has == gHasFake && c == gFake) return;
    gHasFake = has;
    gFake = c;
    XRXDebugLog(@"[Weather] 假天气 %@", has ? XRXConditionName(c) : @"关");
}
#else
static void XRXReloadFake(void) {}
#endif

static void XRXStartRequest(double lat, double lon) {
    gLastAttempt = XRXRealNow();
    gAttemptLat = lat;
    gAttemptLon = lon;
    gFetching = YES;
    NSUInteger serial = ++gRequestSerial;
    XRXDebugLog(@"[Weather] 开始取（#%lu）", (unsigned long)serial);
    [XRXWeatherKitFetcher fetchWithLatitude:lat longitude:lon completion:^(NSString *name, NSString *error) {
        if (serial != gRequestSerial) return; // 超时之后才回来的
        gFetching = NO;
        double elapsed = XRXRealNow() - gLastAttempt;
        if (!name) {
            XRXDebugLog(@"[Weather] 没取到（%.0f 秒）%@，%.0f 分钟后再试", elapsed, error, XRX_WEATHER_RETRY / 60);
            return;
        }
        XRXCondition condition = XRXConditionForWeatherKit(name);
        if (condition == XRXConditionUnknown) XRXDebugLog(@"[Weather] 不认识的天况 %@", name);
        gSample = (XRXWeatherSample){ condition, XRXRealNow(), lat, lon };
        XRXSaveState();
        XRXDebugLog(@"[Weather] 取到：%@ → %@（%.0f 秒）", name, XRXConditionName(condition), elapsed);
        XRXReportIfChanged(@"取到新天气");
    }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(XRX_FETCH_TIMEOUT * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (serial != gRequestSerial || !gFetching) return;
        gFetching = NO;
        gRequestSerial++; // 迟到的回调不再算数
        XRXDebugLog(@"[Weather] 超时（%.0f 秒）没回来，%.0f 分钟后再试", XRX_FETCH_TIMEOUT, XRX_WEATHER_RETRY / 60);
    });
}

// 调度器每次刷新都来问一下；可见时才会被调用
static void XRXWeatherCheck(BOOL becameVisible) {
    // 假天气在解锁 / 回到主屏幕时重读（手机上没有 notifyutil，借这两个时机）
    if (becameVisible) XRXReloadFake();

    double lat, lon;
    BOOL can = XRXPrefBool(kXRXEnabled, YES) && !gHasFake && XRXClockLocation(&lat, &lon);
    if (can && !gFetching) {
        // 换了地点：上一个地点的失败不影响这次，立刻取
        if (gLastAttempt > 0 && !XRXWeatherSamePlace(gAttemptLat, gAttemptLon, lat, lon)) gLastAttempt = 0;
        if (XRXWeatherDue(gSample, XRXRealNow(), lat, lon, gLastAttempt)) XRXStartRequest(lat, lon);
    }
    XRXReportIfChanged(becameVisible ? @"回到可见" : @"定时检查");
}

__attribute__((constructor)) static void XRXWeatherInit(void) {
    if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        XRXWeatherEnsureLoaded();
        gLastReported = XRXWeatherCurrent();
        XRXSchedulerAddTick(^(BOOL animated) {
            XRXWeatherCheck(!animated);
        });
#if XRX_DEBUG
        // 调试版：看着桌面时每秒重读一次假天气，改了文件当场就能看到天况过渡（回到桌面那次是直接跳过去的）
        [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *t) {
            if (!XRXSchedulerVisible()) return;
            XRXReloadFake();
            XRXReportIfChanged(@"假天气");
        }];
#endif
    });
}
