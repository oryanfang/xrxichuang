// 预览页上的控件：上面一行（返回、说明、图标原版 / 深色），下面天气大类、这一类里的几种、一天的时间轴。只管样子，效果由预览页画
#import <UIKit/UIKit.h>

#define XRX_PREVIEW_PANEL_HEIGHT 130.0

// 一天从左到右，按太阳高度上色，标出日出和日落
@interface XRXDayLine : UIControl
@property (nonatomic) double minutes;   // 0～1439
@property (nonatomic) BOOL night;
// altitudes：从 0 点到 24 点等分的太阳高度（弧度）；rise / set 是当天第几分钟，< 0 = 没有
- (void)setAltitudes:(NSArray<NSNumber *> *)altitudes rise:(double)rise set:(double)set;
@end

@interface XRXPreviewPanel : UIView
// 每一类：@[ 名字, 第一种的序号, 几种, 点大类时先选第几种 ]；titles 是每一种的名字
- (instancetype)initWithKinds:(NSArray<NSArray *> *)kinds titles:(NSArray<NSString *> *)titles;
@property (nonatomic, readonly) UIView *header;   // 高 44，由预览页放在小窗上面
@property (nonatomic, readonly) XRXDayLine *day;
@property (nonatomic) NSInteger selected;
@property (nonatomic) BOOL darkIcons;
@property (nonatomic) BOOL night;
@property (nonatomic, copy) NSString *note;
@property (nonatomic, copy) void (^picked)(NSInteger index);
@property (nonatomic, copy) void (^timed)(void);
@property (nonatomic, copy) void (^styled)(BOOL dark);
@property (nonatomic, copy) void (^back)(void);
@end
