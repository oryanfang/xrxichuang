#import "XRXShadowMath.h"
#include <math.h>

static double XRXSmoothstep(double edge0, double edge1, double x) {
    double t = (x - edge0) / (edge1 - edge0);
    if (t < 0) t = 0;
    if (t > 1) t = 1;
    return t * t * (3 - 2 * t);
}

XRXShadow XRXShadowForLight(XRXSkyPosition light, double latitude, double maxLength) {
    // 指向光源的单位向量（东、北、上）。SunCalc 的方位角从正南起、往西为正
    double east = -sin(light.azimuth) * cos(light.altitude);
    double north = -cos(light.azimuth) * cos(light.altitude);
    double up = sin(light.altitude);

    // 北半球窗朝南：朝外法向 = 南，屏幕右 = 西；南半球窗朝北：朝外 = 北，屏幕右 = 东
    bool southernHemisphere = latitude < 0;
    double outward = southernHemisphere ? north : -north;
    double right = southernHemisphere ? east : -east;

    // 从上面来的光也算照进窗里（像天窗）：光源很高时，真按竖直的窗算几乎照不进来，
    // 满月半夜、低纬度夏天正午效果会整个消失。光源高过约 45°（up > 0.7）才开始算天窗，
    // 到头顶时进窗分量是 XRX_SKYLIGHT；不够高的（包括在房子背后的）还是原来的几何，照不进就是照不进。
    // 越接近头顶，影子越短、越朝正下方（头顶时长 1/XRX_SKYLIGHT），但不会消失
    double skylight = XRX_SKYLIGHT * fmax(0.0, (up - 0.7) / 0.3);
    double entering = fmax(outward, skylight);

    // 光源在地平线附近、或者转到窗背面时，影子慢慢淡掉，不突然消失
    double strength = XRXSmoothstep(0.0, 3.0 * M_PI / 180.0, light.altitude) * XRXSmoothstep(0.0, 0.15, entering);
    if (strength <= 0) return (XRXShadow){ 0, 0, 0 };

    // 光沿直线穿过图标落到墙上：偏移 = −(光在屏幕平面上的分量) / (光进窗的分量)。
    // 进窗分量很小时偏移会爆，长度上限兜住
    double n = fmax(entering, 1e-3);
    double dx = -right / n;
    double dy = up / n;  // 屏幕向下为正：光从上面来，影子往下
    double length = hypot(dx, dy);
    if (length > maxLength) {
        dx *= maxLength / length;
        dy *= maxLength / length;
    }
    return (XRXShadow){ dx, dy, strength };
}

XRXShadowLook XRXShadowLookFor(XRXShadow g, double maxLength, double sunAltitude, double direction) {
    if (direction < 0) direction = 0;
    if (direction > 1) direction = 1;

    double ux = 0, uy = 1, f = 0;  // 几何长度为 0（太阳正对窗）时影子朝正下方
    double length = hypot(g.dx, g.dy);
    if (length > 1e-9) {
        ux = g.dx / length;
        uy = g.dy / length;
        f = maxLength > 0 ? fmin(length / maxLength, 1.0) : 1.0;
    }
    double screenLength = XRX_SHADOW_MIN_LENGTH + (XRX_SHADOW_MAX_LENGTH - XRX_SHADOW_MIN_LENGTH) * f;

    // 漫射光：天亮了就有，日出日落前后几度里渐变
    double daylight = XRXSmoothstep(-4.0 * M_PI / 180.0, 4.0 * M_PI / 180.0, sunAltitude);
    double strength = g.strength * direction + daylight * (1 - direction);
    return (XRXShadowLook){ ux * screenLength * direction,
                            uy * screenLength * direction + XRX_SHADOW_DIFFUSE_DROP * (1 - direction), strength };
}

// 参数来自网页预览定稿的样子（52 pt 图标上的 box-shadow 换算成边长比例），上真机后再微调
static const double kXRXSunOffset[XRX_SHADOW_LAYERS]   = { 0.35, 1.0, 2.0 };    // × 晴天影子长度
static const double kXRXSunRadius[XRX_SHADOW_LAYERS]   = { 0.10, 0.40, 0.90 };  // × 晴天影子长度
static const double kXRXSunOpacity[XRX_SHADOW_LAYERS]  = { 0.45, 0.28, 0.14 };
// 阴天：前两层贴边；最外一层比预览浓、比预览散，给图标一团看得出的「托底」，
// 不然在真机偏深的壁纸上，阴天几乎看不到影子
static const double kXRXDiffuseDy[XRX_SHADOW_LAYERS]     = { 0.0, 0.02, 0.05 };
static const double kXRXDiffuseRadius[XRX_SHADOW_LAYERS] = { 0.014, 0.048, 0.15 };
static const double kXRXDiffuseOpacity[XRX_SHADOW_LAYERS] = { 0.55, 0.32, 0.25 };
static const double kXRXRimOpacity = 0.55;
// 多云：长度和晴天一样（方向一眼看得出，才和阴天分得开），只是每层稍糊、贴边那层不实；
// 糊得太多、偏得太少会和阴天的托底混成一样
static const double kXRXHazeOffset[XRX_SHADOW_LAYERS]  = { 0.35, 1.0, 2.0 };
static const double kXRXHazeRadius[XRX_SHADOW_LAYERS]  = { 0.16, 0.55, 1.15 };
static const double kXRXHazeOpacity[XRX_SHADOW_LAYERS] = { 0.32, 0.26, 0.14 };
static const double kXRXHazeRimOpacity = 0.40;

