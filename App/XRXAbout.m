#import "XRXAbout.h"
#import "XRXLang.h"
#import <UIKit/UIKit.h>
#import <sys/utsname.h>
#import "XRXPrefs.h"

static NSString *const kRepo = @"oryanfang/xrxichuang";

static NSArray<NSString *> *XRXSettingKeys(void) {
    return @[ kXRXEnabled, kXRXShadows, kXRXRim, kXRXMoonlight, kXRXRain, kXRXSnow, kXRXFog, kXRXShadowStrength, kXRXGoldenHour, kXRXFixedTime, kXRXFixedTimeAt,
              kXRXWeatherLink, kXRXAfterRainDrops, kXRXDropStay, kXRXFingerWipe, kXRXNightDim, kXRXDimStrength, kXRXLowPowerPause, kXRXDropRate, kXRXHolidays ];
}

NSString *XRXAppVersion(void) { return [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"1.2.3"; }

// 每一版的名字，发版时跟版本号一起改
NSString *XRXVersionTitle(void) { return [NSString stringWithFormat:@"%@ %@", XRXT(@"圣诞"), XRXAppVersion()]; }

NSURL *XRXFeedbackURL(void) { return [NSURL URLWithString:[NSString stringWithFormat:@"https://github.com/%@/issues/new", kRepo]]; }

// 经软件源里的跳转页打开，换邀请链接时只改那一页，不用发新版
NSURL *XRXDiscordURL(void) { return [NSURL URLWithString:@"https://oryanfang.github.io/repo/discord/"]; }

BOOL XRXVersionNewer(NSString *latest, NSString *installed) {
    if ([latest.lowercaseString hasPrefix:@"v"]) latest = [latest substringFromIndex:1];
    return [latest compare:installed options:NSNumericSearch] == NSOrderedDescending;
}

void XRXCheckUpdate(void (^done)(NSString *message, NSURL *page)) {
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"https://api.github.com/repos/%@/releases/latest", kRepo]];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:10];
    [req setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];
    [[NSURLSession.sharedSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *error) {
        NSInteger code = [resp isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)resp).statusCode : 0;
        NSDictionary *json = data && code == 200 ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSString *tag = [json isKindOfClass:NSDictionary.class] ? json[@"tag_name"] : nil, *page = tag ? json[@"html_url"] : nil;
        NSString *message = XRXT(@"检查失败，请稍后再试");
        NSURL *open = nil;
        if (code == 404) message = XRXT(@"尚未公开发布");
        else if ([tag isKindOfClass:NSString.class] && [page isKindOfClass:NSString.class]) {
            BOOL newer = XRXVersionNewer(tag, XRXAppVersion());
            message = newer ? [NSString stringWithFormat:XRXT(@"发现新版本 %@"), tag] : XRXT(@"已是最新版本");
            if (newer) open = [NSURL URLWithString:page];
        }
        dispatch_async(dispatch_get_main_queue(), ^{ done(message, open); });
    }] resume];
}

NSString *XRXProblemInfo(void) {
    struct utsname u;
    uname(&u);
    NSMutableArray *lines = [NSMutableArray arrayWithObject:[NSString stringWithFormat:XRXT(@"西窗 %@，iOS %@，%s"), XRXAppVersion(), UIDevice.currentDevice.systemVersion, u.machine]];
    for (NSString *key in [XRXSettingKeys() arrayByAddingObject:kXRXLightning]) {
        double value = XRXPrefDouble(key, NAN);
        [lines addObject:[NSString stringWithFormat:@"%@ = %@", key, isnan(value) ? XRXT(@"默认") : [NSString stringWithFormat:@"%g", value]]];
    }
    [lines addObject:[NSString stringWithFormat:@"%@ = %@", kXRXLanguage, XRXPrefString(kXRXLanguage) ?: XRXT(@"默认")]];
    return [lines componentsJoinedByString:@"\n"];
}

// 界面语言不跟着恢复：正在看的界面不该忽然换一种语言。
// 雷雨闪光不跟着恢复：关掉它的多半是光敏的人，不能悄悄替人打开
void XRXResetSettings(void) {
    for (NSString *key in XRXSettingKeys()) XRXWritePref(key, nil, NO);
    XRXPostPrefsChanged();
}
