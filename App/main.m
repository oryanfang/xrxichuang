// 西窗 App 的入口：先盖一层开屏（XRXHomeController），底下是设置页（XRXSettingsController）。
// 偏好写进 com.xyrith.xrxichuang，发 Darwin 通知，SpringBoard 那边马上重读。
#import <UIKit/UIKit.h>
#import "XRXHomeController.h"
#import "XRXPreviewController.h"
#import "XRXSettingsController.h"

@interface XRXAppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

// 最外面一层：底下是设置页的导航，上面盖着开屏。开屏不能直接加进导航控制器，会被当成导航里的一页
@interface XRXStage : UIViewController
@property (nonatomic, strong) UINavigationController *nav;
@end
@implementation XRXStage
- (void)viewDidLoad {
    [super viewDidLoad];
    [self addChildViewController:self.nav];
    self.nav.view.frame = self.view.bounds;
    self.nav.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:self.nav.view];
    [self.nav didMoveToParentViewController:self];
}
// 开屏还在时，状态栏的深浅听它的：墙亮用深色字，墙暗用浅色字
- (UIViewController *)childViewControllerForStatusBarStyle {
    UIViewController *top = self.childViewControllers.lastObject;
    return [top isKindOfClass:XRXHomeController.class] && !((XRXHomeController *)top).leaving ? top : self.nav;
}
- (UIViewController *)childViewControllerForStatusBarHidden { return self.nav; }
- (UIViewController *)childViewControllerForHomeIndicatorAutoHidden { return self.nav; }
@end

@implementation XRXAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    XRXHomeController *home = [XRXHomeController new];
    XRXSettingsController *settings = [XRXSettingsController new];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:settings];
    XRXStage *stage = [XRXStage new];
    stage.nav = nav;
    self.window.rootViewController = stage;
#if !XRX_DEBUG
    [home coverController:stage];
    [self.window makeKeyAndVisible];
#else
    // 调试版：有 open-preview 文件就直接进预览页，内容是天况名（rain / midrain / heavyrain …），后面加 folder 会直接打开文件夹，加 21:30 这样的时间会把时间轴停在那一刻，加 dark 用深色图标，Mac 上用 SSH + uiopen 调预览用
    NSString *text = [NSString stringWithContentsOfFile:@"/var/mobile/Library/Caches/com.xyrith.xrxichuang.open-preview"
                                               encoding:NSUTF8StringEncoding error:nil];
    if ([text hasPrefix:@"home"]) home.pretend = [text substringFromIndex:4];   // 「home midrain 18:20 after=2 hold」：开屏假装窗外是这样，hold = 停着不走
    if (!text || home.pretend) [home coverController:stage];
    [self.window makeKeyAndVisible];
    if (home.pretend) return YES;
    if ([text hasPrefix:@"settings"]) settings.pretend = [text substringFromIndex:8];   // 「settings clear 22:46」：跳过开屏，设置页假装窗外是这样
    else if ([text hasPrefix:@"city"]) [settings performSelector:@selector(openCities) withObject:nil afterDelay:.6];   // 「city」：直接点开选择城市，截图用
    else if (text) {
        XRXPreviewController *preview = [XRXPreviewController new];
        // 「midrain folder」：天况名 + 可选的 folder（一进来就打开文件夹）
        NSArray<NSString *> *words = [text componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        XRXCondition c;
        if (words.count && XRXConditionParse(words[0], &c)) preview.initialCondition = c;
        preview.openFolderOnAppear = [words containsObject:@"folder"];
        preview.initialMinutes = -1;
        preview.initialDarkIcons = [words containsObject:@"dark"];
        for (NSString *w in words) if ([w hasPrefix:@"after="]) preview.initialAfter = [w substringFromIndex:6].intValue;   // 雨后第几档
        for (NSString *w in words) {   // 「21:30」这样的词：时间轴停在几点
            NSArray<NSString *> *hm = [w componentsSeparatedByString:@":"];
            if (hm.count == 2 && hm[0].length && hm[1].length) preview.initialMinutes = hm[0].integerValue * 60 + hm[1].integerValue;
        }
        [nav pushViewController:preview animated:NO];
    }
#endif
    return YES;
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(XRXAppDelegate.class));
    }
}
