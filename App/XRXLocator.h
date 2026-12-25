// 定位一次，拿到大概位置就停。只在选城市页点「用我现在的位置」时用
#import <CoreLocation/CoreLocation.h>

typedef NS_ENUM(NSInteger, XRXLocateResult) {
    XRXLocateOK,
    XRXLocateDenied,   // 没有允许，或系统的定位服务关着
    XRXLocateFailed,
};

@interface XRXLocator : NSObject
@property (nonatomic, readonly) BOOL busy;
// 在主线程调用和回调。place 可能为空：定位到了，但没查到地名
- (void)locateOnce:(void (^)(XRXLocateResult result, CLLocationCoordinate2D where, CLPlacemark *place))done;
@end
