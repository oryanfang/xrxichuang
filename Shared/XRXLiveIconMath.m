#import "XRXLiveIconMath.h"
#include <math.h>

#define XRX_ICON_MIN_CONTRAST 0.16
#define XRX_ICON_CLOUDY_CONTRAST 0.20

static double XRXUnit(double v) { return v < 0 ? 0 : (v > 1 ? 1 : v); }

XRXLiveIconLook XRXLiveIconLookFor(XRXSky sky, double maxLength, XRXDiffuse diffuse, XRXCondition condition) {
    // 先按晴天算出光向和强弱，云的影响在后面单独加：阴天也要知道光本来在哪边
    XRXShadowStack clear = XRXSkyStackFor(sky, maxLength, 1, 0);
    XRXLiveIconLook look = { 0 };
    look.night = XRXNightness(sky.sunAltitude);
    look.moon = XRXUnit((1 - clear.rimWarmth) / 2);
    double length = hypot(clear.rimX, clear.rimY);
    look.lightX = length > 1e-6 ? clear.rimX / length : 0;
    look.lightY = length > 1e-6 ? clear.rimY / length : -1;
    double altitude = sky.sunAltitude * 180 / M_PI;
    look.low = XRXUnit(1 - altitude / 28) * (1 - look.moon) + 0.4 * look.moon;
    look.haze = XRXUnit(diffuse.haze);
    double open = XRXUnit(clear.rimOpacity / 0.5) * (1 - 0.3 * look.haze);
    double direct = XRXUnit(diffuse.direction);
    look.contrast = fmax(XRX_ICON_MIN_CONTRAST, open * direct + XRX_ICON_CLOUDY_CONTRAST * (1 - direct));
    look.wet = condition == XRXConditionLightRain || condition == XRXConditionModerateRain ||
               condition == XRXConditionHeavyRain || condition == XRXConditionThunder;
    return look;
}
