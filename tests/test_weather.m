#import "XRXTest.h"
#import "XRXCondition.h"
#import "XRXWeatherState.h"

static void test_condition(void) {
    XRXExpect(XRXConditionForWeatherKit(@"drizzle") == XRXConditionLightRain, "毛毛雨");
    XRXExpect(XRXConditionForWeatherKit(@"sunShowers") == XRXConditionLightRain, "太阳雨");
    XRXExpect(XRXConditionForWeatherKit(@"rain") == XRXConditionModerateRain, "雨");
    XRXExpect(XRXConditionForWeatherKit(@"heavyRain") == XRXConditionHeavyRain);
    XRXExpect(XRXConditionForWeatherKit(@"thunderstorms") == XRXConditionThunder);
    XRXExpect(XRXConditionForWeatherKit(@"hurricane") == XRXConditionHeavyRain, "台风按大雨");
    XRXExpect(XRXConditionIsRain(XRXConditionThunder) && !XRXConditionIsSnow(XRXConditionThunder));
    XRXExpect(XRXConditionForWeatherKit(@"cloudy") == XRXConditionCloudy);
    XRXExpect(XRXConditionForWeatherKit(@"mostlyCloudy") == XRXConditionCloudy);
    XRXExpect(XRXConditionForWeatherKit(@"flurries") == XRXConditionLightSnow);
    XRXExpect(XRXConditionForWeatherKit(@"snow") == XRXConditionSnow);
    XRXExpect(XRXConditionForWeatherKit(@"blizzard") == XRXConditionHeavySnow);
    XRXExpect(XRXConditionForWeatherKit(@"sleet") == XRXConditionModerateRain, "雨夹雪按中雨");
    XRXExpect(XRXConditionIsSnow(XRXConditionLightSnow) && XRXConditionIsSnow(XRXConditionHeavySnow));
    XRXExpect(!XRXConditionIsSnow(XRXConditionHeavyRain) && !XRXConditionIsRain(XRXConditionSnow));
    XRXExpect(XRXConditionForWeatherKit(@"foggy") == XRXConditionFog);
    XRXExpect(XRXConditionForWeatherKit(@"haze") == XRXConditionCloudy && XRXConditionForWeatherKit(@"blowingDust") == XRXConditionCloudy, "霾、沙尘按阴");
    XRXExpect(!XRXConditionIsRain(XRXConditionFog) && !XRXConditionIsSnow(XRXConditionFog) && XRXDiffuseForCondition(XRXConditionFog).direction == 0);
    XRXExpect(XRXConditionForWeatherKit(@"partlyCloudy") == XRXConditionPartlyCloudy);
    XRXExpect(XRXConditionForWeatherKit(@"mostlyClear") == XRXConditionClear);
    XRXExpect(XRXConditionForWeatherKit(@"windy") == XRXConditionClear, "风不影响光线");
    XRXExpect(XRXConditionForWeatherKit(@"HEAVYRAIN") == XRXConditionHeavyRain, "大小写不敏感");
    XRXExpect(XRXConditionForWeatherKit(@"somethingNew") == XRXConditionUnknown);
    XRXExpect(XRXConditionForWeatherKit(nil) == XRXConditionUnknown);
    // WeatherKit 全部 34 种天况（iOS 16 SDK）都要有归类
    NSArray *all = @[@"blizzard", @"blowingDust", @"blowingSnow", @"breezy", @"clear", @"cloudy", @"drizzle",
                     @"flurries", @"foggy", @"freezingDrizzle", @"freezingRain", @"frigid", @"hail", @"haze",
                     @"heavyRain", @"heavySnow", @"hot", @"hurricane", @"isolatedThunderstorms", @"mostlyClear",
                     @"mostlyCloudy", @"partlyCloudy", @"rain", @"scatteredThunderstorms", @"sleet", @"smoky",
                     @"snow", @"strongStorms", @"sunFlurries", @"sunShowers", @"thunderstorms", @"tropicalStorm",
                     @"windy", @"wintryMix"];
    for (NSString *n in all) XRXExpect(XRXConditionForWeatherKit(n) != XRXConditionUnknown, "%s 没有归类", n.UTF8String);

    XRXExpect(XRXConditionIsRain(XRXConditionLightRain) && XRXConditionIsRain(XRXConditionModerateRain) &&
              XRXConditionIsRain(XRXConditionHeavyRain));
    XRXExpect(!XRXConditionIsRain(XRXConditionCloudy));

    XRXCondition c = XRXConditionUnknown;
    XRXExpect(XRXConditionParse(@"cloudy\n", &c) && c == XRXConditionCloudy);
    XRXExpect(XRXConditionParse(@" HeavyRain", &c) && c == XRXConditionHeavyRain);
    XRXExpect(!XRXConditionParse(@"30", &c), "不再认数字码");
    XRXExpect(XRXConditionParse(@"midrain", &c) && c == XRXConditionModerateRain);
    XRXExpect(!XRXConditionParse(@"sunny", &c));
    XRXExpect(!XRXConditionParse(@"", &c));
    XRXExpect(!XRXConditionParse(@"12abc", &c));
    for (NSInteger i = XRXConditionUnknown; i <= XRXConditionLast; i++) {
        XRXExpect(XRXConditionParse(XRXConditionName(i), &c) && c == i, "名字能读回来 %ld", (long)i);
    }

    // 晴天和没数据是直射光，阴天漫射，局部多云在中间
    XRXDiffuse clear = XRXDiffuseForCondition(XRXConditionClear);
    XRXDiffuse partly = XRXDiffuseForCondition(XRXConditionPartlyCloudy);
    XRXDiffuse cloudy = XRXDiffuseForCondition(XRXConditionCloudy);
    XRXDiffuse unknown = XRXDiffuseForCondition(XRXConditionUnknown);
    XRXExpect(clear.opacity == 1 && unknown.opacity == 1 && cloudy.opacity > 0, "阴天也有影子");
    XRXExpect(clear.direction == 1 && unknown.direction == 1 && cloudy.direction == 0, "晴有方向、阴没方向");
    XRXExpect(partly.direction == 1 && partly.haze == 1 && clear.haze == 0 && cloudy.direction == 0, "多云 = 有方向的薄云光");

    // 过渡：两头等于起止值，中间单调，越界夹住
    XRXDiffuse a = XRXDiffuseBlend(clear, cloudy, 0);
    XRXDiffuse b = XRXDiffuseBlend(clear, cloudy, 1);
    XRXDiffuse m = XRXDiffuseBlend(clear, cloudy, 0.5);
    XRXDiffuse q = XRXDiffuseBlend(clear, cloudy, 0.25);
    XRXExpect(a.direction == 1 && a.opacity == clear.opacity);
    XRXExpect(b.direction == 0 && b.opacity == cloudy.opacity);
    XRXExpect(fabs(m.direction - 0.5) < 1e-9, "中点正好一半");
    XRXExpect(q.direction < 1 && q.direction > m.direction);
    XRXExpect(q.direction > 0.75, "开头慢：四分之一时间走不到四分之一");
    XRXExpect(XRXDiffuseBlend(clear, cloudy, -1).direction == 1 && XRXDiffuseBlend(clear, cloudy, 2).direction == 0);
}

