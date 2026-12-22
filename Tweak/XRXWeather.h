// 取天气：在 SpringBoard 里按「我这里」的坐标调 WeatherKit（Apple 天气，和系统天气 App 同源，XRXWeatherKit.swift）。
// App 平时不运行，所以取数只能放在这边。
//
// 只在可见时（亮屏 + 解锁 + 主屏幕）跟着调度器检查要不要取；正常 30 分钟一次、下雨 15 分钟，
// 换地点立刻取，失败 5 分钟后再试。结果存一份状态文件，respring 后接着用。
//
// 调试版假天气：/var/mobile/Library/Caches/com.xyrith.xrxichuang.fake-weather
//   写 clear / partly / cloudy / rain / midrain / heavyrain / lightsnow / snow / heavysnow / thunder / fog，或者一个天况码（如 26）。
//   有这个文件就不联网，锁屏再解锁（或回到主屏幕）生效；删掉文件恢复真实天气。
#pragma once
#import <Foundation/Foundation.h>
#import "XRXCondition.h"

// 现在该按哪种天况画（没数据 / 过期 / 关着总开关时是 Unknown）
XRXCondition XRXWeatherCurrent(void);

// 天况变了（取到新结果、假天气改了）时调用，在主线程
void XRXWeatherAddObserver(dispatch_block_t block);
