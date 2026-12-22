// App 里共用的字和颜色：思源宋体；白天是暖纸色，夜里是暗墙加一点烛光
#pragma once
#import <UIKit/UIKit.h>
#import "XRXWallLight.h"

UIFont *XRXSerif(CGFloat size);
NSAttributedString *XRXSet(NSString *text, CGFloat size, CGFloat kern, CGFloat line);
UILabel *XRXLabel(NSString *text, CGFloat size, UIColor *color);
UIColor *XRXInk(BOOL night);     // 字
UIColor *XRXAmber(BOOL night);   // 点亮的东西

// 整页的底：渐变，上面淡淡留着开屏那面墙的光
@interface XRXPaperView : UIView
- (void)setNight:(BOOL)night dusk:(double)dusk look:(XRXWallLook)look;
@end
