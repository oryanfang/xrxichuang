#import "XRXTest.h"
#import "XRXShadowMath.h"
#include <math.h>

static XRXShadow XRXSunShadowAt(double t, double lat, double lon) {
    return XRXShadowForLight(XRXSunPosition(t, lat, lon), lat, 3.0);
}

void test_shadow(void) {
    // 上海春分（2026-03-20），当地时间 = UTC+8
    double day = 1773964800;  // 2026-03-20 00:00 UTC = 当地 08:00
    double lat = 31.23, lon = 121.47;

    XRXShadow morning = XRXSunShadowAt(day + 0 * 3600, lat, lon);   // 当地 8 点
    XRXShadow noon = XRXSunShadowAt(day + 4 * 3600, lat, lon);      // 当地 12 点
    XRXShadow evening = XRXSunShadowAt(day + 8 * 3600, lat, lon);   // 当地 16 点
    XRXExpect(morning.strength > 0.5 && morning.dx > 0.5, "早上影子朝右 dx=%.2f s=%.2f", morning.dx, morning.strength);
    XRXExpect(noon.strength > 0.9 && fabs(noon.dx) < 0.2 && noon.dy > 0.5, "正午朝下 dx=%.2f dy=%.2f", noon.dx, noon.dy);
    XRXExpect(evening.strength > 0.5 && evening.dx < -0.5, "傍晚朝左 dx=%.2f", evening.dx);
    XRXExpect(morning.dy > 0 && evening.dy > 0, "白天影子都在下方");

    // 夜里：太阳在地平线以下，没有影子
    XRXShadow night = XRXSunShadowAt(day + 16 * 3600, lat, lon);   // 当地 24 点
    XRXExpect(night.strength == 0, "夜里没影子 s=%.2f", night.strength);

    // 夏至清晨，太阳在东北、转到朝南的窗背面：影子淡掉
    double summer = 1781971200;  // 2026-06-20 16:00 UTC → 当地 6-21 00:00
    XRXShadow behind = XRXSunShadowAt(summer + 5.5 * 3600, 39.9, 116.4);  // 北京 05:30
    XRXExpect(behind.strength < 0.3, "太阳在窗背面时影子淡掉 s=%.2f", behind.strength);

    // 南半球（悉尼，当地 = UTC+10），窗朝北：冬天早上太阳在东北 = 窗外右手边 → 影子朝左。
    // 夏天早上太阳在东南、在朝北的窗背面，没有影子才是对的
    double sydWinter = 1782000000;  // 2026-06-21 00:00 UTC = 当地 10 点
    XRXShadow sydMorning = XRXSunShadowAt(sydWinter, -33.87, 151.21);
    XRXExpect(sydMorning.strength > 0.3 && sydMorning.dx < 0, "南半球冬天早上朝左 dx=%.2f s=%.2f", sydMorning.dx, sydMorning.strength);
    XRXShadow sydSummer = XRXSunShadowAt(1797771600 + 8 * 3600, -33.87, 151.21);  // 12-21 当地 8 点
    XRXExpect(sydSummer.strength < 0.3, "南半球夏天早上太阳在窗背面 s=%.2f", sydSummer.strength);

    // 天窗：光源在头顶也照得进来，影子短、朝正下方；在窗背面不高的光还是照不进
    {
        double deg = M_PI / 180;
        XRXShadow top = XRXShadowForLight((XRXSkyPosition){ 0.3, 88 * deg }, lat, 3.0);
        XRXExpect(top.strength > 0.9 && fabs(top.dx) < 0.1 && top.dy > 1.3 && top.dy < 1.9,
                  "头顶的光：短、朝下 dx=%.2f dy=%.2f s=%.2f", top.dx, top.dy, top.strength);
        XRXShadow behind = XRXShadowForLight((XRXSkyPosition){ M_PI, 40 * deg }, lat, 3.0);  // 正北、40°
        XRXExpect(behind.strength == 0, "窗背面 40° 的光照不进 s=%.2f", behind.strength);
        XRXShadow lowSouth = XRXShadowForLight((XRXSkyPosition){ 0, 20 * deg }, lat, 3.0);
        XRXExpect(fabs(lowSouth.dy - tan(20 * deg)) < 1e-6, "不高的光几何不变 dy=%.3f", lowSouth.dy);
    }

    // 月光的亮边：比日光窄、褪得快；白天还是日光的样子
    {
        double deg = M_PI / 180;
        XRXShadow light = { 0.3, 0.8, 1 };
        XRXSky night = { { 0, 0, 0 }, -30 * deg, light, 50 * deg, 1 };
        XRXShadowStack n = XRXSkyStackFor(night, 3, 1, 0);
        XRXExpect(fabs(n.rimSharpness - XRX_MOON_RIM_SHARPNESS) < 1e-9 && fabs(n.rimWidth - XRX_MOON_RIM_WIDTH) < 1e-9,
                  "夜里亮边 sharp=%.2f width=%.2f", n.rimSharpness, n.rimWidth);
        XRXSky noon = { light, 30 * deg, light, 50 * deg, 1 };
        XRXShadowStack d = XRXSkyStackFor(noon, 3, 1, 0);
        XRXExpect(d.rimSharpness == XRX_SUN_RIM_SHARPNESS && d.rimWidth == XRX_SUN_RIM_WIDTH, "白天亮边 sharp=%.2f width=%.2f", d.rimSharpness, d.rimWidth);
        XRXExpect(n.rimOpacity < d.rimOpacity * XRX_MOON_INTENSITY + 1e-9, "满月亮边不超过日光的 %.1f 倍", XRX_MOON_INTENSITY);
    }

    // 亮边的物理分布：正对光的边满亮，和光平行的边不亮，45° 处是 cos45°；光越贴墙边越亮
    {
        XRXExpect(fabs(XRXRimLight(1, 0, 1, 0, 1) - 1) < 1e-9, "正对光满亮");
        XRXExpect(XRXRimLight(0, -1, 1, 0, 1) == 0 && XRXRimLight(-1, 0, 1, 0, 1) == 0, "侧边、背光边不亮");
        XRXExpect(fabs(XRXRimLight(M_SQRT1_2, M_SQRT1_2, 1, 0, 1) - M_SQRT1_2) < 1e-9, "圆角 45° 是 cos45°");
        XRXExpect(XRXRimLight(M_SQRT1_2, M_SQRT1_2, 1, 0, 2.5) < XRXRimLight(M_SQRT1_2, M_SQRT1_2, 1, 0, 1), "月光更集中");
        XRXShadow lowSide = { -3, 0.1, 1 }, highTop = { 0, 0.2, 1 };
        XRXExpect(XRXRimGrazing(lowSide) > 0.9 && XRXRimGrazing(highTop) < 0.25, "贴墙的光更亮 %.2f %.2f",
                  XRXRimGrazing(lowSide), XRXRimGrazing(highTop));
    }

    // 长度上限
    XRXShadow low = XRXShadowForLight((XRXSkyPosition){ -1.4, 0.05 }, lat, 3.0);
    XRXExpect(hypot(low.dx, low.dy) <= 3.0 + 1e-9, "长度不超过上限 %.2f", hypot(low.dx, low.dy));

    // 连续性：一整天每 5 分钟采样，强度和偏移都不跳变（最大步长限定）
    XRXShadow prev = XRXSunShadowAt(day - 3 * 3600, lat, lon);
    double maxStep = 0;
    for (int i = 1; i <= 24 * 12; i++) {
        XRXShadow s = XRXSunShadowAt(day - 3 * 3600 + i * 300, lat, lon);
        double step = fabs(s.strength - prev.strength) + hypot(s.dx * s.strength - prev.dx * prev.strength,
                                                                s.dy * s.strength - prev.dy * prev.strength);
        if (step > maxStep) maxStep = step;
        prev = s;
    }
    XRXExpect(maxStep < 0.5, "5 分钟内变化太大 %.2f", maxStep);

    // 屏幕上的影子：晴天有最短长度、方向不变；阴天没方向、白天就有
    {
        double deg = M_PI / 180;
        XRXShadow tiny = { -0.02, 0.01, 1 };
        XRXShadowLook look = XRXShadowLookFor(tiny, 3, 15 * deg, 1);
        double len = hypot(look.dx, look.dy);
        XRXExpect(fabs(len - XRX_SHADOW_MIN_LENGTH) < 0.005, "几何影子很短时取最短长度 len=%.3f", len);
        XRXExpect(look.dx < 0 && look.dy > 0, "方向保持");
        XRXShadowLook zero = XRXShadowLookFor((XRXShadow){ 0, 0, 1 }, 3, 15 * deg, 1);
        XRXExpect(zero.dx == 0 && zero.dy > 0, "太阳正对窗时朝下");
        XRXShadowLook longest = XRXShadowLookFor((XRXShadow){ 3, 0, 1 }, 3, 15 * deg, 1);
        XRXExpect(fabs(longest.dx - XRX_SHADOW_MAX_LENGTH) < 1e-9, "最长");
        XRXShadowLook mid = XRXShadowLookFor((XRXShadow){ 1.5, 0, 1 }, 3, 15 * deg, 1);
        XRXExpect(mid.dx > look.dx && mid.dx < longest.dx, "单调");

        XRXShadowLook cloudy = XRXShadowLookFor((XRXShadow){ 1.5, 0.5, 0.2 }, 3, 15 * deg, 0);
        XRXExpect(cloudy.dx == 0 && fabs(cloudy.dy - XRX_SHADOW_DIFFUSE_DROP) < 1e-9, "阴天没左右方向，只往下沉一点");
        XRXExpect(cloudy.strength > 0.99, "阴天白天就有，不管太阳在窗哪边 s=%.2f", cloudy.strength);
        XRXShadowLook cloudyNight = XRXShadowLookFor((XRXShadow){ 0, 0, 0 }, 3, -10 * deg, 0);
        XRXExpect(cloudyNight.strength == 0, "阴天夜里没有");
        XRXShadowLook partly = XRXShadowLookFor((XRXShadow){ 1.5, 0, 1 }, 3, 15 * deg, 0.5);
        XRXExpect(fabs(partly.dx - mid.dx * 0.5) < 1e-9, "局部多云方向减半");
        XRXExpect(fabs(partly.dy - XRX_SHADOW_DIFFUSE_DROP * 0.5) < 1e-9, "局部多云下沉也减半");
    }

    // 一叠影子：晴天分层（越外越远、越糊、越淡）、有亮边；阴天贴边、没亮边
    {
        double deg = M_PI / 180;
        XRXShadow g = { 1.5, 1.0, 1 };
        XRXShadowStack sun = XRXShadowStackFor(g, 3, 30 * deg, 1, 0);
        XRXShadowStack cloud = XRXShadowStackFor(g, 3, 30 * deg, 0, 0);
        XRXShadowStack partly = XRXShadowStackFor(g, 3, 30 * deg, 0.5, 0);
        for (int i = 1; i < XRX_SHADOW_LAYERS; i++) {
            XRXExpect(hypot(sun.layers[i].dx, sun.layers[i].dy) > hypot(sun.layers[i-1].dx, sun.layers[i-1].dy), "晴：外层更远 %d", i);
            XRXExpect(sun.layers[i].radius > sun.layers[i-1].radius && sun.layers[i].opacity < sun.layers[i-1].opacity, "晴：外层更糊更淡 %d", i);
        }
        XRXExpect(sun.layers[0].dx > 0 && sun.layers[0].dy > 0, "方向跟几何影子");
        XRXExpect(sun.rimX < 0 && sun.rimY < 0 && sun.rimOpacity > 0.5, "亮边在迎光一侧");
        XRXExpect(fabs(hypot(sun.rimX, sun.rimY) - 1) < 1e-9);
        for (int i = 0; i < XRX_SHADOW_LAYERS; i++) {
            XRXExpect(cloud.layers[i].dx == 0 && cloud.layers[i].dy <= 0.05, "阴：几乎不偏 %d", i);
            XRXExpect(cloud.layers[i].radius < sun.layers[i].radius + 0.05, "阴：不外扩 %d", i);
            XRXExpect(fabs(partly.layers[i].dx - sun.layers[i].dx * 0.5) < 1e-9, "局部多云按比例混 %d", i);
        }
        XRXExpect(cloud.layers[0].opacity > sun.layers[0].opacity, "阴：贴边那圈更实");
        XRXExpect(cloud.rimOpacity == 0, "阴：没亮边");
        XRXExpect(fabs(partly.rimOpacity - sun.rimOpacity * 0.5) < 1e-9);

        XRXShadowStack night = XRXShadowStackFor((XRXShadow){ 0, 0, 0 }, 3, -10 * deg, 1, 0);
        XRXShadowStack nightCloud = XRXShadowStackFor((XRXShadow){ 0, 0, 0 }, 3, -10 * deg, 0, 0);
        for (int i = 0; i < XRX_SHADOW_LAYERS; i++) {
            XRXExpect(night.layers[i].opacity == 0 && nightCloud.layers[i].opacity == 0, "夜里都没有 %d", i);
        }
        XRXExpect(night.rimOpacity == 0);

        // 多云：方向和晴天一样，但每层更糊、贴边那层更淡，亮边冷而淡
        XRXShadowStack haze = XRXShadowStackFor(g, 3, 30 * deg, 1, 1);
        XRXExpect(haze.layers[0].dx > 0 && haze.layers[0].dy > 0, "多云还有方向");
        XRXExpect(fabs(atan2(haze.layers[2].dy, haze.layers[2].dx) - atan2(sun.layers[2].dy, sun.layers[2].dx)) < 1e-9, "方向和晴天一致");
        for (int i = 0; i < XRX_SHADOW_LAYERS; i++) XRXExpect(haze.layers[i].radius > sun.layers[i].radius, "多云更糊 %d", i);
        XRXExpect(haze.layers[0].opacity < sun.layers[0].opacity, "多云贴边那层不实");
        XRXExpect(haze.rimOpacity > 0 && haze.rimOpacity < sun.rimOpacity, "多云亮边更淡");
        XRXExpect(sun.rimWarmth == 1 && haze.rimWarmth == 0);

        // 月光：夜里跟月亮，按月相变淡，冷白亮边；阴天夜里、新月时什么都没有
        XRXShadow moonGeo = { -1.2, 0.8, 1 };
        XRXSky full = { (XRXShadow){ 0, 0, 0 }, -30 * deg, moonGeo, 40 * deg, 1.0 };
        XRXSky half = full; half.moonFraction = 0.5;
        XRXSky newMoon = full; newMoon.moonFraction = 0;
        XRXShadowStack m = XRXSkyStackFor(full, 3, 1, 0);
        XRXShadowStack mh = XRXSkyStackFor(half, 3, 1, 0);
        XRXExpect(m.layers[0].dx < 0 && m.layers[0].dy > 0, "月影方向跟月亮");
        XRXExpect(m.rimX > 0 && m.rimY < 0, "月光亮边在月亮一侧");
        XRXExpect(m.rimWarmth == -1 && m.rimOpacity > 0, "月光淡蓝");
        XRXExpect(m.layers[0].opacity < sun.layers[0].opacity && m.rimOpacity < sun.rimOpacity, "满月也比太阳淡");
        XRXExpect(fabs(mh.layers[0].opacity - m.layers[0].opacity * 0.5) < 1e-9, "按月相");
        XRXShadowStack mn = XRXSkyStackFor(newMoon, 3, 1, 0);
        XRXShadowStack mc = XRXSkyStackFor(full, 3, 0, 0);
        for (int i = 0; i < XRX_SHADOW_LAYERS; i++) {
            XRXExpect(mn.layers[i].opacity == 0 && mc.layers[i].opacity == 0, "新月、阴天夜里没有 %d", i);
        }
        XRXExpect(mn.rimOpacity == 0 && mc.rimOpacity == 0);
        // 月光亮边也按物理：朗伯余弦，月亮越低（光越贴墙扫过来）边越亮
        XRXExpect(m.rimSharpness == 1.0, "月光亮边朗伯余弦 sharp=%.2f", m.rimSharpness);
        XRXSky lowMoon = full; lowMoon.moon = (XRXShadow){ -2.4, 1.6, 1 };
        XRXSky highMoon = full; highMoon.moon = (XRXShadow){ -0.3, 0.2, 1 };
        XRXShadowStack ml = XRXSkyStackFor(lowMoon, 3, 1, 0), mhi = XRXSkyStackFor(highMoon, 3, 1, 0);
        XRXExpect(ml.rimOpacity > mhi.rimOpacity, "月亮越低亮边越亮 低%.3f 高%.3f", ml.rimOpacity, mhi.rimOpacity);
        // 白天不受月亮影响
        XRXSky day = { g, 30 * deg, moonGeo, 40 * deg, 1.0 };
        XRXShadowStack d1 = XRXSkyStackFor(day, 3, 1, 0);
        XRXExpect(d1.layers[2].dx == sun.layers[2].dx && d1.rimWarmth == 1, "白天只看太阳");
        XRXExpect(XRXNightness(10 * deg) == 0 && XRXNightness(-10 * deg) == 1 && XRXNightness(-3 * deg) > 0.3);
    }
}
