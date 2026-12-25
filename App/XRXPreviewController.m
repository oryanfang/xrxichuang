// 预览：一块「虚拟桌面」（壁纸 + 几排图标 + Dock）放在小窗里，底下选天气和时间；按住小窗，看没有效果的原桌面。
// 不碰真的桌面；效果的画法和桌面是同一份代码（Effects/），所以这里看到的就是桌面上的样子。
// 虚拟桌面按真手机的点数尺寸搭（雨丝长短、速度都是按点数调的），再整个缩小放进小窗。
// 图标用手机上装着的 App 的原版图标（运行时从各 App 安装包里读）。
// 只在这一页看得见、App 在前台时才跑；离开这一页或退到后台就全撤掉，不耗电。
#import "XRXPreviewController.h"
#import "XRXLang.h"
#import "XRXNow.h"
#import "XRXPreviewPanel.h"
#import "XRXOutside.h"
#import "XRXPaper.h"
#import "XRXRainCore.h"
#import "XRXDropCore.h"
#import "XRXSnowCore.h"
#import "XRXFogCore.h"
#import "XRXIconLightCore.h"
#import "XRXLayerUtil.h"
#import "XRXPrefs.h"
#import "XRXSunMoon.h"
#import "XRXCondition.h"
#import "XRXDebug.h"
#import <objc/message.h>
#import <roothide.h>
#import <objc/runtime.h>

@interface NSObject (XRXPreviewLS)
+ (id)applicationProxyForIdentifier:(NSString *)identifier;
- (NSString *)localizedName;
- (NSURL *)bundleURL;
- (instancetype)initWithURL:(NSURL *)url error:(NSError **)error;
- (id)imageWithName:(NSString *)name scaleFactor:(double)scale;
@end

// App 原版图标：直接从它自己的安装包里读，不走系统的图标接口——那条会被 SnowBoard 之类的主题换掉。
// 先找 CFBundleIconFiles 里列的 PNG（AppIcon60x60@3x.png 这种），没有再从它自己的 Assets.car 取；都没有返回 nil
static UIImage *XRXAppIcon(NSString *bundleID) {
    id proxy = [NSClassFromString(@"LSApplicationProxy") applicationProxyForIdentifier:bundleID];
    NSURL *url = [proxy respondsToSelector:@selector(bundleURL)] ? [proxy bundleURL] : nil;
    NSBundle *bundle = url ? [NSBundle bundleWithURL:url] : nil;
    if (!bundle) return nil;
    NSDictionary *primary = bundle.infoDictionary[@"CFBundleIcons"][@"CFBundlePrimaryIcon"];
    NSArray<NSString *> *files = [primary[@"CFBundleIconFiles"] isKindOfClass:NSArray.class] ? primary[@"CFBundleIconFiles"] : @[];
    UIImage *best = nil;
    for (NSString *name in files) {
        for (NSString *suffix in @[ @"@3x.png", @"@2x.png", @".png" ]) {
            NSString *path = [bundle pathForResource:[name stringByAppendingString:suffix] ofType:nil];
            UIImage *img = path ? [UIImage imageWithContentsOfFile:path] : nil;
            if (img && (!best || img.size.width * img.scale > best.size.width * best.scale)) best = img;
            if (img) break;
        }
    }
    if (best) return best;
    NSString *assetName = [primary[@"CFBundleIconName"] isKindOfClass:NSString.class] ? primary[@"CFBundleIconName"] : files.lastObject;
    if (!assetName) return nil;
    UITraitCollection *light = [UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleLight];
    // 图标集在 Assets.car 里按尺寸编成 AppIcon60x60 之类，有的 App 只认这种名字（Chrome）
    for (NSString *name in @[ assetName, [assetName stringByAppendingString:@"60x60"], [assetName stringByAppendingString:@"76x76"] ]) {
        UIImage *img = [UIImage imageNamed:name inBundle:bundle compatibleWithTraitCollection:light];
        if (img) return img;
    }
    // 最后一招：用 CoreUI 直接打开它的 Assets.car（UIImage imageNamed 不肯给图标集的，这里能拿到）
    NSURL *car = [bundle URLForResource:@"Assets" withExtension:@"car"];
    id catalog = car ? [[NSClassFromString(@"CUICatalog") alloc] initWithURL:car error:nil] : nil;
    // 图标集（「Icon Image」类型）要用专门的 iconImageWithName…desiredSize: 取，imageWithName 系列拿不到。
    // Icon Composer 做的分层图标（Chrome）也靠这个：Assets.car 里另有一张给老系统的 1024px 位图（assetutil --info 看到的）
    SEL iconSel = NSSelectorFromString(@"iconImageWithName:scaleFactor:deviceIdiom:deviceSubtype:displayGamut:layoutDirection:sizeClassHorizontal:sizeClassVertical:desiredSize:appearanceName:");
    if ([catalog respondsToSelector:iconSel]) {
        // 实测（Chrome）：desiredSize 1024、1x、phone、不指定外观 → CUINamedMultisizeImage 1024px
        id named = ((id (*)(id, SEL, id, double, long, unsigned long, long, long, long, long, CGSize, id))objc_msgSend)(
            catalog, iconSel, assetName, 1.0, 1 /* phone */, 0, 0, 0, 0, 0, CGSizeMake(1024, 1024), nil);
        CGImageRef cg = [named respondsToSelector:@selector(image)] ? ((CGImageRef (*)(id, SEL))objc_msgSend)(named, @selector(image)) : NULL;
        if (cg) return [UIImage imageWithCGImage:cg scale:CGImageGetWidth(cg) / 60.0 orientation:UIImageOrientationUp];
    }
    for (NSNumber *scale in @[ @3, @2 ]) {
        id named = [catalog respondsToSelector:@selector(imageWithName:scaleFactor:)] ? [catalog imageWithName:assetName scaleFactor:scale.doubleValue] : nil;
        CGImageRef cg = [named respondsToSelector:@selector(image)] ? ((CGImageRef (*)(id, SEL))objc_msgSend)(named, @selector(image)) : NULL;
        if (cg) return [UIImage imageWithCGImage:cg scale:scale.doubleValue orientation:UIImageOrientationUp];
    }
#if XRX_DEBUG
    NSArray *names = [catalog respondsToSelector:@selector(allImageNames)] ? [catalog performSelector:@selector(allImageNames)] : nil;
    NSPredicate *icony = [NSPredicate predicateWithFormat:@"SELF CONTAINS[c] 'icon'"];
    XRXDebugLog(@"[Preview] %@ 没找到原版图标（%@），catalog 里像图标的名字：%@", bundleID, assetName,
                [[names filteredArrayUsingPredicate:icony] componentsJoinedByString:@" "]);
#endif
    return nil;
}

