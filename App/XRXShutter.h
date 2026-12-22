// 一格窗上的窗板：沿着窗槽从右边推过来。落在板上的窗光留在原地，板从光里滑过去
#pragma once
#import <UIKit/UIKit.h>

@interface XRXShutter : UIView
@property (nonatomic) CGFloat closed;   // 0 全开，1 合上；写在动画块里就会滑过去
- (void)setClosed:(BOOL)closed animated:(BOOL)animated;
@end
