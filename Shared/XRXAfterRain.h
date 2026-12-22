// 雨后状态机：什么时候算雨停、停的是哪一档、现在走到第几秒。纯 Foundation，有单测。
//
// 天气只在看着桌面时才知道（15～30 分钟取一次），雨多半是在没看的时候停的，所以按时刻推算、存盘，注销后接着走。
// 时间一律用真实时间。
#pragma once
#import <Foundation/Foundation.h>
#import "XRXCondition.h"

// 雨常常是慢慢收小才停：停之前这么久里下过的最大一档，算这场雨的档位
#define XRX_AFTER_RAIN_MEMORY (30 * 60.0)

typedef struct {
    int tier;            // 这场雨算哪档：1 小、2 中、3 大（含雷雨），0 = 没下过
    double tierAt;       // 最后一次看到这一档的时刻
    double lastRainAt;   // 最后一次看到在下雨的时刻
    double stoppedAt;    // 推算的雨停时刻；0 = 还在下，或没有雨后
    double latitude, longitude;   // 哪里的雨
} XRXAfterRain;

int XRXAfterRainTierFor(XRXCondition condition);   // 不是雨返回 0
double XRXAfterRainDuration(int tier);             // 这一档多少秒干完
// 喂之前先对一下地点：换了城市就从头来，免得把「这边晴」当成「那边雨停」
XRXAfterRain XRXAfterRainAt(XRXAfterRain s, double latitude, double longitude);
// 看到一次天况就喂一次。Unknown（没数据、过期）不当成雨停，原样返回；下雪就没有雨后了
XRXAfterRain XRXAfterRainFeed(XRXAfterRain s, XRXCondition condition, double now);
// 现在该铺哪一档，0 = 不铺；elapsed 是雨停后过了多少秒
int XRXAfterRainNow(XRXAfterRain s, double now, double *elapsed);
// 同上，时长乘 stay
int XRXAfterRainNowStay(XRXAfterRain s, double now, double stay, double *elapsed);

NSDictionary *XRXAfterRainToDictionary(XRXAfterRain s);
XRXAfterRain XRXAfterRainFromDictionary(NSDictionary *dict);   // 坏数据返回空状态
