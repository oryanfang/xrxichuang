#import "XRXOutside.h"
#import <UIKit/UIKit.h>
#import <math.h>
#import "XRXAfterRain.h"
#import "XRXPrefs.h"
#import "XRXSunMoon.h"
#import "XRXWeatherState.h"

#define XRX_WEATHER_STATE @"/var/mobile/Library/Caches/com.xyrith.xrxichuang.weather.plist"
#define XRX_AFTER_RAIN_STATE @"/var/mobile/Library/Caches/com.xyrith.xrxichuang.after-rain.plist"

// 看手机的人这边是不是晚上。窗外可以是有时差的城市，但屏幕不能半夜晃眼
static BOOL XRXLateHere(void) {
    if (UIScreen.mainScreen.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark) return YES;
    NSInteger hour = [NSCalendar.currentCalendar component:NSCalendarUnitHour fromDate:NSDate.date];
    return hour >= 20 || hour < 6;
}

XRXOutside XRXLookOutside(NSString *pretend) {
    BOOL late = XRXLateHere();
    XRXPrefsReload();
    double lat = 0, lon = 0, now = NSDate.date.timeIntervalSince1970, elapsed = 0;
    XRXHomeState s = { .enabled = XRXPrefBool(kXRXEnabled, YES) };
    s.hasPlace = XRXPrefHere(&lat, &lon);
    if (s.hasPlace) {
        s.condition = XRXWeatherEffective(XRXWeatherSampleFromDictionary([NSDictionary dictionaryWithContentsOfFile:XRX_WEATHER_STATE]), now, lat, lon);
        XRXAfterRain rain = XRXAfterRainFromDictionary([NSDictionary dictionaryWithContentsOfFile:XRX_AFTER_RAIN_STATE]);
        if (XRXWeatherSamePlace(rain.latitude, rain.longitude, lat, lon)) s.after = XRXAfterRainNowStay(rain, now, XRXDropStay(), &elapsed);
    }
#if XRX_DEBUG
    NSString *zoneName = XRXPrefString(kXRXHereTimeZone);
    NSTimeZone *zone = (zoneName ? [NSTimeZone timeZoneWithName:zoneName] : nil) ?: NSTimeZone.localTimeZone;
    for (NSString *w in [pretend componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]) {
        XRXCondition c;
        NSArray<NSString *> *hm = [w componentsSeparatedByString:@":"];
        if ([w isEqualToString:@"late"]) late = YES;
        else if ([w hasPrefix:@"after="]) s.after = [w substringFromIndex:6].intValue;
        else if (hm.count == 2) {
            double day = floor((now + zone.secondsFromGMT) / 86400) * 86400 - zone.secondsFromGMT;
            late = NO;   // 假装了时间，就不看手机这边几点；要看就在后面加 late
            now = day + hm[0].intValue * 3600 + hm[1].intValue * 60;
        } else if (XRXConditionParse(w, &c)) { s.condition = c; s.after = 0; }
    }
#endif
    XRXSkyPosition sun = XRXSunPosition(now, lat, lon), moon = XRXMoonPosition(now, lat, lon);
    if (!s.hasPlace) {   // 还没选地方：先给一面下午的墙；这边是晚上就给一面月光的
        sun = late ? (XRXSkyPosition){ 2.4, -.6 } : (XRXSkyPosition){ .8, .3 };
        moon = (XRXSkyPosition){ .5, .7 };
    }
    s.sunAltitude = sun.altitude;
    s.morning = sun.azimuth < 0;
    s.moonAltitude = moon.altitude;
    s.moonFraction = XRXMoonIlluminatedFraction(now);
    XRXDiffuse sky = XRXDiffuseForCondition(s.condition);
    XRXWallLook look = XRXWallLookFor(sun.altitude, sun.azimuth, moon.altitude, moon.azimuth, s.moonFraction, sky.direction, sky.haze,
                                      s.after, XRXConditionIsRain(s.condition), s.enabled);
    double dusk = fmax(0, fmin(1, (10 * M_PI / 180 - sun.altitude) / (10 * M_PI / 180)));
    return (XRXOutside){ s, look, sun.altitude < 0 || late, dusk, now, lat, lon };
}
