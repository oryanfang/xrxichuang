// 偏好：App 写、SpringBoard 读，走 CFPreferences 偏好域 com.xyrith.xrxichuang，
// 写完发 Darwin 通知 XRX_PREFS_CHANGED，SpringBoard 收到后重读。
//
// 谁写哪个 key：用户设置只由 App 写；「当前地点」只由 SpringBoard 写（长按菜单在那边切换），
// 两边不抢同一个 key。
#pragma once
#import <Foundation/Foundation.h>

#define XRX_PREFS_DOMAIN  @"com.xyrith.xrxichuang"
#define XRX_PREFS_CHANGED "com.xyrith.xrxichuang/prefs"

// 总开关，默认开
#define kXRXEnabled     @"enabled"
// 各项效果的开关，默认都开（App 的「效果」一节）
#define kXRXShadows     @"shadows"      // 图标影子
#define kXRXRim         @"rim"          // 向光一侧的亮边
#define kXRXWeatherLink @"weatherLink"  // 跟着天气变；关掉一直按晴天画
#define kXRXMoonlight   @"moonlight"    // 夜里的月影和月光亮边
#define kXRXNightDim    @"nightDim"     // 天黑后整屏调暗
#define kXRXRain        @"rain"         // 下雨时玻璃上的雨丝
#define kXRXSnow        @"snow"         // 下雪时的飘雪和图标积雪
#define kXRXFog         @"fog"          // 起雾时从上往下压的雾
#define kXRXLowPowerPause @"lowPowerPause" // 手机开着低电量模式时，雨雪雾不画（默认开）
#define kXRXDropRate    @"dropRate"     // 雨后水珠每秒画几帧：30 / 60 / 120，默认 30（水珠滑得慢，再高几乎看不出，雨雪雾由系统画，不归它管）
#define kXRXGoldenHour  @"goldenHour"   // 日出后、日落前从迎光一侧斜照进来的一片暖光，默认关
#define kXRXShadowStrength @"shadowStrength" // 影子深浅：乘在算出来的不透明度上，1 = 原样
#define XRX_SHADOW_BEST 1.0
#define XRX_SHADOW_LEAST 0.4
#define XRX_SHADOW_MOST 1.6
#define kXRXAfterRainDrops @"afterRainDrops" // 雨停后留在窗上的水珠，默认开
#define kXRXDropStay    @"dropStay"     // 水珠留多久：乘在各档时长上，0.5 / 1 / 2，默认 1
#define kXRXLightning   @"lightning"    // 雷雨的闪光，默认开；给光敏的人关。恢复默认设置时不动它
#define kXRXLanguage    @"language"     // App 的语言：没有 = 跟随系统，zh / en
#define kXRXHolidays    @"holidays"     // 圣诞（12 月 24 日到 26 日）和元旦的装饰，默认开
#define kXRXFingerWipe  @"fingerWipe"   // 手指划过桌面时擦掉水珠和大雨的水气，默认开
#define kXRXDimStrength @"dimStrength"  // 夜里最暗时黑层的不透明度
#define XRX_DIM_DEFAULT 0.35
#define XRX_DIM_MIN     0.10
#define XRX_DIM_MAX     0.60
// 指定时间：开着时效果停在用户选的那一刻（UTC 时间戳，秒），不跟着真实时间走；默认关
#define kXRXFixedTime     @"fixedTime"
#define kXRXFixedTimeAt   @"fixedTimeAt"
// 「我这里」：从系统「天气」App 收藏里挑的城市（显示名 + 坐标）
#define kXRXHereName    @"hereName"
#define kXRXHereLat     @"hereLatitude"
#define kXRXHereLon     @"hereLongitude"
#define kXRXHereTimeZone @"hereTimeZone"  // 如「Europe/London」；旧版本选的城市没有，App 打开时补上

// 从偏好域重新读一遍（第一次取值时会自动读）
void XRXPrefsReload(void);
BOOL XRXPrefBool(NSString *key, BOOL fallback);
double XRXPrefDouble(NSString *key, double fallback);
NSString *XRXPrefString(NSString *key);
// 影子深浅的倍数，收在允许的范围里
static inline double XRXDropStay(void) { return MAX(0.5, MIN(2, XRXPrefDouble(kXRXDropStay, 1))); }
static inline double XRXShadowStrength(void) { return MAX(XRX_SHADOW_LEAST, MIN(XRX_SHADOW_MOST, XRXPrefDouble(kXRXShadowStrength, XRX_SHADOW_BEST))); }
// 「我这里」的坐标；没选过返回 NO
BOOL XRXPrefHere(double *latitude, double *longitude);

// value 传 nil 表示删除这个 key；notify = YES 时写完发通知
void XRXWritePref(NSString *key, id value, BOOL notify);
void XRXPostPrefsChanged(void);

// 单测用：不经过 CFPreferences，直接设内存里的值
void XRXPrefsSetValuesForTesting(NSDictionary *values);
