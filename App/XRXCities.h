// 从系统「天气」App 的收藏里读城市
#pragma once
#import <Foundation/Foundation.h>
#import "XRXSavedLocations.h"

NSArray<XRXSavedLocation *> *XRXLoadSavedCities(NSString **error);   // 读不到时 error 里是原因