// 从 App 的 Assets.car 里按外观取 1024px 图标：appearance 传 UIAppearanceDark（深色）、ISAppearanceTintable（着色），nil = 普通版。
// iconImageWithName…appearanceName: 在 iOS 17 上不认深色（实测深色一律取不到）；
// imagesWithName: 会列出同名的所有图（每张带 appearance），从里面挑外观对得上、最大的一张
// 用 id 交出去：图归资源对象所有，函数一返回资源对象可能就没了，裸指针会变成废的
static id XRXCatalogIcon(id catalog, NSString *assetName, NSString *appearance) {
    if (!appearance) {
        SEL sel = NSSelectorFromString(@"iconImageWithName:scaleFactor:deviceIdiom:deviceSubtype:displayGamut:layoutDirection:sizeClassHorizontal:sizeClassVertical:desiredSize:appearanceName:");
        if (![catalog respondsToSelector:sel]) return nil;
        __attribute__((objc_precise_lifetime)) id named = ((id (*)(id, SEL, id, double, long, unsigned long, long, long, long, long, CGSize, id))objc_msgSend)(
            catalog, sel, assetName, 1.0, 1 /* phone */, 0, 0, 0, 0, 0, CGSizeMake(1024, 1024), nil);
        return [named respondsToSelector:@selector(image)] ? (__bridge id)((CGImageRef (*)(id, SEL))objc_msgSend)(named, @selector(image)) : nil;
    }
    SEL all = NSSelectorFromString(@"imagesWithName:");
    if (![catalog respondsToSelector:all]) return nil;
    id best = nil;
    for (id named in ((NSArray *(*)(id, SEL, id))objc_msgSend)(catalog, all, assetName)) {
        if (![named respondsToSelector:NSSelectorFromString(@"appearance")] || ![named respondsToSelector:@selector(image)]) continue;
        if (![[named valueForKey:@"appearance"] isEqual:appearance]) continue;
        CGImageRef cg = ((CGImageRef (*)(id, SEL))objc_msgSend)(named, @selector(image));
        if (cg && (!best || CGImageGetWidth(cg) > CGImageGetWidth((__bridge CGImageRef)best))) best = (__bridge id)cg;
    }
    return best;
}

// 两张图缩到 16×16 比像素，判断是不是同一张
static BOOL XRXSameImage(CGImageRef a, CGImageRef b) {
    if (a == b) return YES;
    if (!a || !b) return NO;
    uint8_t pa[16 * 16 * 4], pb[16 * 16 * 4];
    CGImageRef imgs[2] = { a, b };
    uint8_t *bufs[2] = { pa, pb };
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    for (int i = 0; i < 2; i++) {
        memset(bufs[i], 0, sizeof pa);
        CGContextRef ctx = CGBitmapContextCreate(bufs[i], 16, 16, 8, 64, space, kCGImageAlphaPremultipliedLast);
        CGContextDrawImage(ctx, CGRectMake(0, 0, 16, 16), imgs[i]);
        CGContextRelease(ctx);
    }
    CGColorSpaceRelease(space);
    int diff = 0;
    for (size_t i = 0; i < sizeof pa; i++) diff += abs((int)pa[i] - (int)pb[i]);
    return diff < 16 * 16 * 4;   // 平均每个通道差不到 1
}

static id XRXIconCatalog(NSString *bundleID, NSString **assetName) {
    id proxy = [NSClassFromString(@"LSApplicationProxy") applicationProxyForIdentifier:bundleID];
    NSURL *url = [proxy respondsToSelector:@selector(bundleURL)] ? [proxy bundleURL] : nil;
    NSBundle *bundle = url ? [NSBundle bundleWithURL:url] : nil;
    NSDictionary *primary = bundle.infoDictionary[@"CFBundleIcons"][@"CFBundlePrimaryIcon"];
    NSString *name = [primary[@"CFBundleIconName"] isKindOfClass:NSString.class] ? primary[@"CFBundleIconName"] : nil;
    NSURL *car = name ? [bundle URLForResource:@"Assets" withExtension:@"car"] : nil;
    if (!car) return nil;
    *assetName = name;
    return [[NSClassFromString(@"CUICatalog") alloc] initWithURL:car error:nil];
}

// 深色版图标（iOS 18 那种黑底的，很多 App 已经打进包里）；没有返回 nil
static UIImage *XRXAppIconDark(NSString *bundleID) {
    NSString *assetName = nil;
    id catalog = XRXIconCatalog(bundleID, &assetName);
    // 下面用的是裸指针，这两张图要留到函数结束
    __attribute__((objc_precise_lifetime)) id darkImage = XRXCatalogIcon(catalog, assetName, @"UIAppearanceDark");
    __attribute__((objc_precise_lifetime)) id plain = XRXCatalogIcon(catalog, assetName, nil);
    CGImageRef dark = (__bridge CGImageRef)darkImage;
    if (!dark || XRXSameImage(dark, (__bridge CGImageRef)plain)) return nil;
    // 重新画成标准 RGBA：有的深色图（ChatGPT、GitHub，纯黑白）CoreUI 交出来是 16 位灰度，直接显示成一条条竖纹。
    // 深色图标很多是透明底（QQ、WhatsApp、支付宝），iOS 18 由系统在底下垫一层深色渐变；这里也先铺一层
    size_t w = CGImageGetWidth(dark), h = CGImageGetHeight(dark);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, 0, space, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!ctx) return nil;
    CGFloat colors[] = { 0.20, 0.20, 0.21, 1,   0.07, 0.07, 0.08, 1 };   // 上浅下深
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGGradientRef gradient = CGGradientCreateWithColorComponents(rgb, colors, NULL, 2);
    CGColorSpaceRelease(rgb);
    CGContextDrawLinearGradient(ctx, gradient, CGPointMake(0, h), CGPointMake(0, 0), 0);   // 位图坐标 y 向上
    CGGradientRelease(gradient);
    CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), dark);
    CGImageRef flat = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    UIImage *img = [UIImage imageWithCGImage:flat scale:w / 60.0 orientation:UIImageOrientationUp];
    CGImageRelease(flat);
    return img;
}

// SnowBoard 主题里的图标：系统 App 等没有深色版，深色模式下用主题里的。
// 按 SnowBoard 设置的 ActiveMenuItems 顺序找（排前面的优先），IconOverrides 里单独指定的以它为准
//（指定成「Original-…」= 用原版，不用主题）。路径是越狱根下的，用 jbroot() 转成真实路径
static UIImage *XRXThemeIcon(NSString *bundleID) {
    static NSDictionary *prefs;
    if (!prefs) {
        prefs = [NSDictionary dictionaryWithContentsOfFile:jbroot(@"/var/mobile/Library/Preferences/com.spark.snowboardprefs.plist")]
             ?: [NSDictionary dictionaryWithContentsOfFile:@"/var/mobile/Library/Preferences/com.spark.snowboardprefs.plist"] ?: @{};
    }
    id override = [prefs[@"IconOverrides"] isKindOfClass:NSDictionary.class] ? prefs[@"IconOverrides"][bundleID] : nil;
    if ([override isKindOfClass:NSString.class]) {
        if ([override hasPrefix:@"Original-"]) return nil;
        UIImage *img = [UIImage imageWithContentsOfFile:jbroot((NSString *)override)];
        if (img) return img;
    }
    NSArray *themes = [prefs[@"ActiveMenuItems"] isKindOfClass:NSArray.class] ? prefs[@"ActiveMenuItems"] : @[];
    for (NSString *theme in themes) {
        if (![theme isKindOfClass:NSString.class]) continue;
        NSString *dir = [jbroot(theme) stringByAppendingPathComponent:@"IconBundles"];
        for (NSString *suffix in @[ @"-large.png", @"@3x.png", @".png" ]) {
            UIImage *img = [UIImage imageWithContentsOfFile:[dir stringByAppendingPathComponent:[bundleID stringByAppendingString:suffix]]];
            if (img) return img;
        }
    }
    return nil;
}

