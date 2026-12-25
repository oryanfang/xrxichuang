// 圣诞帽：桌面上只有一顶，刚打开过的那个 App 戴着；它收在文件夹里就由文件夹戴，点开文件夹能看到里面是谁。
// 注销后还没打开过 App 时没有帽子。打开的 App 不在桌面上（只在资源库里）就不换人。
// 只在内存里记最近这一个，不写文件。画法在 Effects/XRXHatCore.m，哪天怎么戴在 Shared/XRXChristmas.m，炉火在 XRXNight.x。
//
// 挂在图标图片里（同影子、积雪），翻页跟着走，夜里一起变暗。编辑桌面时收起：删除按钮也在左上角。
// 图标视图会回收复用，所以每次图标列表重新排版后重新认人；一轮排版只认一次。
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "XRXChristmas.h"
#import "XRXDebug.h"
#import "XRXHatCore.h"
#import "XRXScheduler.h"

@interface SBIconView : UIView
- (NSString *)location;
- (BOOL)isEditing;
@end
@interface SBIconListView : UIView
- (NSArray *)icons;
- (NSString *)iconLocation;
@end
@interface NSObject (XRXChristmasIcon)
- (BOOL)isFolderIcon;
- (id)folder;
- (NSArray *)allIcons;
- (NSString *)applicationBundleID;
@end

static NSHashTable<UIView *> *gLists;   // 见过的图标列表（每页一个）
static Ivar gImageIvar, gIconIvar;
static NSString *gWearer;   // 刚打开过的 App；nil = 还没打开过，谁都不戴
static Class gIconClass, gPlainImageClass;
static int gDay;
static BOOL gPending;

static UIView *XRXImageView(UIView *iconView) {
    id v = object_getIvar(iconView, gImageIvar);
    return [v isKindOfClass:UIView.class] ? v : nil;
}

// 这个图标是不是 app，或者是装着它的文件夹
static BOOL XRXHolds(id icon, NSString *app) {
    // 每种图标都有 -folder，不是文件夹的返回 nil，所以要用 isFolderIcon 分
    if ([icon respondsToSelector:@selector(isFolderIcon)] && [icon isFolderIcon]) {
        id folder = [icon folder];
        if (![folder respondsToSelector:@selector(allIcons)]) return NO;
        for (id inside in [folder allIcons])
            if ([inside respondsToSelector:@selector(applicationBundleID)] && [[inside applicationBundleID] isEqual:app]) return YES;
        return NO;
    }
    return [icon respondsToSelector:@selector(applicationBundleID)] && [[icon applicationBundleID] isEqual:app];
}

static BOOL XRXOnHome(NSString *location) {
    return [location hasPrefix:@"SBIconLocationRoot"] || [location hasPrefix:@"SBIconLocationDock"] || [location hasPrefix:@"SBIconLocationFolder"];
}

// 不看图标自己藏没藏：打开、收起 App 时系统会藏它一会儿，帽子挂在里面跟着藏
static BOOL XRXCanWear(SBIconView *view) {
    UIView *image = XRXImageView(view);
    if (!image.superview || view.isEditing || !XRXOnHome(view.location)) return NO;
    // 拖动时留下的空位：图片没有内容
    if (object_getClass(image) == gPlainImageClass && image.layer.contents == nil) return NO;
    return XRXHolds(object_getIvar(view, gIconIvar), gWearer);
}

static void XRXPlaceHat(SBIconListView *list) {
    BOOL on = gDay && gWearer && list.window;
    for (UIView *v in list.subviews) {
        if (![v isKindOfClass:gIconClass]) continue;
        SBIconView *view = (SBIconView *)v;
        if (!on || !XRXCanWear(view)) {
            if (XRXHatAttached(view)) XRXHatRemove(view);
            continue;
        }
        if (!XRXHatAttached(view)) XRXDebugLog(@"[Xmas] 戴上 位置=%@ %@", view.location, NSStringFromCGRect(view.frame));
        XRXHatApply(view, XRXImageView(view), XRXHatPoseForDay(gDay));
    }
}

