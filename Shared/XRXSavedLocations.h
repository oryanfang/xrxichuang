// 读系统「天气」App 现在的收藏城市。
//
// 收藏存在「天气」App 数据容器的 Documents/com.apple.weather.coherence-data：
// Apple 的 CRDT（protobuf）格式，末尾有字符串表，每个城市一组 protobuf 字符串字段（tag 0x12）：
//   "LocationID:<纬度>:<经度>"、短名、时区、完整名
// 这里不解析 CRDT 结构，只扫字符串表：认出 LocationID，再顺着读后面三个字符串。
// 旧接口 -[WeatherPreferences loadSavedCities] 读到的是老版本留下的列表，不能用。
#pragma once
#import <Foundation/Foundation.h>

@interface XRXSavedLocation : NSObject
@property (nonatomic, copy) NSString *name;      // 短名，如「London」
@property (nonatomic, copy) NSString *fullName;  // 完整名，如「London, England」；可能为空
@property (nonatomic, copy) NSString *timeZone;  // 如「Europe/London」；可能为空
@property (nonatomic) double latitude;
@property (nonatomic) double longitude;
@end

// 解析失败或没有城市时返回空数组；同一个坐标只出现一次
NSArray<XRXSavedLocation *> *XRXParseSavedLocations(NSData *data);
// 数据里有没有城市记录，不管读不读得懂：用来区分「没有收藏」和「格式变了」
BOOL XRXHasLocationRecord(NSData *data);
