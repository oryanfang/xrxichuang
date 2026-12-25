// 调度：全插件共用一个定时器，只在「亮屏 + 解锁 + 停在主屏幕、没被挡住」时跑，其余时候全停。
//
// 三个信号：
// - 亮灭屏：Darwin 通知 com.apple.springboard.hasBlankedScreen（状态 0 = 亮）；不用 hook
// - 锁屏：Darwin 通知 com.apple.springboard.lockstate（状态 0 = 已解锁）；不用 hook
// - 前台 App：hook -[SpringBoard frontDisplayDidChange:]，参数 nil = 主屏幕。
//   一次切换会触发 1～3 次；解锁回到同一个 App 时不再触发，但锁屏前记下的前台 App 还在，结果仍然对
#pragma once
#import <Foundation/Foundation.h>

// animated：NO 表示刚从不可见变成可见（期间时间已经走了），直接跳到当前状态，不做过渡
typedef void (^XRXTickBlock)(BOOL animated);

// 效果模块注册自己的刷新；第一次注册时开始监听
void XRXSchedulerAddTick(XRXTickBlock tick);
BOOL XRXSchedulerVisible(void);
// 亮屏 + 已解锁，不管前台是不是主屏幕
BOOL XRXSchedulerAwake(void);
// 停在主屏幕，但被负一屏、App 资源库或通知中心整个挡住（这时 XRXSchedulerVisible 为 NO）
BOOL XRXSchedulerCovered(void);
// 系统低电量模式开着、且 App 里「低电量模式时暂停」开着：持续动画的效果（雨、雪、雾）不画
BOOL XRXSchedulerLowPower(void);
// 当前的定时器间隔（秒），效果用它决定过渡动画时长；不可见时为 0
double XRXSchedulerInterval(void);
// 有 App 到了前台（包括从一个 App 直接切到另一个），给出它的 bundle ID；在主线程
void XRXSchedulerAddAppObserver(void (^observer)(NSString *bundleID));
// 可见性变了（亮屏 + 解锁 + 主屏幕 ⇄ 其他）或低电量模式变了时调用，在主线程。持续跑动画的效果（雨丝）靠它在看不见时停下
void XRXSchedulerAddVisibilityObserver(void (^observer)(BOOL visible));
