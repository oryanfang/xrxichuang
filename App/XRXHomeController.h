// 开屏：一面墙，窗外的光落在上面，和一句话。停两秒，淡开，露出底下的设置页；轻点可以早点进去
#import <UIKit/UIKit.h>

@interface XRXHomeController : UIViewController
- (void)coverController:(UIViewController *)parent;   // 盖在它上面，时间到了自己离开
@property (nonatomic, readonly) BOOL leaving;
#if XRX_DEBUG
@property (nonatomic, copy) NSString *pretend;   // 「midrain 18:20 after=2」：假装窗外是这样；带 hold 就一直停着，截图用
#endif
@end
