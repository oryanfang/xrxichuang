// 从加速度判断「在摇手机」：轻轻来回晃就算，走路、拿起放下不算。纯计算，有单测。
// 每晃一下（方向反过来一次）报一次，效果跟着手走，不是触发一次播一段。
#pragma once
#import <Foundation/Foundation.h>

// 至少一下要有多大力（g）。系统摇动事件真机上要到 2g 左右才来
#define XRX_SHAKE_PEAK 0.7
// 连着来回几下才开始算：拿起、放下只有一两下
#define XRX_SHAKE_TURNS 3

typedef struct {
    double peakNeeded;      // 0 = 用 XRX_SHAKE_PEAK
    double gravity[3];
    BOOL hasGravity;
    double last[3];         // 上一下的方向
    double lastAt;
    double swing;           // 这一下到现在的最大力
    double strongest;       // 这一阵的最大力
    int turns;
} XRXShakeDetector;

// 喂一个样本（单位 g，含重力；now 秒）。正好晃了一下就返回这一下的力（g），否则返回 0。
// direction：手机左右方向上，上面松着的东西往哪边甩（-1～1，右为正）
double XRXShakeFeed(XRXShakeDetector *d, double x, double y, double z, double now, double *direction);
