// 设置页「此刻」那两行：当地天气、下一次日出日落、桌面上正在显示哪些效果。纯 Foundation，有单测。
#pragma once
#import <Foundation/Foundation.h>
#import "XRXCondition.h"

typedef struct {
    double time, latitude, longitude;   // 光影按哪一刻、哪里算（固定了时间就是固定的那一刻）
    XRXCondition condition;             // 当地天气；Unknown = 没有数据
    int after;                          // 雨后第几档，0 = 没有
    BOOL lowPower;                      // 手机开着低电量模式
} XRXNowState;

NSString *XRXNowWeatherName(XRXCondition condition);
// time 之后 24 小时内最近的一次日出或日落，UTC 秒；rise 写是不是日出。极昼极夜没有，返回 0
double XRXNextSunEvent(double time, double latitude, double longitude, BOOL *rise);
// 按现在的开关，桌面上有哪些效果；一样都没有就是空的
NSArray<NSString *> *XRXNowEffects(XRXNowState s);
