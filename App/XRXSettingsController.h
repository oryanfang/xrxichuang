// 设置页：上面一扇窗管各种效果，下面几行管别的
#import <UIKit/UIKit.h>

@interface XRXSettingsController : UIViewController
#if XRX_DEBUG
@property (nonatomic, copy) NSString *pretend;   // 「clear 22:46」：假装窗外是这样，看夜里的配色用
#endif
@end
