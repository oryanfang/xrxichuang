// 节日。
// 圣诞：12 月 24 日到 26 日，刚打开过的 App 戴一顶帽子，天黑后屏幕底边透出炉火的暖光，App 的窗台换成小圣诞树。
// 日期按手机的时区算，不跟选的城市走：过节的是看手机的人
// 元旦：1 月 1 日上午第一次看到桌面时，照进一片暖光，停几秒就褪掉，只此一次（见 XRXNight.x）；
// 这一条按选的城市算，因为光是从那里照进来的。12 月 31 日和 1 月 1 日 App 开屏写「元旦快乐」
#pragma once
#import <Foundation/Foundation.h>

// 今天是 24、25 还是 26；不在这三天返回 0
int XRXChristmasDay(double now, NSTimeZone *zone);
// 同上，再看总开关和「节日装饰」开关。调试版 fake-christmas 文件写 24 / 25 / 26 / 31 / 1 / 0 可以盖过日期
int XRXChristmasToday(void);

// 是不是 12 月 31 日或 1 月 1 日；后一个再看开关
BOOL XRXNewYearDay(double now, NSTimeZone *zone);
BOOL XRXNewYearToday(void);
// 那个经度上是不是 1 月 1 日的上午。按太阳时算，不需要知道时区
BOOL XRXFirstMorning(double now, double longitude);

// 帽子怎么戴：角度往左歪为正（度），帽檐中点离图标左上角多远（图标边长的比例）
typedef struct { double angle, x, y; } XRXHatPose;
// 24 日端正，25 日歪了，26 日快滑下来
XRXHatPose XRXHatPoseForDay(int day);
