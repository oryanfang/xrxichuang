// 「现在几点、在哪里」：效果都按这里给的时间和地点算。
// 调试版可以用假数据文件改写，不用真等到傍晚、也不用真去别的城市：
//   /var/mobile/Library/Caches/com.xyrith.xrxichuang.fake-time
//     2026-12-02T08:00:00Z          从这个时刻开始，按正常速度往前走
//     speed=60                      从现在开始，一分钟走一小时
//     start=2026-12-01T22:30:00Z speed=1200   快速预览：约 30 秒走完上海冬天的一个白天
//     start=2026-12-02T22:00:00Z speed=60
//     speed=0 start=…               停在这个时刻
//   /var/mobile/Library/Caches/com.xyrith.xrxichuang.fake-location
//     31.23,121.47                  纬度,经度（东经为正）
// App 里「指定时间」开着时停在选的那一刻不走（正式版也有）；调试版有 fake-time 文件时文件优先。
// 写完锁屏再解锁生效（手机上没有 notifyutil，借系统的锁屏状态通知重读）。正式版没有这些。
#pragma once
#import <Foundation/Foundation.h>

void XRXClockReload(void);
// UTC 时间戳（秒）
double XRXClockNow(void);
// 时间流速：1 = 正常；调试时可以加快，定时器据此缩短间隔
double XRXClockSpeed(void);
// 有地点返回 YES：正式版用 App 里选的「我这里」；调试版有假地点文件时以假地点为准
BOOL XRXClockLocation(double *latitude, double *longitude);
