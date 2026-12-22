// 带推荐值的百分比滑块：右边是百分比，下面是推荐值的小刻度。拖到推荐值附近会吸过去，轻轻震一下
#pragma once
#import <UIKit/UIKit.h>

@interface XRXBestSlider : UIView
@property (nonatomic) double value;
@property (nonatomic, copy) void (^done)(double value);   // 松手后调用
- (instancetype)initWithMin:(double)min max:(double)max best:(double)best track:(UIImage *)track ink:(UIColor *)ink label:(NSString *)label;
- (double)settle:(double)raw;   // 吸附并取整到 1%
@end