// 日历是动态图标：主题里只有底图，星期和日期由系统 / SnowBoard 运行时画上去。这里照 iOS 深色日历画：上面红色星期、下面白色大号日期
static UIImage *XRXCalendarFace(UIImage *base) {
    CGSize size = base.size;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = base.scale;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [base drawInRect:(CGRect){CGPointZero, size}];
        NSDateFormatter *weekday = [NSDateFormatter new];
        weekday.locale = [NSLocale localeWithLocaleIdentifier:@"zh_CN"];
        weekday.dateFormat = @"EEE";   // 周三
        NSString *day = [NSString stringWithFormat:@"%ld", (long)[NSCalendar.currentCalendar component:NSCalendarUnitDay fromDate:NSDate.date]];
        CGFloat u = size.width / 60.0;
        NSMutableParagraphStyle *center = [NSMutableParagraphStyle new];
        center.alignment = NSTextAlignmentCenter;
        [[weekday stringFromDate:NSDate.date] drawInRect:CGRectMake(0, 6.5 * u, size.width, 12 * u) withAttributes:@{
            NSFontAttributeName: [UIFont systemFontOfSize:10 * u weight:UIFontWeightSemibold],
            NSForegroundColorAttributeName: [UIColor colorWithRed:1 green:0.27 blue:0.23 alpha:1], NSParagraphStyleAttributeName: center }];
        [day drawInRect:CGRectMake(0, 15 * u, size.width, 38 * u) withAttributes:@{
            NSFontAttributeName: [UIFont systemFontOfSize:32 * u weight:UIFontWeightLight],
            NSForegroundColorAttributeName: UIColor.whiteColor, NSParagraphStyleAttributeName: center }];
    }];
}

// 预览用的图标：dark = YES 时先找深色版，再找主题图标，都没有就用原版。按 App 和外观缓存，来回切不重读
static UIImage *XRXPreviewIcon(NSString *bundleID, BOOL dark) {
    static NSCache *cache;
    if (!cache) cache = [NSCache new];
    NSString *key = [bundleID stringByAppendingString:dark ? @"#dark" : @"#any"];   // 日历按天变，但预览页开着跨不了几天，不管
    id hit = [cache objectForKey:key];
    if (hit) return hit == NSNull.null ? nil : hit;
    // 深色：App 自带的深色版 → 主题里的图标 → 原版
    // 微信自带的深色版还是亮绿底，深色桌面上优先用主题图标
    static NSSet *preferTheme;
    if (!preferTheme) preferTheme = [NSSet setWithObjects:@"com.tencent.xin", nil];
    UIImage *img = dark && [preferTheme containsObject:bundleID] ? XRXThemeIcon(bundleID) : nil;
    if (dark && !img) img = XRXAppIconDark(bundleID);
    if (dark && !img) {
        img = XRXThemeIcon(bundleID);
        if (img && [bundleID isEqualToString:@"com.apple.mobilecal"]) img = XRXCalendarFace(img);
        XRXDebugLog(@"[Preview] %@ 没有深色版，%@", bundleID, img ? @"用主题图标" : @"主题里也没有，用原版");
    }
    if (!img) img = XRXAppIcon(bundleID);
    [cache setObject:img ?: NSNull.null forKey:key];
    return img;
}

static NSString *XRXAppName(NSString *bundleID) {
    id proxy = [NSClassFromString(@"LSApplicationProxy") applicationProxyForIdentifier:bundleID];
    NSString *name = [proxy respondsToSelector:@selector(localizedName)] ? [proxy localizedName] : nil;
    return name.length ? name : bundleID.pathExtension;
}

static const CGFloat kIconSize = 64;      // 15 Pro Max 桌面图标（SpringBoard 里量到的）
static const CGFloat kDockHeight = 96;
static const CGFloat kDockInset = 12;
static const CGFloat kDockRadius = 32;

// 天气分成几个大类，一类里再分几种。同一类必须挨在一起，次序和 kPreviewKinds 对得上
// after 不为 0 的是雨后第几档（condition 只管光影，按阴天）
typedef struct { XRXCondition condition; int after; __unsafe_unretained NSString *title, *note; } XRXPreviewItem;
static const XRXPreviewItem kPreviewItems[] = {
    { XRXConditionClear,        0, @"晴",   @"影子清楚，迎光一侧有暖色亮边" },
    { XRXConditionPartlyCloudy, 0, @"多云", @"影子更散更淡，亮边偏冷" },
    { XRXConditionCloudy,       0, @"阴",   @"没有直射光，只剩一圈淡淡的暗边" },
    // 雨按 Effects/XRXRainCore.m 里各档真实的参数写：只有中雨有水花
    { XRXConditionLightRain,    0, @"小雨", @"稀疏的细雨丝，留心才看得到" },
    { XRXConditionModerateRain, 0, @"中雨", @"雨更密更急，在 Dock 上溅起水花" },
    { XRXConditionHeavyRain,    0, @"大雨", @"像隔着一扇被雨打湿的窗" },
    { XRXConditionCloudy,       1, @"小雨后", @"细小的水珠铺一层，偶尔落一颗新的" },
    { XRXConditionCloudy,       2, @"中雨后", @"大珠走走停停往下滑，手指能擦掉" },
    { XRXConditionCloudy,       3, @"大雨后", @"窗上的水气慢慢退，挂着大颗的水珠" },
    { XRXConditionLightSnow,    0, @"小雪", @"雪在图标后面慢慢飘" },
    { XRXConditionSnow,         0, @"中雪", @"图标上会慢慢积雪" },
    { XRXConditionHeavySnow,    0, @"大雪", @"又密又急，积得更快更厚" },
    { XRXConditionFog,          0, @"雾",   @"越高越看不清，慢慢起落" },
};
#define XRX_PREVIEW_ITEMS ((int)(sizeof(kPreviewItems) / sizeof(kPreviewItems[0])))
// usual：点大类时先给哪一种
static const struct { __unsafe_unretained NSString *title; int count, usual; } kPreviewKinds[] = {
    { @"晴", 1, 0 }, { @"云", 2, 0 }, { @"雨", 3, 1 }, { @"雨后", 3, 1 }, { @"雪", 3, 1 }, { @"雾", 1, 0 },
};

