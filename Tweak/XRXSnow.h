// 图标积雪（桌面）。飘着的雪由 XRXRain.x 和雨一起管
#pragma once
#import <UIKit/UIKit.h>
#import "XRXCondition.h"

// 天况、可见性、图标层露出 / 藏起变了都来叫一声：按过去的时间把雪加厚，更新所有图标
void XRXSnowCapsUpdate(XRXCondition condition, BOOL animated);
