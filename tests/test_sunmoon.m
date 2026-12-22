#import "XRXTest.h"
#import "XRXSunMoon.h"
#include <math.h>

// 参考值来自 NOAA 太阳计算器的公式（另一套独立算法），误差 < 1° 算过
typedef struct { const char *name; double t, lat, lon, azNorth, alt; } XRXSunCase;

static const XRXSunCase kSunCases[] = {
    {"上海 春分正午", 1773979200, 31.23, 121.47, 179.21, 58.59},
    {"北京 夏至早上 8 点", 1782000000, 39.9, 116.4, 86.71, 34.29},
    {"悉尼 夏至午后 1 点", 1797818400, -33.87, 151.21, 351.23, 79.45},
    {"特罗姆瑟 午夜太阳", 1782079200, 69.65, 18.96, 349.42, 3.46},
    {"特罗姆瑟 极夜正午", 1797850800, 69.65, 18.96, 184.08, -3.14},
    {"达拉斯 2024 日全食", 1712601720, 32.78, -96.8, 187.64, 64.63},
};

static double XRXDeg(double rad) { return rad * 180.0 / M_PI; }

// 方位角换成从正北顺时针，并处理 0°/360° 绕回
static double XRXAzDiff(double sunCalcAz, double azNorth) {
    double az = fmod(XRXDeg(sunCalcAz) + 180.0 + 360.0, 360.0);
    double d = fabs(az - azNorth);
    return d > 180 ? 360 - d : d;
}

void test_sunmoon(void) {
    for (size_t i = 0; i < sizeof(kSunCases) / sizeof(kSunCases[0]); i++) {
        XRXSunCase c = kSunCases[i];
        XRXSkyPosition p = XRXSunPosition(c.t, c.lat, c.lon);
        double dAlt = fabs(XRXDeg(p.altitude) - c.alt);
        // 太阳接近天顶时方位角很敏感，高度角 > 75° 时放宽方位角
        double azTolerance = c.alt > 75 ? 3.0 : 1.0;
        double dAz = XRXAzDiff(p.azimuth, c.azNorth);
        XRXExpect(dAlt < 1.0, "%s 高度角差 %.2f°", c.name, dAlt);
        XRXExpect(dAz < azTolerance, "%s 方位角差 %.2f°", c.name, dAz);
    }

    // 2024-04-08 达拉斯日全食：月亮和太阳在天上几乎重合，又是新月
    double eclipse = 1712601720;
    XRXSkyPosition sun = XRXSunPosition(eclipse, 32.78, -96.8);
    XRXSkyPosition moon = XRXMoonPosition(eclipse, 32.78, -96.8);
    double sep = XRXDeg(acos(sin(sun.altitude) * sin(moon.altitude) +
                             cos(sun.altitude) * cos(moon.altitude) * cos(sun.azimuth - moon.azimuth)));
    XRXExpect(sep < 1.5, "日全食时日月角距 %.2f°", sep);
    XRXExpect(XRXMoonIlluminatedFraction(eclipse) < 0.02, "日全食时应是新月 %.3f", XRXMoonIlluminatedFraction(eclipse));

    // 2024-04-23 23:49 UTC 满月
    double full = 1713916140;
    XRXExpect(XRXMoonIlluminatedFraction(full) > 0.98, "满月 %.3f", XRXMoonIlluminatedFraction(full));
    // 满月后约一周是下弦月，照亮一半左右
    double quarter = full + 7.4 * 86400;
    double q = XRXMoonIlluminatedFraction(quarter);
    XRXExpect(q > 0.35 && q < 0.65, "下弦月 %.3f", q);
}
