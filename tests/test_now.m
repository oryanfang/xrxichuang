#import "XRXTest.h"
#import "XRXNow.h"
#import "XRXPrefs.h"
#include <math.h>

static NSString *XRXShown(XRXNowState s, NSDictionary *prefs) {
    XRXPrefsSetValuesForTesting(prefs);
    return [XRXNowEffects(s) componentsJoinedByString:@" "];
}

void test_now(void) {
    // 2026-03-20 正午的上海（1773979200）：当天日落 18:03、次日日出 06:00 前后（北京时间，天文台公布值，差 3 分钟以内）
    double noon = 1773979200, lat = 31.23, lon = 121.47, midnight = 1773936000;   // 北京时间 00:00
    BOOL rise = YES;
    double set = XRXNextSunEvent(noon, lat, lon, &rise);
    XRXExpect(!rise && fabs((set - midnight) / 60 - (18 * 60 + 4)) < 4, "%f", (set - midnight) / 60);
    double up = XRXNextSunEvent(set + 60, lat, lon, &rise);
    XRXExpect(rise && fabs((up - midnight) / 60 - 1440 - 6 * 60) < 5, "%f", (up - midnight) / 60 - 1440);
    XRXExpect(XRXNextSunEvent(1782079200, 69.65, 18.96, &rise) == 0, "极昼没有日落");

    XRXNowState day = { noon, lat, lon, XRXConditionClear, 0, NO };
    XRXExpect([XRXShown(day, @{}) isEqualToString:@"影子 亮边"], "%@", XRXShown(day, @{}));
    XRXExpect([XRXShown(day, @{ kXRXEnabled: @NO }) isEqualToString:@""]);
    XRXExpect([XRXShown(day, @{ kXRXShadows: @NO }) isEqualToString:@"亮边"]);
    XRXNowState rain = day; rain.condition = XRXConditionModerateRain;
    XRXExpect([XRXShown(rain, @{}) hasSuffix:@"雨"], "%@", XRXShown(rain, @{}));
    XRXExpect([XRXShown(rain, @{ kXRXWeatherLink: @NO }) isEqualToString:@"影子 亮边"], "不跟天气 = 晴");
    rain.lowPower = YES;
    XRXExpect(![XRXShown(rain, @{}) containsString:@"雨"] && [XRXShown(rain, @{ kXRXLowPowerPause: @NO }) containsString:@"雨"]);
    XRXNowState after = day; after.after = 2;
    XRXExpect([XRXShown(after, @{}) isEqualToString:@"影子 亮边 水珠"] && ![XRXShown(after, @{ kXRXAfterRainDrops: @NO }) containsString:@"水珠"]);
    XRXNowState night = day; night.time = set + 4 * 3600;
    XRXExpect([XRXShown(night, @{}) hasSuffix:@"夜晚调暗"] && ![XRXShown(night, @{}) containsString:@"影子"], "%@", XRXShown(night, @{}));
    XRXPrefsSetValuesForTesting(@{});
}
