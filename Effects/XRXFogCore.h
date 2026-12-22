// 雾的画法，桌面和 App 预览共用（见 XRXFogCore.m 开头）。
#pragma once
#import <UIKit/UIKit.h>
#import "XRXCondition.h"

NS_ASSUME_NONNULL_BEGIN

// 后面一层插在 iconContent（图标层）下面，前面薄薄一层插在它上面。
// 不是雾就撤；和现在一样就不动。night：0 = 白天，1 = 深夜，雾的颜色跟着变暗。fade：淡入 / 淡出的秒数，0 = 立刻
void XRXFogCoreShow(UIView *_Nullable home, UIView *_Nullable iconContent, XRXCondition condition, double night, double fade);

NS_ASSUME_NONNULL_END
