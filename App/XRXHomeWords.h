// 首页那句话：按窗外此刻的样子挑一句。只说确实知道的，读不到天气就照实说
#pragma once
#import <Foundation/Foundation.h>
#import "XRXCondition.h"

typedef struct {
    BOOL enabled;            // 总开关
    BOOL hasPlace;           // 选过「我这里」
    XRXCondition condition;  // 此刻的天况；Unknown = 不知道
    int after;               // 雨后第几档，0 = 没有
    double sunAltitude;      // 弧度
    BOOL morning;            // 太阳在东边
    double moonAltitude, moonFraction;
} XRXHomeState;

NSString *XRXHomeWordsFor(XRXHomeState s);