static void XRXPlaceAll(void) {
    for (UIView *list in gLists.allObjects) XRXPlaceHat((SBIconListView *)list);
}

static void XRXPlaceSoon(void) {
    if (!gDay || gPending) return;
    gPending = YES;
    dispatch_async(dispatch_get_main_queue(), ^{ gPending = NO; XRXPlaceAll(); });
}

static void XRXAppOpened(NSString *app) {
    if (!gDay || [app isEqualToString:gWearer]) return;
    BOOL home = NO;
    for (UIView *v in gLists.allObjects) {
        SBIconListView *list = (SBIconListView *)v;
        if (!XRXOnHome(list.iconLocation)) continue;
        for (id icon in list.icons) if (XRXHolds(icon, app)) { home = YES; break; }
        if (home) break;
    }
    XRXDebugLog(@"[Xmas] 打开了 App 在桌面上=%d", home);
    if (!home) return;
    gWearer = [app copy];
    XRXPlaceAll();
}

static void XRXCheckDay(void) {
    int day = XRXChristmasToday();
    if (day == gDay) return;
    gDay = day;
    XRXDebugLog(@"[Xmas] 今天=%d 列表 %lu", day, (unsigned long)gLists.count);
    XRXPlaceAll();
}

%group XRXChristmas
%hook SBIconListView
- (void)layoutSubviews {
    %orig;
    [gLists addObject:self];
    XRXPlaceSoon();
}
%end

%hook SBIconView
- (void)didMoveToSuperview {
    %orig;
    // 离开这一页（回收、进文件夹、被拎起来）时先摘掉，免得戴着帽子去装别的 App
    if (XRXHatAttached(self)) XRXHatRemove(self);
    XRXPlaceSoon();
}
%end
%end

%group XRXChristmasEditing
%hook SBIconView
- (void)setEditing:(BOOL)editing animated:(BOOL)animated {
    %orig;
    if (gDay) XRXPlaceSoon();
}
%end
%end

%ctor {
    if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
    if (XRXModuleOff(@"christmas")) return;
    gIconClass = objc_getClass("SBIconView");
    gPlainImageClass = objc_getClass("SBIconImageView");
    Class list = objc_getClass("SBIconListView");
    gImageIvar = gIconClass ? class_getInstanceVariable(gIconClass, "_iconImageView") : NULL;
    gIconIvar = gIconClass ? class_getInstanceVariable(gIconClass, "_icon") : NULL;
    if (!list || !gImageIvar || !gIconIvar || !class_getInstanceMethod(gIconClass, @selector(location)) || !class_getInstanceMethod(gIconClass, @selector(isEditing)) ||
        !class_getInstanceMethod(gIconClass, @selector(didMoveToSuperview)) || !class_getInstanceMethod(list, @selector(layoutSubviews)) ||
        !class_getInstanceMethod(list, @selector(icons)) || !class_getInstanceMethod(list, @selector(iconLocation))) {
        XRXDebugLog(@"[Xmas] 缺类或方法，不启用");
        return;
    }
    gLists = [NSHashTable weakObjectsHashTable];
    %init(XRXChristmas);
    BOOL editing = class_getInstanceMethod(gIconClass, @selector(setEditing:animated:)) != NULL;
    if (editing) { %init(XRXChristmasEditing); }
    XRXDebugLog(@"[Xmas] 已启用 编辑=%d", editing);
    dispatch_async(dispatch_get_main_queue(), ^{
        XRXCheckDay();
        XRXSchedulerAddTick(^(BOOL animated) { XRXCheckDay(); });
        XRXSchedulerAddAppObserver(^(NSString *app) { XRXAppOpened(app); });
#if XRX_DEBUG
        [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *t) { if (XRXSchedulerVisible()) XRXCheckDay(); }];
#endif
    });
}