@interface XRXPreviewController () <UIGestureRecognizerDelegate>
@property (nonatomic, strong) UIView *frameView, *shadowView;   // 小窗：圆角、裁边；影子单独一层，不被裁掉
@property (nonatomic, strong) UIView *homeView;      // 虚拟桌面，真手机大小，整个缩小
@property (nonatomic, strong) UIView *iconContent;   // 图标和 Dock（雨插在它下面）
@property (nonatomic, strong) UIView *dock;
@property (nonatomic, strong) NSMutableArray<UIView *> *lightViews;   // 每个桌面图标上挂影子、亮边的那层
@property (nonatomic, strong) NSHashTable<UIImageView *> *tiles;   // 所有图标图片（含文件夹里的），切原版 / 深色时一起换
@property (nonatomic) BOOL darkIcons;
@property (nonatomic, weak) UIVisualEffectView *folderBackground;   // 桌面上文件夹图标的毛玻璃底，深色模式换深色
@property (nonatomic, strong) NSMutableArray<UIView *> *panelLights;   // 打开的文件夹里图标的影子、亮边，关上就丢
@property (nonatomic, weak) UIView *folderIcon;          // 桌面上的文件夹图标
@property (nonatomic, strong) UIView *folderOverlay;     // 打开的文件夹；nil = 关着
@property (nonatomic, strong) UIView *folderPanel;
@property (nonatomic, weak) UIView *folderSource;
@property (nonatomic, strong) UIVisualEffectView *folderDim;
@property (nonatomic, strong) UILabel *folderTitle;
@property (nonatomic, strong) XRXPreviewPanel *panel;
@property (nonatomic) BOOL comparing;                  // 正按着小窗，看原桌面
@property (nonatomic) BOOL tipping;                    // 说明那行正写着「按住桌面对比」
@property (nonatomic, weak) id<UIGestureRecognizerDelegate> popDelegate;   // 导航控制器原来的侧滑返回代理，走的时候还回去
@property (nonatomic) int selected;                    // kPreviewItems 里的第几个
@property (nonatomic, strong) CALayer *dimLayer;       // 夜里整屏调暗，和桌面同一套算法
@property (nonatomic) BOOL onScreen;
@end

@implementation XRXPreviewController

- (instancetype)initWithNibName:(NSString *)nibName bundle:(NSBundle *)bundle {
    if ((self = [super initWithNibName:nibName bundle:bundle])) {
        _initialMinutes = -1;
        _initialCondition = XRXConditionModerateRain;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = XRXT(@"预览");
    self.darkIcons = self.initialDarkIcons;
    self.overrideUserInterfaceStyle = self.night ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    XRXPaperView *paper = [[XRXPaperView alloc] initWithFrame:self.view.bounds];
    paper.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [paper setNight:self.night dusk:self.dusk look:XRXLookOutside(nil).look];
    [self.view addSubview:paper];

    CGSize screen = UIScreen.mainScreen.bounds.size;
    self.shadowView = [UIView new];
    self.shadowView.layer.shadowColor = [UIColor colorWithRed:.22 green:.15 blue:.08 alpha:1].CGColor;
    self.shadowView.layer.shadowOpacity = self.night ? .5 : .28;
    self.shadowView.layer.shadowRadius = 16;
    self.shadowView.layer.shadowOffset = CGSizeMake(0, 9);
    [self.view addSubview:self.shadowView];
    self.frameView = [UIView new];
    self.frameView.clipsToBounds = YES;
    self.frameView.backgroundColor = UIColor.blackColor;
    self.frameView.layer.cornerCurve = kCACornerCurveContinuous;
    [self.view addSubview:self.frameView];
    self.homeView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, screen.width, screen.height)];
    self.homeView.clipsToBounds = YES;
    [self.frameView addSubview:self.homeView];

    UIImageView *wallpaper = [[UIImageView alloc] initWithFrame:self.homeView.bounds];
    wallpaper.image = [UIImage imageNamed:@"PreviewWallpaper.jpg"];
    wallpaper.contentMode = UIViewContentModeScaleAspectFill;
    [self.homeView addSubview:wallpaper];

    self.iconContent = [[UIView alloc] initWithFrame:self.homeView.bounds];
    [self.homeView addSubview:self.iconContent];
    // 大雨时手指在桌面上划，和桌面一样擦掉水气；不挡点文件夹
    UIPanGestureRecognizer *wipe = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(fingerWipe:)];
    wipe.cancelsTouchesInView = NO;
    [self.homeView addGestureRecognizer:wipe];
    if (self.navigationController.interactivePopGestureRecognizer) [wipe requireGestureRecognizerToFail:self.navigationController.interactivePopGestureRecognizer];
    UILongPressGestureRecognizer *hold = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(hold:)];
    hold.minimumPressDuration = .3;
    hold.delegate = self;
    [self.homeView addGestureRecognizer:hold];
    [self buildIcons];

    for (int i = 0; i < XRX_PREVIEW_ITEMS; i++) if (self.initialAfter ? kPreviewItems[i].after == self.initialAfter : !kPreviewItems[i].after && kPreviewItems[i].condition == self.initialCondition) self.selected = i;
    NSMutableArray *titles = [NSMutableArray array], *kinds = [NSMutableArray array];
    for (int i = 0; i < XRX_PREVIEW_ITEMS; i++) [titles addObject:kPreviewItems[i].title];
    int first = 0;
    for (size_t k = 0; k < sizeof(kPreviewKinds) / sizeof(kPreviewKinds[0]); k++) {
        [kinds addObject:@[ kPreviewKinds[k].title, @(first), @(kPreviewKinds[k].count), @(kPreviewKinds[k].usual) ]];
        first += kPreviewKinds[k].count;
    }
    NSAssert(first == XRX_PREVIEW_ITEMS, @"大类和种数对不上");
    XRXPreviewPanel *panel = [[XRXPreviewPanel alloc] initWithKinds:kinds titles:titles];
    panel.selected = self.selected;
    panel.darkIcons = self.darkIcons;
    panel.night = self.night;
    panel.day.minutes = self.initialMinutes >= 0 ? self.initialMinutes : 15 * 60;   // 默认下午三点
    __weak typeof(self) weak = self;
    panel.picked = ^(NSInteger i) { weak.tipping = NO; weak.selected = (int)i; [weak apply:YES]; };
    panel.timed = ^{ weak.tipping = NO; [weak applyLight:[weak selectedCondition] animated:NO]; };
    panel.styled = ^(BOOL dark) { [weak useDarkIcons:dark]; };
    panel.back = ^{
        typeof(self) me = weak;
        [me.navigationController popViewControllerAnimated:YES];
    };
    [self.view addSubview:panel];
    [self.view addSubview:panel.header];
    self.panel = panel;
    [self drawDay];

    self.dimLayer = [CALayer layer];
    self.dimLayer.backgroundColor = UIColor.blackColor.CGColor;
    self.dimLayer.opacity = 0;
    self.dimLayer.zPosition = 9999;
    XRXNoHitTest(self.dimLayer);   // 盖过雨（水花 9996），在打开的文件夹（10000）下面
    self.dimLayer.frame = self.homeView.bounds;
    [self.homeView.layer addSublayer:self.dimLayer];

    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh)
                                               name:UIApplicationDidBecomeActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh)
                                               name:UIApplicationDidEnterBackgroundNotification object:nil];
}

