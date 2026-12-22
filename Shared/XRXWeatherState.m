#import "XRXWeatherState.h"
#include <math.h>

BOOL XRXWeatherSamePlace(double lat1, double lon1, double lat2, double lon2) {
    double dLon = fabs(lon1 - lon2);
    if (dLon > 180) dLon = 360 - dLon; // 跨 180° 经线
    // 0.05° 纬度约 5.5 km；经度按纬度收缩
    return fabs(lat1 - lat2) <= 0.05 && dLon * cos(lat1 * M_PI / 180) <= 0.05;
}

static BOOL XRXHasData(XRXWeatherSample s) {
    return s.fetchedAt > 0;
}

XRXCondition XRXWeatherEffective(XRXWeatherSample sample, double now, double latitude, double longitude) {
    if (!XRXHasData(sample)) return XRXConditionUnknown;
    if (now - sample.fetchedAt > XRX_WEATHER_MAX_AGE) return XRXConditionUnknown;
    if (!XRXWeatherSamePlace(sample.latitude, sample.longitude, latitude, longitude)) return XRXConditionUnknown;
    return sample.condition;
}

BOOL XRXWeatherDue(XRXWeatherSample sample, double now, double latitude, double longitude, double lastAttempt) {
    // 最近发过一次还没成功（失败了，或者还在等回调）：先别再发
    if (lastAttempt > 0 && lastAttempt >= sample.fetchedAt && now - lastAttempt < XRX_WEATHER_RETRY) return NO;
    if (!XRXHasData(sample)) return YES;
    if (!XRXWeatherSamePlace(sample.latitude, sample.longitude, latitude, longitude)) return YES;
    // 手机时间被往回调过：数据看起来来自未来，重新取
    if (now < sample.fetchedAt) return YES;
    double interval = XRXConditionIsRain(sample.condition) || XRXConditionIsSnow(sample.condition) ? XRX_WEATHER_RAIN_INTERVAL : XRX_WEATHER_INTERVAL;
    return now - sample.fetchedAt >= interval;
}

NSDictionary *XRXWeatherSampleToDictionary(XRXWeatherSample s) {
    return @{
        @"condition": @(s.condition),
        @"fetchedAt": @(s.fetchedAt),
        @"latitude": @(s.latitude),
        @"longitude": @(s.longitude),
    };
}

static BOOL XRXNumber(NSDictionary *d, NSString *key, double *out) {
    id v = d[key];
    if (![v isKindOfClass:NSNumber.class]) return NO;
    double x = [v doubleValue];
    if (!isfinite(x)) return NO;
    *out = x;
    return YES;
}

XRXWeatherSample XRXWeatherSampleFromDictionary(NSDictionary *d) {
    XRXWeatherSample empty = { XRXConditionUnknown, 0, 0, 0 };
    if (![d isKindOfClass:NSDictionary.class]) return empty;
    double condition, fetchedAt, lat, lon;
    if (!XRXNumber(d, @"condition", &condition) ||
        !XRXNumber(d, @"fetchedAt", &fetchedAt) || !XRXNumber(d, @"latitude", &lat) || !XRXNumber(d, @"longitude", &lon)) {
        return empty;
    }
    if (condition < XRXConditionUnknown || condition > XRXConditionLast || fetchedAt <= 0 ||
        fabs(lat) > 90 || fabs(lon) > 180) {
        return empty;
    }
    return (XRXWeatherSample){ (XRXCondition)condition, fetchedAt, lat, lon };
}
