// 图标的光影（一叠淡影 + 迎光亮边），桌面和 App 预览页共用。画成什么样由调用方算好 XRXShadowStack 传进来
#pragma once
#import <UIKit/UIKit.h>
#import "XRXShadowMath.h"

NS_ASSUME_NONNULL_BEGIN

// owner：挂这几层的关联对象记在谁身上（桌面是 SBIconView，预览是图标图片视图本身）
// image：图标图片视图，层挂在它里面；不能裁边
// opacityScale：整体浓淡倍数（天况的 opacity × 总强度）
// duration：animated 时的过渡时长
void XRXIconLightApply(id owner, UIView *image, XRXShadowStack stack, double opacityScale, BOOL animated, double duration);
void XRXIconLightHide(id owner, BOOL animated);
BOOL XRXIconLightAttached(id owner);
// 把一层放到图标内容之上、角标等子视图之下（亮边、积雪都这样放）。这一层的 name 要以 xrx 开头，免得被当成图标内容
void XRXIconPlaceAboveContent(CALayer *layer, UIView *image);

#if XRX_DEBUG
// 调试版：重读 fake-rim（「r g b [宽度倍数] [亮度倍数] [集中程度]」），变了返回 YES
BOOL XRXIconLightReloadFakeRim(void);
#endif

NS_ASSUME_NONNULL_END
