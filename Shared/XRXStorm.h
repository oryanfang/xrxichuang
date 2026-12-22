// 雷雨的天光什么时候亮：完全由时刻算出来，像窗外真有一场雷雨，不管有没有人看都在打。
// 不用后台计时：看不见时什么都不跑，回到桌面一算就知道打到哪儿了，正好在亮就从一半接着放。纯计算，有单测。
#pragma once
#import <Foundation/Foundation.h>

// 时间切成一段一段，每段里亮一次，在段内的位置是乱的。两次之间 40～90 秒
#define XRX_STORM_SLOT   65.0
#define XRX_STORM_JITTER 25.0

// 第 slot 次天光的时刻（1970 起的秒）。every > 0 时改成固定间隔（调试用）
double XRXStormFlashTime(int64_t slot, double every);
// now 之前（含）最近的一次是第几次；下一次就是它 + 1
int64_t XRXStormLastFlash(double now, double every);
// 第 slot 次天光自己的第 index 个随机数，0～1：同一次不管从哪一刻开始看，位置和亮法都一样
double XRXStormRandom(int64_t slot, int index);
