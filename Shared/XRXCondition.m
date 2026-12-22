#import "XRXCondition.h"

// Apple 天气（WeatherKit）的天况名（WeatherCondition.rawValue）→ 分类。
// 雨按「感觉」分三档：小雨淅淅沥沥、中雨讨人厌、大雨反而安心。雪也分三档，雾单独一类，霾、沙尘、烟按阴，风冷热按晴。
XRXCondition XRXConditionForWeatherKit(NSString *name) {
    static NSDictionary<NSString *, NSNumber *> *table;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableDictionary *t = [NSMutableDictionary dictionary];
        void (^put)(XRXCondition, NSArray<NSString *> *) = ^(XRXCondition c, NSArray<NSString *> *names) {
            for (NSString *n in names) t[n.lowercaseString] = @(c);
        };
        put(XRXConditionClear, @[@"clear", @"mostlyClear", @"hot", @"frigid", @"breezy", @"windy"]);
        put(XRXConditionPartlyCloudy, @[@"partlyCloudy"]);
        put(XRXConditionCloudy, @[@"cloudy", @"mostlyCloudy", @"haze", @"smoky", @"blowingDust"]);
        put(XRXConditionFog, @[@"foggy"]);
        put(XRXConditionLightSnow, @[@"flurries", @"sunFlurries"]);
        put(XRXConditionSnow, @[@"snow", @"blowingSnow"]);
        put(XRXConditionHeavySnow, @[@"heavySnow", @"blizzard"]);
        put(XRXConditionLightRain, @[@"drizzle", @"freezingDrizzle", @"sunShowers"]);
        put(XRXConditionModerateRain, @[@"rain", @"freezingRain", @"sleet", @"wintryMix"]);
        put(XRXConditionHeavyRain, @[@"heavyRain", @"hail", @"tropicalStorm", @"hurricane"]);
        put(XRXConditionThunder, @[@"thunderstorms", @"isolatedThunderstorms", @"scatteredThunderstorms", @"strongStorms"]);
        table = t;
    });
    NSNumber *c = name ? table[name.lowercaseString] : nil;
    return c ? (XRXCondition)c.integerValue : XRXConditionUnknown;
}

BOOL XRXConditionIsRain(XRXCondition condition) {
    return condition == XRXConditionLightRain || condition == XRXConditionModerateRain ||
           condition == XRXConditionHeavyRain || condition == XRXConditionThunder;
}

BOOL XRXConditionIsSnow(XRXCondition condition) {
    return condition == XRXConditionLightSnow || condition == XRXConditionSnow || condition == XRXConditionHeavySnow;
}

static NSString *const kXRXNames[] = {@"unknown", @"clear", @"partly", @"cloudy", @"rain", @"midrain", @"heavyrain",
                                      @"lightsnow", @"snow", @"heavysnow", @"thunder", @"fog"};
_Static_assert(sizeof(kXRXNames) / sizeof(kXRXNames[0]) == XRXConditionLast + 1, "每个天况都要有名字");

NSString *XRXConditionName(XRXCondition condition) {
    if (condition < XRXConditionUnknown || condition > XRXConditionLast) return kXRXNames[0];
    return kXRXNames[condition];
}

BOOL XRXConditionParse(NSString *text, XRXCondition *condition) {
    NSString *s = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
    if (!s.length) return NO;
    for (NSInteger i = XRXConditionUnknown; i <= XRXConditionLast; i++) {
        if ([s isEqualToString:kXRXNames[i]]) {
            *condition = (XRXCondition)i;
            return YES;
        }
    }
    return NO;
}

// 三种静止的光：晴 = 硬、暖、有方向；局部多云 = 隔着薄云，还有方向但边化开、光发白；
// 阴天、下雨、下雪、起雾 = 没有方向。多云不做「时晴时阴」之类的动画：持续的动画会让桌面一直重画，费电，也不干净
XRXDiffuse XRXDiffuseForCondition(XRXCondition condition) {
    switch (condition) {
        case XRXConditionPartlyCloudy: return (XRXDiffuse){ 1.0, 1.0, 1.0 };
        case XRXConditionCloudy:
        case XRXConditionLightRain:
        case XRXConditionModerateRain:
        case XRXConditionHeavyRain:
        case XRXConditionThunder:
        case XRXConditionFog:
        case XRXConditionLightSnow:
        case XRXConditionSnow:
        case XRXConditionHeavySnow:    return (XRXDiffuse){ 1.0, 0.0, 0.0 };
        case XRXConditionClear:
        case XRXConditionUnknown:
        default:                       return (XRXDiffuse){ 1.0, 1.0, 0.0 };
    }
}

XRXDiffuse XRXDiffuseBlend(XRXDiffuse from, XRXDiffuse to, double progress) {
    double t = progress < 0 ? 0 : (progress > 1 ? 1 : progress);
    t = t * t * (3 - 2 * t);
    return (XRXDiffuse){ from.opacity + (to.opacity - from.opacity) * t,
                         from.direction + (to.direction - from.direction) * t,
                         from.haze + (to.haze - from.haze) * t };
}
