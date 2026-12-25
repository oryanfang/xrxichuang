#import "XRXSavedLocations.h"

@implementation XRXSavedLocation
@end

// protobuf varint；越界或太长返回 NO
static BOOL XRXReadVarint(const uint8_t *bytes, NSUInteger length, NSUInteger *pos, uint64_t *out) {
    uint64_t value = 0;
    for (int shift = 0; shift < 64; shift += 7) {
        if (*pos >= length) return NO;
        uint8_t b = bytes[(*pos)++];
        value |= (uint64_t)(b & 0x7f) << shift;
        if (!(b & 0x80)) {
            *out = value;
            return YES;
        }
    }
    return NO;
}

// 读一个 tag 0x12（字段 2、长度前缀）的字符串；格式不对就不前进
static NSString *XRXReadStringField(const uint8_t *bytes, NSUInteger length, NSUInteger *pos) {
    NSUInteger p = *pos;
    if (p >= length || bytes[p] != 0x12) return nil;
    p++;
    uint64_t len;
    if (!XRXReadVarint(bytes, length, &p, &len) || len > 1024 || p + len > length) return nil;
    NSString *s = [[NSString alloc] initWithBytes:bytes + p length:(NSUInteger)len encoding:NSUTF8StringEncoding];
    if (!s) return nil;
    *pos = p + (NSUInteger)len;
    return s;
}

NSArray<XRXSavedLocation *> *XRXParseSavedLocations(NSData *data) {
    NSMutableArray<XRXSavedLocation *> *result = [NSMutableArray array];
    if (data.length < 4) return result;
    const uint8_t *bytes = data.bytes;
    NSUInteger length = data.length;
    static const char kPrefix[] = "LocationID:";
    const NSUInteger prefixLen = sizeof(kPrefix) - 1;
    NSMutableSet<NSString *> *seen = [NSMutableSet set];

    for (NSUInteger i = 0; i + prefixLen < length; i++) {
        if (memcmp(bytes + i, kPrefix, prefixLen) != 0) continue;
        // 往前找这个字符串的长度前缀，确认它确实是一个完整的字符串字段，顺便知道它在哪结束
        NSUInteger idEnd = 0;
        for (NSUInteger back = 1; back <= 3 && back + 1 <= i; back++) {
            NSUInteger p = i - back - 1;
            if (bytes[p] != 0x12) continue;
            NSUInteger q = p;
            NSString *field = XRXReadStringField(bytes, length, &q);
            if ([field hasPrefix:@"LocationID:"]) {
                idEnd = q;
                break;
            }
        }
        if (!idEnd) continue;

        NSString *idString = [[NSString alloc] initWithBytes:bytes + i length:idEnd - i encoding:NSUTF8StringEncoding];
        NSArray<NSString *> *parts = [idString componentsSeparatedByString:@":"];
        if (parts.count != 3) continue;
        NSScanner *latScanner = [NSScanner scannerWithString:parts[1]];
        NSScanner *lonScanner = [NSScanner scannerWithString:parts[2]];
        double lat, lon;
        if (![latScanner scanDouble:&lat] || !latScanner.isAtEnd || ![lonScanner scanDouble:&lon] || !lonScanner.isAtEnd) continue;
        if (fabs(lat) > 90 || fabs(lon) > 180) continue;
        if ([seen containsObject:idString]) continue;

        NSUInteger pos = idEnd;
        NSString *name = XRXReadStringField(bytes, length, &pos);
        if (!name.length || [name hasPrefix:@"LocationID:"]) continue;
        NSString *timeZone = XRXReadStringField(bytes, length, &pos);
        NSString *fullName = XRXReadStringField(bytes, length, &pos);

        XRXSavedLocation *loc = [XRXSavedLocation new];
        loc.name = name;
        loc.timeZone = [timeZone containsString:@"/"] ? timeZone : nil;
        loc.fullName = [fullName hasPrefix:@"LocationID:"] ? nil : fullName;
        loc.latitude = lat;
        loc.longitude = lon;
        [result addObject:loc];
        [seen addObject:idString];
        i = idEnd - 1;
    }
    return result;
}

BOOL XRXHasLocationRecord(NSData *data) {
    return [data rangeOfData:[@"LocationID:" dataUsingEncoding:NSUTF8StringEncoding] options:0 range:NSMakeRange(0, data.length)].location != NSNotFound;
}
