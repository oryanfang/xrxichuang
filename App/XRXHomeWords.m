#import "XRXHomeWords.h"
#import <math.h>

NSString *XRXHomeWordsFor(XRXHomeState s) {
    if (!s.enabled) return @"窗关着";
    if (!s.hasPlace) return @"窗外是哪里";
    switch (s.condition) {
        case XRXConditionThunder:      return @"打雷了";
        case XRXConditionHeavyRain:    return @"雨下得很大";
        case XRXConditionModerateRain: return @"在下雨";
        case XRXConditionLightRain:    return @"下着小雨";
        case XRXConditionHeavySnow:    return @"雪下得很大";
        case XRXConditionSnow:         return @"下雪了";
        case XRXConditionLightSnow:    return @"飘着小雪";
        case XRXConditionFog:          return @"起雾了";
        default: break;
    }
    if (s.after) return @"雨停了";
    if (s.sunAltitude < -6 * M_PI / 180) {
        BOOL sky = s.condition != XRXConditionCloudy && s.condition != XRXConditionUnknown;
        if (sky && s.moonAltitude > 0.05 && s.moonFraction > 0.15) return @"月亮出来了";
        return @"天黑了";
    }
    switch (s.condition) {
        case XRXConditionUnknown:      return @"还不知道外面怎么样";
        case XRXConditionCloudy:       return @"今天是阴天";
        case XRXConditionPartlyCloudy: return @"云走来走去";
        default: break;
    }
    if (s.sunAltitude < 0) return s.morning ? @"天快亮了" : @"太阳下山了";
    if (s.sunAltitude < 8 * M_PI / 180) return s.morning ? @"太阳刚出来" : @"太阳快下山了";
    return @"今天有太阳";
}
