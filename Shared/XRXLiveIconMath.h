// 西窗自己的图标是活的：一半晒着、一半没晒着，明暗的交界跟着目的地的太阳和月亮走。
// 这里只把天上的光换算成「怎么画」，纯 C，有单测；画在 Effects/XRXLiveIcon.m。
#pragma once
#include "XRXShadowMath.h"
#include "XRXCondition.h"

typedef struct {
    double lightX, lightY;  // 指向光的单位向量（屏幕坐标，向下为正）
    double contrast;        // 0～1：明暗分得多开。再暗也留一点，不然像没加载出来的空白图标
    double low;             // 0 = 光高高的，1 = 贴着地平线：越低越暖，晒到的越少
    double moon;            // 0 = 日光，1 = 月光
    double night;           // 0～1，见 XRXNightness
    double haze;            // 0～1：隔着薄云，交界糊开
    double wet;             // 1 = 下雨，底色偏灰蓝
} XRXLiveIconLook;

// sky 和图标影子用的是同一份：目的地的经纬度、西窗此刻的时间，不看手机的时区
XRXLiveIconLook XRXLiveIconLookFor(XRXSky sky, double maxLength, XRXDiffuse diffuse, XRXCondition condition);
