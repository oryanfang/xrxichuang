#import "XRXNow.h"
#import <math.h>
#import "XRXPrefs.h"
#import "XRXShadowMath.h"
#import "XRXSunMoon.h"

NSString *XRXNowWeatherName(XRXCondition condition) {
    switch (condition) {
        case XRXConditionClear:        return @"晴";
        case XRXConditionPartlyCloudy: return @"多云";
        case XRXConditionCloudy:       return @"阴";
        case XRXConditionLightRain:    return @"小雨";
        case XRXConditionModerateRain: return @"中雨";
        case XRXConditionHeavyRain:    return @"大雨";
        case XRXConditionThunder:      return @"雷雨";
        case XRXConditionLightSnow:    return @"小雪";
        case XRXConditionSnow:         return @"中雪";
        case XRXConditionHeavySnow:    return @"大雪";
        case XRXConditionFog:          return @"雾";
        default:                       return @"天气未更新";
    }
}

// 太阳上沿碰到地平线：中心在 -0.833°
static double XRXSunHeight(double t, double lat, double lon) { return XRXSunPosition(t, lat, lon).altitude + 0.833 * M_PI / 180; }

double XRXNextSunEvent(double time, double latitude, double longitude, BOOL *rise) {
    double step = 300, a = time, ha = XRXSunHeight(a, latitude, longitude);
    for (; a < time + 86400; a += step) {
        double b = a + step, hb = XRXSunHeight(b, latitude, longitude);
        if ((ha < 0) != (hb < 0)) {
            if (rise) *rise = hb >= 0;
            for (int i = 0; i < 12; i++) {
                double m = (a + b) / 2;
                if ((XRXSunHeight(m, latitude, longitude) < 0) == (ha < 0)) a = m; else b = m;
            }
            return (a + b) / 2;
        }
        ha = hb;
    }
    return 0;
}

NSArray<NSString *> *XRXNowEffects(XRXNowState s) {
    NSMutableArray *out = [NSMutableArray array];
    if (!XRXPrefBool(kXRXEnabled, YES)) return out;
    BOOL link = XRXPrefBool(kXRXWeatherLink, YES);
    double direct = XRXDiffuseForCondition(link ? s.condition : XRXConditionClear).direction;
    XRXSkyPosition sky = XRXSunPosition(s.time, s.latitude, s.longitude), moon = XRXMoonPosition(s.time, s.latitude, s.longitude);
    double sun = sky.altitude;
    // 照不照得进窗，和桌面用同一个函数
    BOOL sunIn = direct > .01 && XRXShadowForLight(sky, s.latitude, 3).strength > .02, moonIn = direct > .01 && XRXShadowForLight(moon, s.latitude, 3).strength > .02;
    if (sun > 0) {
        if (XRXPrefBool(kXRXShadows, YES)) [out addObject:@"影子"];
        if (XRXPrefBool(kXRXRim, YES) && sunIn) [out addObject:@"亮边"];
        if (XRXPrefBool(kXRXGoldenHour, NO) && sunIn && sun < 9 * M_PI / 180) [out addObject:@"暖光"];
    } else if (XRXPrefBool(kXRXMoonlight, YES) && moonIn && XRXMoonIlluminatedFraction(s.time) > .1) {
        [out addObject:@"月光"];
    }
    if (link && !(s.lowPower && XRXPrefBool(kXRXLowPowerPause, YES))) {
        if (XRXConditionIsRain(s.condition)) { if (XRXPrefBool(kXRXRain, YES)) [out addObject:@"雨"]; }
        else if (XRXConditionIsSnow(s.condition)) { if (XRXPrefBool(kXRXSnow, YES)) [out addObject:@"雪"]; }
        else {
            if (s.condition == XRXConditionFog && XRXPrefBool(kXRXFog, YES)) [out addObject:@"雾"];
            if (s.after > 0 && XRXPrefBool(kXRXRain, YES) && XRXPrefBool(kXRXAfterRainDrops, YES)) [out addObject:@"水珠"];
        }
    }
    if (XRXPrefBool(kXRXNightDim, YES) && XRXNightness(sun) > .05) [out addObject:@"夜晚调暗"];
    return out;
}
