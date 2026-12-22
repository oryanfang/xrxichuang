#import "XRXTest.h"
#import "XRXLiveIconMath.h"
#include <math.h>

static XRXLiveIconLook XRXLookAt(double t, double lat, double lon, XRXCondition c) {
    XRXSkyPosition s = XRXSunPosition(t, lat, lon), m = XRXMoonPosition(t, lat, lon);
    XRXSky sky = { XRXShadowForLight(s, lat, 3), s.altitude, XRXShadowForLight(m, lat, 3), m.altitude, XRXMoonIlluminatedFraction(t) };
    return XRXLiveIconLookFor(sky, 3, XRXDiffuseForCondition(c), c);
}

void test_live_icon(void) {
    double day = 1797868800, lat = 31.23, lon = 121.47;   // 2026-12-22 北京时间 0 点，上海
    XRXLiveIconLook morning = XRXLookAt(day + 8 * 3600, lat, lon, XRXConditionClear);
    XRXLiveIconLook evening = XRXLookAt(day + 16.3 * 3600, lat, lon, XRXConditionClear);
    XRXLiveIconLook noon = XRXLookAt(day + 12 * 3600, lat, lon, XRXConditionClear);
    XRXExpect(morning.lightX < -.8 && evening.lightX > .8, "上午光在左，傍晚在右 %f %f", morning.lightX, evening.lightX);
    XRXExpect(noon.lightY < -.9 && noon.low < .05 && evening.low > .7, "越低越暖 %f %f", noon.low, evening.low);
    XRXExpect(noon.contrast > .7 && noon.night == 0 && noon.moon == 0);

    XRXLiveIconLook cloudy = XRXLookAt(day + 12 * 3600, lat, lon, XRXConditionCloudy);
    XRXExpect(cloudy.contrast < .25 && cloudy.contrast > .1, "阴天只剩一丝 %f", cloudy.contrast);
    XRXExpect(XRXLookAt(day + 12 * 3600, lat, lon, XRXConditionModerateRain).wet == 1 && cloudy.wet == 0);

    XRXLiveIconLook moonlit = XRXLookAt(day + 23 * 3600, lat, lon, XRXConditionClear);
    XRXExpect(moonlit.night == 1 && moonlit.moon > .99 && moonlit.contrast > .3, "%f %f", moonlit.moon, moonlit.contrast);

    // 同一时刻换座城市：上海入夜，伦敦还是上午
    XRXLiveIconLook london = XRXLookAt(day + 18.5 * 3600, 51.5, -.13, XRXConditionClear);
    XRXExpect(XRXLookAt(day + 18.5 * 3600, lat, lon, XRXConditionClear).night == 1 && london.night == 0 && london.lightX < 0);

    // 走完一天：每个数都在范围里，光向始终是单位向量
    for (int i = 0; i < 288; i++) for (int c = XRXConditionClear; c <= XRXConditionLast; c++) {
        XRXLiveIconLook k = XRXLookAt(day + i * 300, lat, lon, (XRXCondition)c);
        XRXExpect(k.contrast >= .159 && k.contrast <= 1 && k.low >= 0 && k.low <= 1 && k.moon >= 0 && k.moon <= 1 && fabs(hypot(k.lightX, k.lightY) - 1) < 1e-6, "%d %d", i, c);
    }
}
