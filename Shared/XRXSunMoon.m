// 公式移植自 SunCalc（https://github.com/mourner/suncalc），按它的许可保留以下声明：
//
// Copyright (c) 2026, Volodymyr Agafonkin
// All rights reserved.
//
// Redistribution and use in source and binary forms, with or without modification, are
// permitted provided that the following conditions are met:
//    1. Redistributions of source code must retain the above copyright notice, this list of
//       conditions and the following disclaimer.
//    2. Redistributions in binary form must reproduce the above copyright notice, this list
//       of conditions and the following disclaimer in the documentation and/or other materials
//       provided with the distribution.
// THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND ANY
// EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF
// MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE
// COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL,
// EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF
// SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION)
// HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR
// TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
// SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
//
// 精度：太阳约 0.1°、月亮 1° 以内。影子只是示意，够用；不需要更重的天文算法。
#import "XRXSunMoon.h"
#include <math.h>

static const double kRad = M_PI / 180.0;
static const double kJ1970 = 2440588.0;
static const double kJ2000 = 2451545.0;
static const double kObliquity = 23.4397 * M_PI / 180.0;  // 黄赤交角

static double XRXDays(double unixTime) {
    return unixTime / 86400.0 - 0.5 + kJ1970 - kJ2000;
}

static double XRXRightAscension(double l, double b) {
    return atan2(sin(l) * cos(kObliquity) - tan(b) * sin(kObliquity), cos(l));
}

static double XRXDeclination(double l, double b) {
    return asin(sin(b) * cos(kObliquity) + cos(b) * sin(kObliquity) * sin(l));
}

static double XRXAzimuth(double h, double phi, double dec) {
    return atan2(sin(h), cos(h) * sin(phi) - tan(dec) * cos(phi));
}

static double XRXAltitude(double h, double phi, double dec) {
    return asin(sin(phi) * sin(dec) + cos(phi) * cos(dec) * cos(h));
}

static double XRXSiderealTime(double d, double lw) {
    return kRad * (280.16 + 360.9856235 * d) - lw;
}

typedef struct { double dec, ra, dist; } XRXCoords;

static XRXCoords XRXSunCoords(double d) {
    double m = kRad * (357.5291 + 0.98560028 * d);
    double c = kRad * (1.9148 * sin(m) + 0.02 * sin(2 * m) + 0.0003 * sin(3 * m));
    double l = m + c + kRad * 102.9372 + M_PI;  // 黄经
    return (XRXCoords){ XRXDeclination(l, 0), XRXRightAscension(l, 0), 149598000 };
}

static XRXCoords XRXMoonCoords(double d) {
    double l = kRad * (218.316 + 13.176396 * d);
    double m = kRad * (134.963 + 13.064993 * d);
    double f = kRad * (93.272 + 13.229350 * d);
    double lon = l + kRad * 6.289 * sin(m);
    double lat = kRad * 5.128 * sin(f);
    double dist = 385001 - 20905 * cos(m);
    return (XRXCoords){ XRXDeclination(lon, lat), XRXRightAscension(lon, lat), dist };
}

static double XRXRefraction(double h) {
    if (h < 0) h = 0;
    return 0.0002967 / tan(h + 0.00312536 / (h + 0.08901179));
}

XRXSkyPosition XRXSunPosition(double unixTime, double latitude, double longitude) {
    double lw = kRad * -longitude, phi = kRad * latitude, d = XRXDays(unixTime);
    XRXCoords c = XRXSunCoords(d);
    double h = XRXSiderealTime(d, lw) - c.ra;
    return (XRXSkyPosition){ XRXAzimuth(h, phi, c.dec), XRXAltitude(h, phi, c.dec) };
}

XRXSkyPosition XRXMoonPosition(double unixTime, double latitude, double longitude) {
    double lw = kRad * -longitude, phi = kRad * latitude, d = XRXDays(unixTime);
    XRXCoords c = XRXMoonCoords(d);
    double h = XRXSiderealTime(d, lw) - c.ra;
    double alt = XRXAltitude(h, phi, c.dec);
    return (XRXSkyPosition){ XRXAzimuth(h, phi, c.dec), alt + XRXRefraction(alt) };
}

double XRXMoonIlluminatedFraction(double unixTime) {
    double d = XRXDays(unixTime);
    XRXCoords s = XRXSunCoords(d), m = XRXMoonCoords(d);
    double phi = acos(sin(s.dec) * sin(m.dec) + cos(s.dec) * cos(m.dec) * cos(s.ra - m.ra));
    double inc = atan2(s.dist * sin(phi), m.dist - s.dist * cos(phi));
    return (1 + cos(inc)) / 2;
}
