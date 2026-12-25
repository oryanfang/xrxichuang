// 圣诞帽：画成一小张图，贴在图标左上角
#pragma once
#import <UIKit/UIKit.h>
#import "XRXChristmas.h"

UIImage *XRXHatImage(double side, double angle);   // side = 图标边长；图是正方形，正中是帽檐中点
void XRXHatApply(id owner, UIView *image, XRXHatPose pose);
void XRXHatRemove(id owner);
BOOL XRXHatAttached(id owner);
