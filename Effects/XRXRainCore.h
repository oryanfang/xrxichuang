// 雨的画法，桌面和 App 预览共用（见 XRXRainCore.m 开头）。
#pragma once
#import <UIKit/UIKit.h>
#import "XRXCondition.h"

NS_ASSUME_NONNULL_BEGIN

// 窗台：返回各块的矩形（home 坐标），顺便给出圆角半径和一句说明（写日志用）；没有窗台返回空数组
typedef NSArray<NSValue *> *_Nonnull (^XRXRainSillProvider)(UIView *home, double *radius, NSString *_Nullable __autoreleasing *_Nullable kind);

// 画在 home 里，插在 iconContent（图标层）下面；iconContent 不是 home 的直接子视图时插在最底下。都是弱引用
void XRXRainCoreSetHost(UIView *_Nullable home, UIView *_Nullable iconContent);
void XRXRainCoreSetSillProvider(XRXRainSillProvider _Nullable provider);
// 看不见时计时器空转（不发雨滴、不算大雨窗户）；不设就当一直看得见
void XRXRainCoreSetVisibleProvider(BOOL (^_Nullable visible)(void));

// 按天况显示：不是雨就撤（animated 慢慢淡出）；和现在一样就不动；换了档交叉过渡
void XRXRainCoreShow(XRXCondition condition, BOOL animated);
// 同上，但一出来就是完整的，不淡入（从 App 回桌面时用）
void XRXRainCoreShowInstantly(XRXCondition condition);
void XRXRainCoreRemove(BOOL animated);
// 雷雨天光多亮：0 = 白天，1 = 深夜。夜里屏幕本来就暗，闪光要收着
void XRXRainCoreSetNight(double night);
// 手指擦水气（大雨 / 雷雨的窗户才有用）：phase 0 按下、1 移动、2 抬起或取消；point 是 home 坐标。
// 只是旁听，调用方照常把触摸交给系统
void XRXRainCoreFingerWipe(CGPoint point, int phase);
BOOL XRXRainCoreIsShowing(void);
XRXCondition XRXRainCoreShownCondition(void);
// home 尺寸变了（转屏等）就要重建
BOOL XRXRainCoreNeedsRelayout(void);
// 按现在的天况、现在的尺寸和参数重建
void XRXRainCoreRebuild(void);

#if XRX_DEBUG
// 调试版 fake-rain 的文本（格式见 XRXRainCore.m）；参数变了返回 YES，调用方再 XRXRainCoreRebuild
BOOL XRXRainCoreApplyTuning(NSString *_Nullable text);
#endif

NS_ASSUME_NONNULL_END