static double XRXMix(double a, double b, double t) { return a + (b - a) * t; }

double XRXRimLight(double nx, double ny, double lx, double ly, double sharpness) {
    double c = nx * lx + ny * ly;
    if (c <= 0) return 0;
    return pow(c, sharpness > 0 ? sharpness : 1);
}

double XRXRimGrazing(XRXShadow g) {
    // 影子偏移 = 光在屏幕平面上的分量 / 进窗的分量，所以 len / √(1+len²) 就是光和墙面法线夹角的正弦
    double len = hypot(g.dx, g.dy);
    return len / sqrt(1 + len * len);
}

XRXShadowStack XRXShadowStackFor(XRXShadow g, double maxLength, double sunAltitude, double direction, double haze) {
    if (direction < 0) direction = 0;
    if (direction > 1) direction = 1;
    if (haze < 0) haze = 0;
    if (haze > 1) haze = 1;
    XRXShadowLook sun = XRXShadowLookFor(g, maxLength, sunAltitude, 1);
    XRXShadowLook diffuse = XRXShadowLookFor(g, maxLength, sunAltitude, 0);
    double length = hypot(sun.dx, sun.dy);
    double ux = length > 0 ? sun.dx / length : 0, uy = length > 0 ? sun.dy / length : 1;
    double d = direction, e = 1 - direction;

    XRXShadowStack s;
    for (int i = 0; i < XRX_SHADOW_LAYERS; i++) {
        double offset = XRXMix(kXRXSunOffset[i], kXRXHazeOffset[i], haze);
        double radius = XRXMix(kXRXSunRadius[i], kXRXHazeRadius[i], haze);
        double opacity = XRXMix(kXRXSunOpacity[i], kXRXHazeOpacity[i], haze);
        s.layers[i].dx = d * ux * length * offset;
        s.layers[i].dy = d * uy * length * offset + e * kXRXDiffuseDy[i];
        s.layers[i].radius = d * length * radius + e * kXRXDiffuseRadius[i];
        s.layers[i].opacity = d * opacity * sun.strength + e * kXRXDiffuseOpacity[i] * diffuse.strength;
    }
    s.rimX = -ux;
    s.rimY = -uy;
    s.rimOpacity = d * XRXMix(kXRXRimOpacity, kXRXHazeRimOpacity, haze) * sun.strength;
    s.rimWarmth = 1 - haze;
    s.rimOpacity *= XRX_RIM_GRAZE_FLOOR + (1 - XRX_RIM_GRAZE_FLOOR) * XRXRimGrazing(g);
    s.rimSharpness = XRX_SUN_RIM_SHARPNESS;
    s.rimWidth = XRX_SUN_RIM_WIDTH;
    return s;
}

double XRXNightness(double sunAltitude) {
    return 1 - XRXSmoothstep(-6.0 * M_PI / 180.0, 0.0, sunAltitude);
}

XRXShadowStack XRXSkyStackFor(XRXSky sky, double maxLength, double direction, double haze) {
    XRXShadowStack day = XRXShadowStackFor(sky.sun, maxLength, sky.sunAltitude, direction, haze);
    double night = XRXNightness(sky.sunAltitude);
    if (night <= 0) return day;

    double fraction = sky.moonFraction < 0 ? 0 : (sky.moonFraction > 1 ? 1 : sky.moonFraction);
    double d = direction < 0 ? 0 : (direction > 1 ? 1 : direction);
    // 月光只有直射这一种，云的厚薄直接乘到强度上；漫射的那一半（阴天的托底）夜里不画
    XRXShadowStack moon = XRXShadowStackFor(sky.moon, maxLength, sky.moonAltitude, 1, haze);
    double scale = XRX_MOON_INTENSITY * fraction * d;
    for (int i = 0; i < XRX_SHADOW_LAYERS; i++) moon.layers[i].opacity *= scale;
    moon.rimOpacity *= scale;
    moon.rimWarmth = -1;
    moon.rimSharpness = XRX_MOON_RIM_SHARPNESS;
    moon.rimWidth = XRX_MOON_RIM_WIDTH;

    // 日落时两边的光一个淡出一个淡入：方向、长度按夜里的程度混，各自的浓淡各算各的
    XRXShadowStack s;
    for (int i = 0; i < XRX_SHADOW_LAYERS; i++) {
        s.layers[i].dx = XRXMix(day.layers[i].dx, moon.layers[i].dx, night);
        s.layers[i].dy = XRXMix(day.layers[i].dy, moon.layers[i].dy, night);
        s.layers[i].radius = XRXMix(day.layers[i].radius, moon.layers[i].radius, night);
        s.layers[i].opacity = XRXMix(day.layers[i].opacity, moon.layers[i].opacity, night);
    }
    double rx = XRXMix(day.rimX * day.rimOpacity, moon.rimX * moon.rimOpacity, night);
    double ry = XRXMix(day.rimY * day.rimOpacity, moon.rimY * moon.rimOpacity, night);
    double rl = hypot(rx, ry);
    s.rimX = rl > 1e-9 ? rx / rl : moon.rimX;
    s.rimY = rl > 1e-9 ? ry / rl : moon.rimY;
    s.rimOpacity = XRXMix(day.rimOpacity, moon.rimOpacity, night);
    s.rimWarmth = XRXMix(day.rimWarmth, moon.rimWarmth, night);
    s.rimSharpness = XRXMix(day.rimSharpness, moon.rimSharpness, night);
    s.rimWidth = XRXMix(day.rimWidth, moon.rimWidth, night);
    return s;
}
