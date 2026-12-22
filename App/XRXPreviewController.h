// 预览页：虚拟桌面上看各种天气的效果（见 XRXPreviewController.m）
#import <UIKit/UIKit.h>

#import "XRXCondition.h"

@interface XRXPreviewController : UIViewController
@property (nonatomic) BOOL night;    // 设置页正用着夜色
@property (nonatomic) double dusk;   // 和设置页同一张纸色
// 一进来选哪种天气；不设是中雨
@property (nonatomic) XRXCondition initialCondition;
// 调试用：一进来就打开文件夹
@property (nonatomic) BOOL openFolderOnAppear;
// 调试用：时间轴一进来停在几点（分钟）；< 0 = 默认下午三点
@property (nonatomic) NSInteger initialMinutes;
// 调试用：一进来就用深色图标
@property (nonatomic) BOOL initialDarkIcons;
@property (nonatomic) int initialAfter;   // 1～3：一进来就看雨后第几档；0 = 按 initialCondition
@end
