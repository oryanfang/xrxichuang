// 把「活图标」画成一张图，并挂到西窗自己的图标上
#pragma once
#import <UIKit/UIKit.h>
#import "XRXLiveIconMath.h"

NS_ASSUME_NONNULL_BEGIN

// 像文件夹一样透出壁纸：底下一层模糊的壁纸，上面盖这张半透明的图（一层浅白 + 光照到的那一片）。
// dark：深色外观，浅白更淡，和系统文件夹一致。圆角由图层裁；同样的光不重画
// 返回的是 CGImage，用 id 交出去，拿到的人自己留得住。以前返回裸的 CGImageRef，图只靠缓存留着，
// 缓存正好把它清掉时，SpringBoard 就会崩
id _Nullable XRXLiveIconImage(XRXLiveIconLook look, BOOL dark, size_t pixels);
// 挂上去的同时把图标原来那张图藏起来（不删，拿下来就恢复）。
// 挂在图标图片之上，亮边、积雪、水珠和角标之下。owner 是 SBIconView
void XRXLiveIconApply(id owner, UIView *image, XRXLiveIconLook look, BOOL animated, double duration);
// 图标视图被回收去装别的 App、或者西窗关掉时拿下来
void XRXLiveIconRemove(id owner);
BOOL XRXLiveIconAttached(id owner);

NS_ASSUME_NONNULL_END
