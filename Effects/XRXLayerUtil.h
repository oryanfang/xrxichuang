// 图层小工具，桌面和预览共用
#pragma once
#import <QuartzCore/QuartzCore.h>

// 让这一层不参与点击判断。
// 纯 CALayer 在 UIKit 里本来就不挡触摸，但系统底层（backboardd）判断一下点击该交给哪个进程时，看的是整棵图层树，
// zPosition 也算。主屏幕下划出来的搜索是 Spotlight 进程的画面嵌在主屏幕里（西窗夜里的暗色层
// zPosition 10000 盖在它上面，点建议里的 App 被判成点到 SpringBoard 自己，没反应；白天暗色层透明度 0 不出事）。
// 关掉私有的 allowsHitTesting，这一层在那种判断里就被跳过。盖在主屏幕上的整屏层都要关
static inline void XRXNoHitTest(CALayer *layer) {
    if ([layer respondsToSelector:NSSelectorFromString(@"setAllowsHitTesting:")]) [layer setValue:@NO forKey:@"allowsHitTesting"];
}
