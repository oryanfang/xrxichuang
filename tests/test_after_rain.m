#import "XRXTest.h"
#import "XRXAfterRain.h"

void test_after_rain(void) {
    const double t = 1797900000, min = 60;
    double e = 0;
    XRXAfterRain s = { 0 };
    s = XRXAfterRainFeed(s, XRXConditionClear, t);
    XRXExpect(XRXAfterRainNow(s, t, &e) == 0, "没下过雨");

    // 中雨 → 10 分钟后看到停了：停在中间
    s = XRXAfterRainFeed(s, XRXConditionModerateRain, t);
    XRXExpect(XRXAfterRainNow(s, t + 1, &e) == 0, "还在下");
    s = XRXAfterRainFeed(s, XRXConditionCloudy, t + 10 * min);
    XRXExpect(XRXAfterRainNow(s, t + 10 * min, &e) == 2 && fabs(e - 5 * min) < 1, "%f", e);
    // 之后每次再喂「阴」不会重新算
    XRXAfterRain again = XRXAfterRainFeed(s, XRXConditionClear, t + 40 * min);
    XRXExpect(again.stoppedAt == s.stoppedAt);
    XRXExpect(XRXAfterRainNow(again, t + 94 * min, &e) == 2 && XRXAfterRainNow(again, t + 96 * min, &e) == 0, "90 分钟干完");
    XRXExpect(XRXAfterRainNowStay(again, t + 49 * min, 0.5, &e) == 2 && XRXAfterRainNowStay(again, t + 51 * min, 0.5, &e) == 0, "一半时长");
    XRXExpect(XRXAfterRainNowStay(again, t + 184 * min, 2, &e) == 2 && XRXAfterRainNowStay(again, t + 186 * min, 2, &e) == 0, "两倍时长");
    // 存盘再读回来一样
    XRXAfterRain back = XRXAfterRainFromDictionary(XRXAfterRainToDictionary(s));
    XRXExpect(back.tier == 2 && back.stoppedAt == s.stoppedAt && back.lastRainAt == s.lastRainAt);

    // 雨后中途又下：收起，停了按新的一场算，不沿用上一场的档
    s = XRXAfterRainFeed(s, XRXConditionLightRain, t + 30 * min);
    XRXExpect(XRXAfterRainNow(s, t + 30 * min, &e) == 0);
    s = XRXAfterRainFeed(s, XRXConditionClear, t + 31 * min);
    XRXExpect(XRXAfterRainNow(s, t + 31 * min, &e) == 1);

    // 大雨收成小雨再停：半小时内算大雨后，小雨拖久了算小雨后
    s = XRXAfterRainFeed((XRXAfterRain){ 0 }, XRXConditionThunder, t);
    XRXAfterRain soon = XRXAfterRainFeed(XRXAfterRainFeed(s, XRXConditionLightRain, t + 15 * min), XRXConditionClear, t + 20 * min);
    XRXExpect(XRXAfterRainNow(soon, t + 20 * min, &e) == 3);
    XRXAfterRain late = XRXAfterRainFeed(XRXAfterRainFeed(s, XRXConditionLightRain, t + 45 * min), XRXConditionClear, t + 50 * min);
    XRXExpect(XRXAfterRainNow(late, t + 50 * min, &e) == 1);

    // 没数据不当成雨停；隔一夜才看到停，早干了；下雪没有雨后
    XRXAfterRain u = XRXAfterRainFeed(s, XRXConditionUnknown, t + 5 * min);
    XRXExpect(u.stoppedAt == 0 && u.lastRainAt == t);
    XRXExpect(XRXAfterRainNow(XRXAfterRainFeed(s, XRXConditionClear, t + 8 * 60 * min), t + 8 * 60 * min, &e) == 0);
    XRXExpect(XRXAfterRainFeed(s, XRXConditionSnow, t + min).tier == 0);
    // 换城市：不把「这边晴」当成「那边雨停」；同一个城市里挪一点没关系
    XRXAfterRain here = XRXAfterRainFeed(XRXAfterRainAt((XRXAfterRain){ 0 }, 51.51, -0.13), XRXConditionHeavyRain, t);
    XRXAfterRain moved = XRXAfterRainFeed(XRXAfterRainAt(here, 31.23, 121.47), XRXConditionClear, t + 5 * min);
    XRXExpect(XRXAfterRainNow(moved, t + 5 * min, &e) == 0);
    XRXAfterRain near = XRXAfterRainFeed(XRXAfterRainAt(here, 51.511, -0.131), XRXConditionClear, t + 5 * min);
    XRXExpect(XRXAfterRainNow(near, t + 5 * min, &e) == 3);
    // 坏数据
    XRXExpect(XRXAfterRainFromDictionary(@{ @"tier": @9, @"tierAt": @1, @"lastRainAt": @1, @"stoppedAt": @1, @"latitude": @0, @"longitude": @0 }).tier == 0);
    XRXExpect(XRXAfterRainFromDictionary(@{ @"tier": @"x" }).tier == 0 && XRXAfterRainFromDictionary(nil).tier == 0);
}
