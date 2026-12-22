// 雪的画法，桌面和 App 预览共用（见 XRXSnowCore.m 开头）。
#pragma once
#import <UIKit/UIKit.h>
#import "XRXCondition.h"

NS_ASSUME_NONNULL_BEGIN

// ---- 飘着的雪：画在 home 里，插在 iconContent（图标层）下面 ----
// 不是雪就撤；和现在一样就不动。fade：淡入 / 淡出的秒数，0 = 立刻
void XRXSnowCoreShow(UIView *_Nullable home, UIView *_Nullable iconContent, XRXCondition condition, double fade);
BOOL XRXSnowCoreIsShowing(void);

// ---- 图标头顶的积雪 ----
// owner：关联对象记在谁身上；image：图标图片视图，雪挂在它里面（图标之上、角标之下），不能裁边
// thickness：厚度（pt），太薄就不显示；seed：同一个图标给同一个值，雪的形状就不变；
// seed % 8 是哪种形状，seed / 8 % 4 是被抖过几次（厚薄不变，起伏换一换）
void XRXSnowCapApply(id owner, UIView *image, double thickness, NSUInteger seed, BOOL animated);
void XRXSnowCapHide(id owner, BOOL animated);
BOOL XRXSnowCapAttached(id owner);
// 晃了一下：雪帽变薄到 to（形状也变一点），同时从它身上某一段洒下一阵细雪，洒完自己撤。
// force 0～1 晃得多重；direction -1～1 往哪边甩
#define XRX_SNOW_SHED_SECONDS 0.3
void XRXSnowCapShed(id owner, UIView *home, UIView *image, double to, NSUInteger seed, double force, double direction);

// 积雪最厚多少（pt）
#define XRX_SNOW_MAX 9.0

NS_ASSUME_NONNULL_END
