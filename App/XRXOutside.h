// 看一眼窗外：时间、太阳月亮、天气、是不是刚下过雨。开屏和设置页共用
#pragma once
#import "XRXHomeWords.h"
#import "XRXWallLight.h"

typedef struct {
    XRXHomeState state;
    XRXWallLook look;
    BOOL night;    // 该用夜色：窗外天黑了，或者看手机的人这边是晚上、开着深色模式
    double dusk;   // 太阳快下山时 0→1，纸色先慢慢沉下来
    double time, latitude, longitude;   // 按哪一刻、哪里看的
} XRXOutside;
XRXOutside XRXLookOutside(NSString *pretend);   // pretend 只在调试版有用：「midrain 18:20 after=2」