// 虚拟桌面上的图标：用手机上装着的 App 的原版图标（运行时从它的安装包里读，不打进我们的安装包）；没装的画一个灰方块，
// 见 XRXPreviewApp：没装的用系统自带的 App 补上。四排：系统、国内、国际、工具
static NSString *const kHomeApps[] = {
    @"com.apple.mobileslideshow", @"com.apple.camera", @"com.apple.mobilecal", @"com.apple.mobiletimer",
    @"com.tencent.mqq", @"com.tencent.xin", @"com.alipay.iphoneclient", @"com.ss.iphone.ugc.Aweme",
    @"net.whatsapp.WhatsApp", @"com.burbn.instagram", @"com.google.ios.youtube", @"folder:Google",
    @"com.openai.chat", @"com.anthropic.claude", @"com.github.stormbreaker.prod", @"org.coolstar.SileoStore",
};
// 文件夹：可以点开
static NSString *const kFolderApps[] = {
    @"com.google.chrome.ios", @"com.google.gemini", @"com.google.Gmail", @"com.google.GoogleMobile",
};
static NSString *const kDockApps[] = {
    @"com.apple.mobilephone", @"com.apple.mobilesafari", @"com.apple.MobileSMS", @"com.apple.Music",
};

// 上面有哪个没装，就按顺序拿一个系统自带的补上，不留灰方块
static NSString *const kSpareApps[] = {
    @"com.apple.Preferences", @"com.apple.AppStore", @"com.apple.Maps", @"com.apple.weather", @"com.apple.mobilenotes", @"com.apple.reminders",
    @"com.apple.calculator", @"com.apple.DocumentsApp", @"com.apple.Health", @"com.apple.Passbook", @"com.apple.podcasts", @"com.apple.tv",
    @"com.apple.compass", @"com.apple.VoiceMemos", @"com.apple.shortcuts", @"com.apple.stocks", @"com.apple.iBooks", @"com.apple.mobilemail",
    @"com.apple.Home", @"com.apple.facetime", @"com.apple.measure", @"com.apple.Fitness",
};

static BOOL XRXInstalled(NSString *bundleID) {
    id proxy = [NSClassFromString(@"LSApplicationProxy") applicationProxyForIdentifier:bundleID];
    return [proxy respondsToSelector:@selector(bundleURL)] && [proxy bundleURL] != nil;
}

// 桌面、文件夹、Dock 各放哪些 App：只算一次，前后切换不会换位置
static NSArray<NSString *> *gHomeApps, *gFolderApps, *gDockApps;
static NSString *gFolderTitle;
static void XRXChooseApps(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableArray *spare = [NSMutableArray array], *home = [NSMutableArray array], *folder = [NSMutableArray array], *dock = [NSMutableArray array];
        for (size_t i = 0; i < sizeof(kSpareApps) / sizeof(kSpareApps[0]); i++) if (XRXInstalled(kSpareApps[i])) [spare addObject:kSpareApps[i]];
        NSString *(^pick)(NSString *) = ^NSString *(NSString *want) {
            if (!spare.count || [want hasPrefix:@"folder:"] || XRXInstalled(want)) return want;
            NSString *other = spare.firstObject;
            [spare removeObjectAtIndex:0];
            return other;
        };
        for (size_t i = 0; i < sizeof(kDockApps) / sizeof(kDockApps[0]); i++) [dock addObject:pick(kDockApps[i])];
        for (size_t i = 0; i < sizeof(kHomeApps) / sizeof(kHomeApps[0]); i++) [home addObject:pick(kHomeApps[i])];
        // 文件夹里只放装了的；一个都没装就换成四个系统自带的，名字也换掉
        size_t count = sizeof(kFolderApps) / sizeof(kFolderApps[0]);
        for (size_t i = 0; i < count; i++) if (XRXInstalled(kFolderApps[i])) [folder addObject:kFolderApps[i]];
        if (!folder.count) {
            if (spare.count) gFolderTitle = XRXT(@"工具");
            for (size_t i = 0; i < count; i++) [folder addObject:pick(kFolderApps[i])];
        }
        gHomeApps = home; gFolderApps = folder; gDockApps = dock;
    });
}

- (void)buildIcons {
    XRXChooseApps();
    self.lightViews = [NSMutableArray array];
    if (!self.tiles) self.tiles = [NSHashTable weakObjectsHashTable];
    CGFloat W = self.homeView.bounds.size.width, H = self.homeView.bounds.size.height;
    CGFloat side = 27, top = 72, rowPitch = 104;
    CGFloat gap = (W - 2 * side - 4 * kIconSize) / 3;
    size_t count = gHomeApps.count;
    for (size_t n = 0; n < count; n++) {
        CGRect r = CGRectMake(side + (n % 4) * (kIconSize + gap), top + (n / 4) * rowPitch, kIconSize, kIconSize);
        if ([gHomeApps[n] hasPrefix:@"folder:"]) [self.iconContent addSubview:[self folderWithFrame:r title:gFolderTitle ?: [gHomeApps[n] substringFromIndex:7]]];
        else [self.iconContent addSubview:[self iconWithFrame:r bundleID:gHomeApps[n] label:YES]];
    }

    CGRect dockRect = CGRectMake(kDockInset, H - kDockInset - kDockHeight, W - 2 * kDockInset, kDockHeight);
    UIVisualEffectView *dock = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialLight]];
    dock.frame = dockRect;
    dock.layer.cornerRadius = kDockRadius;
    dock.layer.cornerCurve = kCACornerCurveContinuous;
    dock.clipsToBounds = YES;
    [self.iconContent addSubview:dock];
    self.dock = dock;
    CGFloat dockGap = (dockRect.size.width - 4 * kIconSize) / 5;
    for (int i = 0; i < 4; i++) {
        CGRect r = CGRectMake(dockRect.origin.x + dockGap + i * (kIconSize + dockGap), CGRectGetMidY(dockRect) - kIconSize / 2, kIconSize, kIconSize);
        [self.iconContent addSubview:[self iconWithFrame:r bundleID:gDockApps[i] label:NO]];
    }
}

- (UIView *)iconWithFrame:(CGRect)frame bundleID:(NSString *)bundleID label:(BOOL)withLabel {
    UIView *icon = [[UIView alloc] initWithFrame:frame];
    [icon addSubview:[self tileWithFrame:icon.bounds bundleID:bundleID]];
    [self addLightTo:icon];
    if (withLabel) [self addLabel:XRXAppName(bundleID) under:icon];
    return icon;
}

- (void)addLabel:(NSString *)text under:(UIView *)icon {
    CGSize size = icon.bounds.size;
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(-14, size.height + 5, size.width + 28, 15)];
    label.text = text;
    label.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    label.textColor = UIColor.whiteColor;
    label.textAlignment = NSTextAlignmentCenter;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    label.layer.shadowColor = UIColor.blackColor.CGColor;
    label.layer.shadowOpacity = 0.35;
    label.layer.shadowRadius = 2;
    label.layer.shadowOffset = CGSizeMake(0, 0.5);
    [icon addSubview:label];
}

// 影子和亮边挂在图标上面一层透明、不裁边的视图里（图标图片本身裁了圆角，影子露不出来）；
// 影子的遮罩挖空了图标那块，所以放在上面也不会盖住图标
- (void)addLightTo:(UIView *)icon {
    [self addLightTo:icon into:self.lightViews];
}

- (void)addLightTo:(UIView *)icon into:(NSMutableArray<UIView *> *)list {
    UIView *light = [[UIView alloc] initWithFrame:icon.bounds];
    light.userInteractionEnabled = NO;
    [icon addSubview:light];
    [list addObject:light];
}

