#import "XRXLocator.h"
#import "XRXDebug.h"
#import "XRXLang.h"

@interface XRXLocator () <CLLocationManagerDelegate>
@end

@implementation XRXLocator {
    CLLocationManager *_manager;
    CLGeocoder *_geocoder;
    void (^_done)(XRXLocateResult, CLLocationCoordinate2D, CLPlacemark *);
    BOOL _requested;   // 已经向系统要过这一次的位置
}

- (BOOL)busy { return _done != nil; }

- (void)locateOnce:(void (^)(XRXLocateResult, CLLocationCoordinate2D, CLPlacemark *))done {
    if (_done) return;
    _done = [done copy];
    _requested = NO;
    if (!_manager) {
        _manager = [CLLocationManager new];
        _manager.delegate = self;
        // 一公里够认出区县；再模糊的 Reduced 会偏出好几公里，可能落到隔壁区
        _manager.desiredAccuracy = kCLLocationAccuracyKilometer;
    }
    // 系统的定位服务整个关着时，请求授权可能一直没有回音，所以先问清楚；这个查询会阻塞，放后台
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        BOOL on = CLLocationManager.locationServicesEnabled;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (on) [weakSelf step];
            else [weakSelf finish:XRXLocateDenied where:kCLLocationCoordinate2DInvalid place:nil];
        });
    });
}

- (void)step {
    if (!_done || _requested) return;
    CLAuthorizationStatus status = _manager.authorizationStatus;
    XRXDebugLog(@"[Locate] 授权状态=%d", status);
    if (status == kCLAuthorizationStatusNotDetermined) {
        [_manager requestWhenInUseAuthorization];
    } else if (status == kCLAuthorizationStatusAuthorizedWhenInUse || status == kCLAuthorizationStatusAuthorizedAlways) {
        _requested = YES;
        [_manager requestLocation];
    } else {
        [self finish:XRXLocateDenied where:kCLLocationCoordinate2DInvalid place:nil];
    }
}

- (void)finish:(XRXLocateResult)result where:(CLLocationCoordinate2D)where place:(CLPlacemark *)place {
    void (^done)(XRXLocateResult, CLLocationCoordinate2D, CLPlacemark *) = _done;
    _done = nil;
    if (done) done(result, where, place);
}

- (void)locationManagerDidChangeAuthorization:(CLLocationManager *)manager { [self step]; }

- (void)locationManager:(CLLocationManager *)manager didFailWithError:(NSError *)error {
    XRXDebugLog(@"[Locate] 失败 %@ %ld", error.domain, (long)error.code);
    if (!_requested) return;
    BOOL denied = [error.domain isEqualToString:kCLErrorDomain] && error.code == kCLErrorDenied;
    [self finish:denied ? XRXLocateDenied : XRXLocateFailed where:kCLLocationCoordinate2DInvalid place:nil];
}

- (void)locationManager:(CLLocationManager *)manager didUpdateLocations:(NSArray<CLLocation *> *)locations {
    if (!_done || _geocoder.geocoding) return;
    CLLocationCoordinate2D raw = locations.lastObject.coordinate;
    // 先取整到 0.01°（约一公里）再查地名、再保存：精确坐标不离开这里
    CLLocationCoordinate2D where = CLLocationCoordinate2DMake(round(raw.latitude * 100) / 100, round(raw.longitude * 100) / 100);
    if (!_geocoder) _geocoder = [CLGeocoder new];
    __weak typeof(self) weakSelf = self;
    [_geocoder reverseGeocodeLocation:[[CLLocation alloc] initWithLatitude:where.latitude longitude:where.longitude]
                      preferredLocale:[NSLocale localeWithLocaleIdentifier:XRXEnglish() ? @"en" : @"zh_CN"]
                    completionHandler:^(NSArray<CLPlacemark *> *marks, NSError *error) {
        XRXDebugLog(@"[Locate] 定位成功，地名%@", marks.count ? @"查到了" : @"没查到");
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf finish:XRXLocateOK where:where place:marks.firstObject]; });
    }];
}
@end
