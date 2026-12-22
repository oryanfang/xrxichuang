// 设置页上那扇窗：六格，每格是一种效果的小画。关掉哪种，那一格就推上窗板
#pragma once
#import <UIKit/UIKit.h>

@interface XRXPaneWindow : UIView
@property (nonatomic) BOOL night;
@property (nonatomic, copy) void (^changed)(void);   // 点过一格、写完偏好以后
- (void)reload;   // 按偏好重新摆一遍，不带动画
@end
