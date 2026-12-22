// 开屏那面墙：窗外的光穿过窗格、窗台上的小东西和玻璃上的水珠，落在墙上。
// 光落下来的那一秒连续画，之后停住
#pragma once
#import <UIKit/UIKit.h>

typedef struct { float r, g, b; } XRXRGB;

typedef struct {
    double altitude;    // 光从多高照来，弧度；决定光斑斜不斜、落得多低
    double azimuth;     // 从正南起算、往西为正；上午和下午光从两边来
    double clarity;     // 1 = 影子清楚，0 = 散光，只剩一片模糊的亮
    double softness;    // 影子本来有多虚（模糊的档位，0 最清楚）
    double drops;       // 水珠影子 0～1
    XRXRGB light;       // 落在墙上的光
    XRXRGB top, bottom; // 没被照到的墙，上面和下面
    XRXRGB lamp;        // 屋里角落那点暖光；不要就给 0
} XRXWallLook;

// 光的颜色和清楚程度全由窗外决定
XRXWallLook XRXWallLookFor(double sunAltitude, double sunAzimuth, double moonAltitude, double moonAzimuth, double moonFraction,
                           double direction, double haze, int after, BOOL raining, BOOL lit);
// 墙的上半（有光的地方）和下半够不够亮，决定字用深色还是浅色
double XRXWallLuminance(XRXWallLook look, BOOL lower);

@interface XRXWallLight : UIView
@property (nonatomic) XRXWallLook look;
- (void)redraw;
- (void)arrive;   // 光慢慢落进来
@end