// 一个小图标（文件夹缩略图和文件夹里都用）：原版图标，拿不到就灰方块
- (UIImageView *)tileWithFrame:(CGRect)frame bundleID:(NSString *)bundleID {
    UIImageView *tile = [[UIImageView alloc] initWithFrame:frame];
    tile.layer.cornerRadius = frame.size.width * 0.225;
    tile.layer.cornerCurve = kCACornerCurveContinuous;
    tile.clipsToBounds = YES;
    UIImage *art = XRXPreviewIcon(bundleID, self.darkIcons);
    tile.accessibilityIdentifier = bundleID;
    [self.tiles addObject:tile];
    if (art) tile.image = art;
    else tile.backgroundColor = [UIColor colorWithWhite:0.55 alpha:0.6];
    return tile;
}

#pragma mark - 文件夹

// 桌面上的文件夹：毛玻璃底 + 3×3 的小图标，点了打开
- (UIView *)folderWithFrame:(CGRect)frame title:(NSString *)title {
    UIView *folder = [[UIView alloc] initWithFrame:frame];
    UIVisualEffectView *bg = [[UIVisualEffectView alloc] initWithEffect:[self folderMaterial]];
    self.folderBackground = bg;
    bg.frame = folder.bounds;
    bg.layer.cornerRadius = frame.size.width * 0.225;
    bg.layer.cornerCurve = kCACornerCurveContinuous;
    bg.clipsToBounds = YES;
    [folder addSubview:bg];
    CGFloat inset = 8, gap = 4, mini = (frame.size.width - 2 * inset - 2 * gap) / 3;
    for (size_t i = 0; i < gFolderApps.count && i < 9; i++) {
        CGRect r = CGRectMake(inset + (i % 3) * (mini + gap), inset + (i / 3) * (mini + gap), mini, mini);
        [folder addSubview:[self tileWithFrame:r bundleID:gFolderApps[i]]];
    }
    [self addLightTo:folder];
    [self addLabel:title under:folder];
    folder.accessibilityLabel = title;
    self.folderIcon = folder;
    [folder addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(openFolder:)]];
    return folder;
}

// 打开：背景虚化，一块毛玻璃面板从文件夹图标的位置放大出来，上面是标题；点面板外面关上
- (void)fingerWipe:(UIPanGestureRecognizer *)pan {
    if (!XRXPrefBool(kXRXFingerWipe, YES)) return;
    CGPoint p = [pan locationInView:self.homeView];
    switch (pan.state) {
        case UIGestureRecognizerStateBegan: {
            CGPoint moved = [pan translationInView:self.homeView];
            XRXRainCoreFingerWipe(CGPointMake(p.x - moved.x, p.y - moved.y), 0);
            XRXRainCoreFingerWipe(p, 1);
            XRXDropEngineGet()->wipe(CGPointMake(p.x - moved.x, p.y - moved.y), 0);
            XRXDropEngineGet()->wipe(p, 1);
            break;
        }
        case UIGestureRecognizerStateChanged: XRXRainCoreFingerWipe(p, 1); XRXDropEngineGet()->wipe(p, 1); break;
        case UIGestureRecognizerStateEnded:
        case UIGestureRecognizerStateCancelled:
        case UIGestureRecognizerStateFailed: XRXRainCoreFingerWipe(p, 2); XRXDropEngineGet()->wipe(p, 2); break;
        default: break;
    }
}

- (void)openFolder:(UITapGestureRecognizer *)tap {
    [self openFolderFrom:tap.view];
}

- (void)openFolderFrom:(UIView *)source {
    if (self.folderOverlay || !source) return;
    CGFloat W = self.homeView.bounds.size.width, H = self.homeView.bounds.size.height;

    UIView *overlay = [[UIView alloc] initWithFrame:self.homeView.bounds];
    overlay.layer.zPosition = 10000;   // 盖过雨的水花层（9996）
    UIVisualEffectView *dim = [[UIVisualEffectView alloc] initWithEffect:nil];
    dim.frame = overlay.bounds;
    [overlay addSubview:dim];

    CGFloat pad = 26, gapX = 30, rowH = 64 + 34;
    CGFloat panelW = 3 * kIconSize + 2 * gapX + 2 * pad;
    UIVisualEffectView *panel = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:self.darkIcons ? UIBlurEffectStyleSystemThinMaterialDark : UIBlurEffectStyleSystemThinMaterialLight]];
    self.panelLights = [NSMutableArray array];
    panel.frame = CGRectMake((W - panelW) / 2, H * 0.45 - panelW / 2, panelW, panelW);
    panel.layer.cornerRadius = 38;
    panel.layer.cornerCurve = kCACornerCurveContinuous;
    panel.clipsToBounds = YES;
    for (size_t i = 0; i < gFolderApps.count; i++) {
        CGRect r = CGRectMake(pad + (i % 3) * (kIconSize + gapX), pad + (i / 3) * rowH, kIconSize, kIconSize);
        UIView *icon = [[UIView alloc] initWithFrame:r];
        [icon addSubview:[self tileWithFrame:icon.bounds bundleID:gFolderApps[i]]];
        [self addLightTo:icon into:self.panelLights];   // 和桌面一样：文件夹里的图标只有影子，没有亮边
        [self addLabel:XRXAppName(gFolderApps[i]) under:icon];
        [panel.contentView addSubview:icon];
    }
    [overlay addSubview:panel];
    [self applyLight:[self selectedCondition] animated:NO];

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(pad, CGRectGetMinY(panel.frame) - 64, W - 2 * pad, 44)];
    title.text = source.accessibilityLabel;
    title.font = [UIFont systemFontOfSize:34 weight:UIFontWeightSemibold];
    title.textColor = UIColor.whiteColor;
    title.textAlignment = NSTextAlignmentCenter;
    title.alpha = 0;
    [overlay addSubview:title];

    [overlay addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapOverlay:)]];
    [self.homeView addSubview:overlay];
    self.folderOverlay = overlay;
    self.folderPanel = panel;
    self.folderSource = source;
    self.folderDim = dim;
    self.folderTitle = title;

    panel.transform = [self transformFrom:panel.frame to:source.frame];
    panel.alpha = 0.6;
    [UIView animateWithDuration:0.45 delay:0 usingSpringWithDamping:0.86 initialSpringVelocity:0 options:0 animations:^{
        panel.transform = CGAffineTransformIdentity;
        panel.alpha = 1;
        dim.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleDark];
        title.alpha = 1;
    } completion:nil];
}

// 把 from 变到 to 的位置和大小（按宽度等比缩放）
- (CGAffineTransform)transformFrom:(CGRect)from to:(CGRect)to {
    CGFloat k = to.size.width / from.size.width;
    CGAffineTransform t = CGAffineTransformMakeTranslation(CGRectGetMidX(to) - CGRectGetMidX(from), CGRectGetMidY(to) - CGRectGetMidY(from));
    return CGAffineTransformScale(t, k, k);
}

- (void)tapOverlay:(UITapGestureRecognizer *)tap {
    if (CGRectContainsPoint(self.folderPanel.frame, [tap locationInView:self.folderOverlay])) return;
    [self closeFolder:YES];
}