static void test_state(void) {
    double lat = 31.23, lon = 121.47, t0 = 1.8e9;
    XRXWeatherSample none = XRXWeatherSampleFromDictionary(nil);
    XRXExpect(none.fetchedAt == 0);
    XRXExpect(XRXWeatherEffective(none, t0, lat, lon) == XRXConditionUnknown);
    XRXExpect(XRXWeatherDue(none, t0, lat, lon, 0), "没取过就取");

    XRXWeatherSample s = { XRXConditionCloudy, t0, lat, lon };
    XRXExpect(XRXWeatherEffective(s, t0 + 60, lat, lon) == XRXConditionCloudy);
    XRXExpect(XRXWeatherEffective(s, t0 + 60, lat + 0.01, lon + 0.01) == XRXConditionCloudy, "同城小偏差");
    XRXExpect(XRXWeatherEffective(s, t0 + 60, 39.9, 116.4) == XRXConditionUnknown, "换城市不算数");
    XRXExpect(XRXWeatherEffective(s, t0 + XRX_WEATHER_MAX_AGE - 1, lat, lon) == XRXConditionCloudy);
    XRXExpect(XRXWeatherEffective(s, t0 + XRX_WEATHER_MAX_AGE + 1, lat, lon) == XRXConditionUnknown, "过期");

    XRXExpect(!XRXWeatherDue(s, t0 + 60, lat, lon, t0 - 20), "刚取到");
    XRXExpect(XRXWeatherDue(s, t0 + XRX_WEATHER_INTERVAL, lat, lon, t0 - 20), "到 30 分钟");
    XRXExpect(XRXWeatherDue(s, t0 + 60, 39.9, 116.4, 0), "换地点立刻取");
    XRXExpect(XRXWeatherDue(s, t0 - 600, lat, lon, 0), "时间被往回调");

    XRXWeatherSample rain = { XRXConditionModerateRain, t0, lat, lon };
    XRXExpect(!XRXWeatherDue(rain, t0 + XRX_WEATHER_RAIN_INTERVAL - 1, lat, lon, 0));
    XRXExpect(XRXWeatherDue(rain, t0 + XRX_WEATHER_RAIN_INTERVAL, lat, lon, 0), "下雨时 15 分钟");

    // 发了请求还没结果：5 分钟内不再发
    XRXExpect(!XRXWeatherDue(none, t0 + 60, lat, lon, t0), "等回调或刚失败");
    XRXExpect(XRXWeatherDue(none, t0 + XRX_WEATHER_RETRY, lat, lon, t0), "失败 5 分钟后重试");
    double attempt = t0 + XRX_WEATHER_INTERVAL;
    XRXExpect(!XRXWeatherDue(s, attempt + 30, lat, lon, attempt), "到点发了，还在等");

    // 存取
    XRXWeatherSample back = XRXWeatherSampleFromDictionary(XRXWeatherSampleToDictionary(s));
    XRXExpect(back.condition == s.condition && back.fetchedAt == t0 &&
              back.latitude == lat && back.longitude == lon, "存了能读回来");
    XRXExpect(XRXWeatherSampleFromDictionary(@{@"condition": @"x"}).fetchedAt == 0, "坏数据");
    NSMutableDictionary *bad = [XRXWeatherSampleToDictionary(s) mutableCopy];
    bad[@"condition"] = @99;
    XRXExpect(XRXWeatherSampleFromDictionary(bad).fetchedAt == 0, "分类越界");
    bad = [XRXWeatherSampleToDictionary(s) mutableCopy];
    bad[@"latitude"] = @200;
    XRXExpect(XRXWeatherSampleFromDictionary(bad).fetchedAt == 0, "坐标越界");

    XRXExpect(XRXWeatherSamePlace(0, 179.99, 0, -179.99), "跨 180° 经线");
}

void test_weather(void) {
    test_condition();
    test_state();
}
