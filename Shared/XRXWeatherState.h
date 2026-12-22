// 天气状态：上一次取到的结果、它还算不算数、什么时候该再取。纯 Foundation，有单测。
//
// 时间一律用真实时间（不受调试版假时间影响）：天气是「现在」的天气，假时间只用来预览光影。
// 「雨后」状态机放到 M8 再加，这里先只管取数和过期。
#pragma once
#import <Foundation/Foundation.h>
#import "XRXCondition.h"

// 正常 30 分钟取一次；下雨时 15 分钟，尽快发现雨停
#define XRX_WEATHER_INTERVAL       (30 * 60.0)
#define XRX_WEATHER_RAIN_INTERVAL  (15 * 60.0)
// 取失败后至少隔 5 分钟再试，免得网络不好时反复请求
#define XRX_WEATHER_RETRY          (5 * 60.0)
// 超过 3 小时没更新成功就不信了，退回只显示光影
#define XRX_WEATHER_MAX_AGE        (3 * 3600.0)

typedef struct {
    XRXCondition condition;
    double fetchedAt;    // 取到的时刻（UTC 秒）；0 = 从没取到过
    double latitude;     // 取的是哪里的天气
    double longitude;
} XRXWeatherSample;

// 两个坐标算不算同一个地方（城市粒度，约 5 km 内）
BOOL XRXWeatherSamePlace(double lat1, double lon1, double lat2, double lon2);

// 现在该用哪种天况：没取到过、过期、地点不对都算 Unknown
XRXCondition XRXWeatherEffective(XRXWeatherSample sample, double now, double latitude, double longitude);

// 现在该不该发请求。lastAttempt：上一次发请求的时刻（0 = 没发过）；换了地点时调用方要把它清 0
BOOL XRXWeatherDue(XRXWeatherSample sample, double now, double latitude, double longitude, double lastAttempt);

// 存成状态文件（respring 后恢复）
NSDictionary *XRXWeatherSampleToDictionary(XRXWeatherSample sample);
// 坏数据返回 fetchedAt = 0 的空样本
XRXWeatherSample XRXWeatherSampleFromDictionary(NSDictionary *dict);