- (void)closeFolder:(BOOL)animated {
    UIView *overlay = self.folderOverlay;
    if (!overlay) return;
    self.folderOverlay = nil;
    self.panelLights = nil;
    UIView *panel = self.folderPanel, *source = self.folderSource;
    UIVisualEffectView *dim = self.folderDim;
    UILabel *title = self.folderTitle;
    if (!animated) { [overlay removeFromSuperview]; return; }
    [UIView animateWithDuration:0.32 delay:0 options:UIViewAnimationOptionCurveEaseInOut animations:^{
        panel.transform = [self transformFrom:panel.frame to:source.frame];
        panel.alpha = 0;
        dim.effect = nil;
        title.alpha = 0;
    } completion:^(BOOL finished) { [overlay removeFromSuperview]; }];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIEdgeInsets safe = self.view.safeAreaInsets;
    CGSize s = self.view.bounds.size, home = self.homeView.bounds.size;
    CGFloat top = safe.top, bottom = s.height - MAX(12, safe.bottom - 4);
    self.panel.header.frame = CGRectMake(0, top - 4, s.width, 44);
    self.panel.frame = CGRectMake(0, bottom - XRX_PREVIEW_PANEL_HEIGHT, s.width, XRX_PREVIEW_PANEL_HEIGHT);
    [self.panel setNeedsLayout];
    CGFloat y = top + 44, availH = self.panel.frame.origin.y - 8 - y;
    CGFloat scale = MIN(availH / home.height, (s.width - 32) / home.width);
    CGSize box = CGSizeMake(home.width * scale, home.height * scale);
    self.frameView.frame = CGRectMake((s.width - box.width) / 2, y + (availH - box.height) / 2, box.width, box.height);
    self.frameView.layer.cornerRadius = 55 * scale;
    self.shadowView.frame = self.frameView.frame;
    self.shadowView.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.shadowView.bounds cornerRadius:55 * scale].CGPath;
    self.homeView.transform = CGAffineTransformMakeScale(scale, scale);
    self.homeView.center = CGPointMake(box.width / 2, box.height / 2);
}

- (UIStatusBarStyle)preferredStatusBarStyle { return self.night ? UIStatusBarStyleLightContent : UIStatusBarStyleDarkContent; }

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:YES animated:animated];
}

#pragma mark - 按住对比

static NSString *const kTipSeen = @"previewHoldTipSeen";

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    if (gesture == self.navigationController.interactivePopGestureRecognizer) return self.navigationController.viewControllers.count > 1;
    return !self.folderOverlay;   // 文件夹开着时不对比
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    return gesture != self.navigationController.interactivePopGestureRecognizer || self.navigationController.viewControllers.count > 1;
}

// 按住时换成没有效果的原桌面，松手再回来
- (void)hold:(UILongPressGestureRecognizer *)hold {
    BOOL on = hold.state == UIGestureRecognizerStateBegan || hold.state == UIGestureRecognizerStateChanged;
    if (on == self.comparing) return;
    self.comparing = on;
    self.tipping = NO;
    if (on) [NSUserDefaults.standardUserDefaults setBool:YES forKey:kTipSeen];
    [self apply:YES];
}

// 没用过的人，进来先告诉一声；过几秒或者一动手，就换回天气的说明
- (void)showTip {
    if ([NSUserDefaults.standardUserDefaults boolForKey:kTipSeen]) return;
    self.tipping = YES;
    self.panel.note = XRXT(@"按住桌面，可对比原来的样子");
    __weak typeof(self) weak = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        typeof(self) me = weak;
        if (!me.tipping) return;
        me.tipping = NO;
        [me applyLight:[me selectedCondition] animated:NO];
    });
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    self.onScreen = YES;
    UIGestureRecognizer *pop = self.navigationController.interactivePopGestureRecognizer;   // 导航栏藏起来以后系统会停掉侧滑返回，自己接上
    if (pop && pop.delegate != self) {
        self.popDelegate = pop.delegate;
        pop.delegate = self;
    }
    [self refresh];
    [self showTip];
    XRXDebugLog(@"[Preview] 页面在前台 状态=%ld", (long)UIApplication.sharedApplication.applicationState);
    if (self.openFolderOnAppear) {
        self.openFolderOnAppear = NO;
        [self openFolderFrom:self.folderIcon];
    }
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    self.onScreen = NO;
    self.comparing = NO;
    [self closeFolder:NO];
    [self refresh];
    UIGestureRecognizer *pop = self.navigationController.interactivePopGestureRecognizer;
    if (pop.delegate == self) pop.delegate = self.popDelegate;
}

- (XRXCondition)selectedCondition {
    return self.comparing ? XRXConditionUnknown : kPreviewItems[self.selected].condition;
}

- (UIBlurEffect *)folderMaterial {
    return [UIBlurEffect effectWithStyle:self.darkIcons ? UIBlurEffectStyleSystemThinMaterialDark : UIBlurEffectStyleSystemUltraThinMaterialLight];
}

- (void)useDarkIcons:(BOOL)dark {
    self.darkIcons = dark;
    [UIView animateWithDuration:0.25 animations:^{ self.folderBackground.effect = [self folderMaterial]; }];
    for (UIImageView *tile in self.tiles.allObjects) {
        UIImage *art = XRXPreviewIcon(tile.accessibilityIdentifier, self.darkIcons);
        [UIView transitionWithView:tile duration:0.25 options:UIViewAnimationOptionTransitionCrossDissolve animations:^{
            tile.image = art;
            tile.backgroundColor = art ? nil : [UIColor colorWithWhite:0.55 alpha:0.6];
        } completion:nil];
    }
}

// 看得见才画：这一页在屏幕上、App 在前台
- (void)refresh {
    [self apply:NO];
}

- (void)apply:(BOOL)animated {
    BOOL active = UIApplication.sharedApplication.applicationState != UIApplicationStateBackground;
    if (!self.onScreen || !active) {
        XRXRainCoreRemove(NO);
        XRXSnowCoreShow(nil, nil, XRXConditionUnknown, 0);
        XRXFogCoreShow(nil, nil, XRXConditionUnknown, 0, 0);
        XRXDropEngineGet()->remove();
        return;
    }
    __weak typeof(self) weakSelf = self;
    XRXRainCoreSetHost(self.homeView, self.iconContent);
    XRXRainCoreSetVisibleProvider(^BOOL {
        typeof(self) s = weakSelf;
        return s && s.onScreen && UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    });
    XRXRainCoreSetSillProvider(^NSArray<NSValue *> *(UIView *home, double *radius, NSString *__autoreleasing *kind) {
        typeof(self) s = weakSelf;
        if (!s) return @[];
        *radius = kDockRadius;
        *kind = @"预览 Dock";
        return @[ [NSValue valueWithCGRect:s.dock.frame] ];
    });
    XRXCondition c = [self selectedCondition];
    XRXRainCoreShow(c, animated);
    XRXSnowCoreShow(self.homeView, self.iconContent, c, animated ? 0.8 : 0);
    int after = kPreviewItems[self.selected].after;
    if (self.comparing) XRXDropEngineGet()->hide();   // 只藏起来，松手还是刚才那些水珠
    else if (after) XRXDropEngineGet()->show(self.homeView, self.iconContent, after);
    else XRXDropEngineGet()->remove();
    [self applyLight:c animated:animated];
}

