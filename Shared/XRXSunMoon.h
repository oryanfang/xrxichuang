// 太阳、月亮在天上的位置和月相。纯 C，不联网，tweak 和 App 共用，Mac 上有单测。
// 只用 UTC 时间戳 + 经纬度，不碰时区，避免夏令时、跨时区（「另一个地方」）出错。
#pragma once
#include <stdbool.h>

typedef struct {
    double azimuth;   // 方位角，弧度，从正南起算、往西为正（SunCalc 的约定）
    double altitude;  // 高度角，弧度，地平线以上为正
} XRXSkyPosition;

// unixTime：1970 年起的秒数（UTC）；latitude / longitude：度，东经为正
XRXSkyPosition XRXSunPosition(double unixTime, double latitude, double longitude);
// 月亮高度角已含大气折射修正
XRXSkyPosition XRXMoonPosition(double unixTime, double latitude, double longitude);
// 月亮被照亮的比例：0 = 新月，1 = 满月
double XRXMoonIlluminatedFraction(double unixTime);
