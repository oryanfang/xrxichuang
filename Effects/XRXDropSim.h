// 雨后大珠的模拟：落、滑、留尾珠、合并、变干。分两段：
// - 雨里（raining）：照 Codrops RainEffect（raindrops.js），满屏都在冲。只用来在开场前走一小段，铺出水痕和尾珠
// - 雨停：大多数水珠挂着不动，隔几秒才有一颗够重的慢慢溜一段、停一下、有时再溜一段，越干越少（真窗户上的水珠动得慢）
// 只算位置和大小，不碰图层；坐标是 pt，左上角为原点
#pragma once
#import <stdbool.h>
#import <stdint.h>

enum { kXRXSimMax = 400 };

typedef struct {
    double x, y, r, spreadX, spreadY, momentum, momentumX, lastSpawn, nextSpawn, shrink;
    double run, pace, rest, grow;   // 雨停后：这一段还剩多少 pt、想要的速度 pt/s、歇多久再溜（秒）、合并来的水还没长完的半径
    uint32_t id, parent;
    bool isNew, killed;
} XRXSimDrop;

typedef struct {
    int count;           // 开场铺几颗大珠
    double minR, maxR;   // 模拟里的半径；看得见的部分约是它的 1/3 宽、1/2 高
    double fall;         // 越大越少有珠子自己往下走
    double rain;         // 雨里落新珠的几率（每 1/60 秒）
    double slides;       // 雨停后整块玻璃每秒有几颗开始往下溜（刚停的时候；越干越少）
    double drips;        // 雨停后每秒添几颗新珠（屋檐滴下来的）
    double speed;        // 动作快慢，v10 用 0.4
    double duration;     // 多少秒干完
} XRXSimOptions;

typedef struct {
    XRXSimOptions o;
    XRXSimDrop drops[kXRXSimMax];
    int n;
    bool raining;
    double width, height, time;
    uint32_t nextID;
    uint64_t rng;
} XRXSim;

void XRXSimReset(XRXSim *s, XRXSimOptions o, double width, double height, uint64_t seed);
// 三档的定稿参数（1 = 小雨后，2 = 中雨后，3 = 大雨后）
XRXSimOptions XRXSimTier(int tier);
// 开场前先下一会儿雨，再停：之后从「刚停」开始计时
void XRXSimRainOut(XRXSim *s, double seconds, void (^cleared)(double x, double y, double r));
// 走一步（1/60 秒）；返回有没有珠子在动（落下、滑、刚落地还在摊开）。cleared 每有一颗滑过就回调一次，用来擦掉细水珠
bool XRXSimStep(XRXSim *s, void (^cleared)(double x, double y, double r));
// 抹掉圆里的珠子，返回抹掉几颗
int XRXSimWipe(XRXSim *s, double x, double y, double radius);
// 0 = 刚停雨，1 = 干完
double XRXSimDryness(const XRXSim *s);