// 时间轴上的时刻：地点那里「今天」的几点几分。按地点的当地时间算，不按手机时区
//（手机时区可能和选的城市不一样）。
// 时区用 App 里存的城市时区；没有（旧版选的城市、没选城市）就按经度粗算，每 15° 一小时
- (double)midnightAtLongitude:(double)lon {
    NSString *name = XRXPrefString(kXRXHereTimeZone);
    NSTimeZone *zone = name.length ? [NSTimeZone timeZoneWithName:name] : nil;
    double offset = zone ? zone.secondsFromGMT : round(lon / 15) * 3600;
    double localNow = NSDate.date.timeIntervalSince1970 + offset;
    double localMidnight = floor(localNow / 86400) * 86400;
    return localMidnight - offset;
}

// 时间轴的颜色和日出日落，都按那座城市今天的太阳
- (void)drawDay {
    double lat = 31.23, lon = 121.47;
    XRXPrefHere(&lat, &lon);
    double start = [self midnightAtLongitude:lon], events[2] = { -1, -1 };
    NSMutableArray *heights = [NSMutableArray array];
    for (int i = 0; i <= 48; i++) [heights addObject:@(XRXSunPosition(start + i * 1800, lat, lon).altitude)];
    double t = start;
    for (int i = 0; i < 2; i++) {
        BOOL rise = NO;
        double at = XRXNextSunEvent(t, lat, lon, &rise);
        if (at <= 0 || at >= start + 86400) break;
        events[rise ? 0 : 1] = (at - start) / 60;
        t = at + 60;
    }
    [self.panel.day setAltitudes:heights rise:events[0] set:events[1]];
}

// 光影：和桌面同一套算法（XRXSkyStackFor + 夜里调暗），只是时间换成时间轴上选的那一刻；
// 地点用 App 里选的「我这里」，没选就按上海算；时间轴是那里的当地时间。天况怎么变成影子由 XRXDiffuseForCondition 决定
- (void)applyLight:(XRXCondition)c animated:(BOOL)animated {
    double lat = 31.23, lon = 121.47;
    XRXPrefHere(&lat, &lon);
    double now = [self midnightAtLongitude:lon] + self.panel.day.minutes * 60;
    XRXDiffuse d = XRXDiffuseForCondition(c);
    XRXSkyPosition sun = XRXSunPosition(now, lat, lon);
    if (self.onScreen) XRXFogCoreShow(self.homeView, self.iconContent, c, XRXNightness(sun.altitude), animated ? 0.8 : 0);
    // 夜里给一轮满月：真实月相不到一半（新月前后整晚几乎没有月光）就取半个朔望月后同一时刻的月亮，
    // 那时接近满月、和太阳隔着天空相对，天黑就升起来。桌面照旧跟真实的月亮走，这里只为看得到月光的样子。
    // 挪整 15 天而不是 14.765 天：零头的 0.765 天会把钟点也拨快 18 小时，晚上算出来的是下午的月亮（在地平线下）
    double moonTime = now;
    if (XRXMoonIlluminatedFraction(now) < 0.5) moonTime += 15 * 86400;
    XRXSkyPosition moon = XRXMoonPosition(moonTime, lat, lon);
    XRXSky sky = { XRXShadowForLight(sun, lat, 3.0), sun.altitude,
                   XRXShadowForLight(moon, lat, 3.0), moon.altitude, XRXMoonIlluminatedFraction(moonTime) };
    if (!XRXPrefBool(kXRXMoonlight, YES)) sky.moonFraction = 0;
    XRXShadowStack stack = XRXSkyStackFor(sky, 3.0, d.direction, d.haze);
    // 说明跟着时间轴走：晴、多云的说明讲的是日光，天黑后换成月光的说法；雨雪雾和阴天白天夜里一样。
    // 有没有月光看算出来的影子和亮边：月亮升起来了，但在窗户背面（朝南的窗，前半夜月亮在东边）也照不进来
    NSString *note = kPreviewItems[self.selected].note;
    if (XRXNightness(sun.altitude) >= 0.5 && (c == XRXConditionClear || c == XRXConditionPartlyCloudy)) {
        BOOL moonlit = stack.rimOpacity > 0.05 || stack.layers[0].opacity > 0.05;
        if (!moonlit) note = @"月光照不进窗，只剩一圈淡淡的暗边";
        else if (c == XRXConditionClear) note = @"月光投下淡淡的影子，亮边偏蓝";
        else note = @"月光隔着云，影子又散又淡";
    }
    if (kPreviewItems[self.selected].after == 2 && !XRXPrefBool(kXRXFingerWipe, YES)) note = @"大珠走走停停往下滑";
    if (self.comparing) note = @"没有任何效果的桌面";
    if (!self.tipping) self.panel.note = XRXT(note);
    if (!XRXPrefBool(kXRXShadows, YES))
        for (int i = 0; i < XRX_SHADOW_LAYERS; i++) stack.layers[i].opacity = 0;
    double shade = XRXShadowStrength();
    for (int i = 0; i < XRX_SHADOW_LAYERS; i++) stack.layers[i].opacity = MIN(1, stack.layers[i].opacity * shade);
    if (!XRXPrefBool(kXRXRim, YES)) stack.rimOpacity = 0;
    // 预览整体缩小了（约 0.7 倍），亮边按比例细到一两个像素就看不出来；按缩小的倍数加粗回去，
    // 让它在小窗里和真桌面上看着一样粗（最多两倍）
    double shrink = self.homeView.transform.a;
    if (shrink > 0 && shrink < 1)
        stack.rimWidth = (stack.rimWidth > 0 ? stack.rimWidth : XRX_SUN_RIM_WIDTH) * MIN(2.0, 1 / shrink);
    BOOL off = c == XRXConditionUnknown;
    // 打开的文件夹像一把伞挡住光：里面的图标没有亮边，只留影子（和桌面一样）
    XRXShadowStack under = stack;
    under.rimOpacity = 0;
    for (UIView *light in [self.lightViews arrayByAddingObjectsFromArray:self.panelLights ?: @[]]) {
        if (off) XRXIconLightHide(light, animated);
        else XRXIconLightApply(light, light, [self.panelLights containsObject:light] ? under : stack, d.opacity, animated, 0.8);
    }
    // 预览里直接给积好的样子，不等它慢慢变厚
    double snow = c == XRXConditionSnow ? 5 : c == XRXConditionHeavySnow ? 8 : 0;
    NSUInteger seed = 0;
    for (UIView *light in [self.lightViews arrayByAddingObjectsFromArray:self.panelLights ?: @[]])
        XRXSnowCapApply(light, light, snow, seed++ * 5, NO);
    if (off) {
        [CATransaction begin];
        [CATransaction setDisableActions:!animated];
        self.dimLayer.opacity = 0;
        [CATransaction commit];
        return;
    }

    double strength = MAX(XRX_DIM_MIN, MIN(XRX_DIM_MAX, XRXPrefDouble(kXRXDimStrength, XRX_DIM_DEFAULT)));
    float dim = XRXPrefBool(kXRXNightDim, YES) ? (float)(XRXNightness(sun.altitude) * strength) : 0;
    [CATransaction begin];
    [CATransaction setDisableActions:!animated];
    self.dimLayer.opacity = dim;
    [CATransaction commit];
}

@end
