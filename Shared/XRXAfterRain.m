#import "XRXAfterRain.h"
#import "XRXWeatherState.h"

int XRXAfterRainTierFor(XRXCondition condition) {
    switch (condition) {
        case XRXConditionLightRain: return 1;
        case XRXConditionModerateRain: return 2;
        case XRXConditionHeavyRain:
        case XRXConditionThunder: return 3;
        default: return 0;
    }
}

double XRXAfterRainDuration(int tier) {
    static const double seconds[4] = { 0, 45 * 60, 90 * 60, 60 * 60 };   // v10 定稿
    return tier >= 1 && tier <= 3 ? seconds[tier] : 0;
}

XRXAfterRain XRXAfterRainAt(XRXAfterRain s, double latitude, double longitude) {
    if (s.tier && !XRXWeatherSamePlace(s.latitude, s.longitude, latitude, longitude)) s = (XRXAfterRain){ 0 };
    s.latitude = latitude;
    s.longitude = longitude;
    return s;
}

XRXAfterRain XRXAfterRainFeed(XRXAfterRain s, XRXCondition condition, double now) {
    if (condition == XRXConditionUnknown) return s;
    if (XRXConditionIsSnow(condition)) return (XRXAfterRain){ .latitude = s.latitude, .longitude = s.longitude };
    int tier = XRXAfterRainTierFor(condition);
    if (tier) {
        // 新的一场（上一场已经算停了），或者变大、或者大的那阵过去够久了，就换成现在这档
        if (s.stoppedAt > 0 || tier >= s.tier || now - s.tierAt > XRX_AFTER_RAIN_MEMORY) { s.tier = tier; s.tierAt = now; }
        s.lastRainAt = now;
        s.stoppedAt = 0;
    } else if (s.tier && s.stoppedAt == 0) {
        // 雨停在「最后一次看到下雨」和「现在」之间，不知道哪一刻，取中间
        s.stoppedAt = now > s.lastRainAt ? (s.lastRainAt + now) / 2 : now;
    }
    return s;
}

int XRXAfterRainNow(XRXAfterRain s, double now, double *elapsed) { return XRXAfterRainNowStay(s, now, 1, elapsed); }

int XRXAfterRainNowStay(XRXAfterRain s, double now, double stay, double *elapsed) {
    double t = now - s.stoppedAt;
    if (elapsed) *elapsed = s.stoppedAt > 0 ? fmax(0, t) : 0;
    if (s.stoppedAt <= 0 || t < -60 || t >= XRXAfterRainDuration(s.tier) * stay) return 0;   // 时钟被往回拨很多时也不铺
    return s.tier;
}

NSDictionary *XRXAfterRainToDictionary(XRXAfterRain s) {
    return @{ @"tier": @(s.tier), @"tierAt": @(s.tierAt), @"lastRainAt": @(s.lastRainAt), @"stoppedAt": @(s.stoppedAt),
              @"latitude": @(s.latitude), @"longitude": @(s.longitude) };
}

XRXAfterRain XRXAfterRainFromDictionary(NSDictionary *dict) {
    XRXAfterRain empty = { 0 };
    if (![dict isKindOfClass:NSDictionary.class]) return empty;
    for (NSString *key in @[ @"tier", @"tierAt", @"lastRainAt", @"stoppedAt", @"latitude", @"longitude" ]) if (![dict[key] isKindOfClass:NSNumber.class]) return empty;
    XRXAfterRain s = { [dict[@"tier"] intValue], [dict[@"tierAt"] doubleValue], [dict[@"lastRainAt"] doubleValue], [dict[@"stoppedAt"] doubleValue],
                       [dict[@"latitude"] doubleValue], [dict[@"longitude"] doubleValue] };
    if (s.tier < 1 || s.tier > 3 || !(s.lastRainAt > 0) || !(s.tierAt > 0) || !(s.stoppedAt >= 0)) return empty;
    return s;
}
