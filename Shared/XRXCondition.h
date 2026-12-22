// 天况分类：Apple 天气（WeatherKit）的天况名 → 西窗关心的几类。纯 Foundation，有单测。
//
// 归类原则：只分「有没有阳光」和「有没有雨雪」。
// 雪分三档、雾单独画；霾、沙尘、烟按阴天处理；冰雹、台风算大雨；风、冷、热这类不影响光线的天况算晴。
#pragma once
#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, XRXCondition) {
    XRXConditionUnknown = 0,   // 没数据、过期、不认识的天况：效果退回只有光影（同晴）
    XRXConditionClear,         // 晴、大部晴朗
    XRXConditionPartlyCloudy,  // 局部多云：太阳时有时无
    XRXConditionCloudy,        // 多云、阴、霾、沙尘
    XRXConditionLightRain,     // 小雨：毛毛雨、零星阵雨（淅淅沥沥）
    XRXConditionModerateRain,  // 中雨：雨、阵雨、冻雨、雨夹雪（打伞溅鞋那种）
    XRXConditionHeavyRain,     // 大雨：大雨、台风、冰雹
    // 数值会存进状态文件，新的只往后加
    XRXConditionLightSnow,     // 小雪：只飘，不积
    XRXConditionSnow,          // 中雪：飘，图标头顶慢慢积
    XRXConditionHeavySnow,     // 大雪、暴风雪：更密，积得更快
    XRXConditionThunder,       // 雷雨：大雨的窗户 + 隔一阵远处的天光
    XRXConditionFog,           // 雾：从上往下压，越高越看不见
    XRXConditionLast = XRXConditionFog,  // 范围检查用，加新类时跟着改
};

// Apple 天气（WeatherKit）的天况名，如 drizzle / rain / heavyRain；不认识返回 Unknown
XRXCondition XRXConditionForWeatherKit(NSString *name);
BOOL XRXConditionIsRain(XRXCondition condition);   // 含雷雨
BOOL XRXConditionIsSnow(XRXCondition condition);

// 调试日志和假数据文件用的名字：clear / partly / cloudy / rain / midrain / heavyrain / lightsnow / snow / heavysnow / thunder / fog / unknown
NSString *XRXConditionName(XRXCondition condition);
// 认上面这些名字；认不出返回 NO
BOOL XRXConditionParse(NSString *text, XRXCondition *condition);

// 影子随天况变化。晴天和阴天的区别是「是哪种光」，不是「淡和更淡」：
// 具体样子（分层半影 + 亮边 / 贴边暗圈）见 XRXShadowStackFor，这里只给混合比例。
//   direction：1 = 直射光（晴、多云），0 = 漫射光（阴），中间按比例混
//   haze：直射光隔着多厚的薄云。0 = 晴（影子边实、亮边暖），1 = 局部多云（影子边化开、亮边冷白变淡）
//   opacity：整体再乘的浓淡，留给雾、雪这类要更淡的天况；现在都是 1
typedef struct {
    double opacity;
    double direction;
    double haze;
} XRXDiffuse;

XRXDiffuse XRXDiffuseForCondition(XRXCondition condition);

// 天况变化时的过渡：从 from 平滑过到 to，progress 0～1（两头慢、中间快，起止都不突兀）。
// 几个量一起插值：影子一边缩回图标下面、一边收成贴边的暗圈，亮边同时褪掉。
#define XRX_WEATHER_FADE_SECONDS 4.5
XRXDiffuse XRXDiffuseBlend(XRXDiffuse from, XRXDiffuse to, double progress);
