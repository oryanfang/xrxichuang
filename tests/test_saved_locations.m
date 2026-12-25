#import "XRXTest.h"
#import "XRXSavedLocations.h"

// 按 coherence-data 末尾字符串表的样子拼假数据：tag 0x12 + 长度 + UTF-8；城市是随便挑的，不是任何人的收藏
static void XRXAppendField(NSMutableData *d, NSString *s) {
    NSData *utf8 = [s dataUsingEncoding:NSUTF8StringEncoding];
    uint8_t tag = 0x12;
    [d appendBytes:&tag length:1];
    NSUInteger len = utf8.length;
    while (len >= 0x80) {
        uint8_t b = (uint8_t)((len & 0x7f) | 0x80);
        [d appendBytes:&b length:1];
        len >>= 7;
    }
    uint8_t last = (uint8_t)len;
    [d appendBytes:&last length:1];
    [d appendData:utf8];
}

void test_saved_locations(void) {
    NSMutableData *d = [NSMutableData dataWithBytes:"crdt\x05\x00\x00\x00\x0a\x9a\x03" length:11];
    uint8_t junk[] = {0x11, 0xcd, 0x93, 0x6b, 0x0a, 0x64, 0x72, 0x38, 0x40, 0x12, 0x00};
    [d appendBytes:junk length:sizeof(junk)];
    XRXAppendField(d, @"LocationID:64.146582:-21.942635");
    XRXAppendField(d, @"Reykjavík");
    XRXAppendField(d, @"Atlantic/Reykjavik");
    XRXAppendField(d, @"Reykjavík, Capital Region, Iceland");
    XRXAppendField(d, @"LocationID:-41.286460:174.776236");
    XRXAppendField(d, @"Wellington");
    XRXAppendField(d, @"Pacific/Auckland");
    XRXAppendField(d, @"Wellington, New Zealand");
    // 重复的坐标只算一次
    XRXAppendField(d, @"LocationID:64.146582:-21.942635");
    XRXAppendField(d, @"Reykjavík");
    XRXAppendField(d, @"savedLocations");

    NSArray<XRXSavedLocation *> *locs = XRXParseSavedLocations(d);
    XRXExpect(locs.count == 2, "应读到 2 个城市，实际 %lu", (unsigned long)locs.count);
    if (locs.count == 2) {
        XRXExpect([locs[0].name isEqualToString:@"Reykjavík"], "非 ASCII 名字 %@", locs[0].name);
        XRXExpect(fabs(locs[0].latitude - 64.146582) < 1e-6 && fabs(locs[0].longitude + 21.942635) < 1e-6, "坐标");
        XRXExpect([locs[0].timeZone isEqualToString:@"Atlantic/Reykjavik"], "时区");
        XRXExpect([locs[1].fullName isEqualToString:@"Wellington, New Zealand"], "完整名 %@", locs[1].fullName);
        XRXExpect(locs[1].latitude < 0, "南半球纬度为负");
    }

    XRXExpect(XRXParseSavedLocations([NSData data]).count == 0, "空数据");
    XRXExpect(XRXParseSavedLocations([@"LocationID:1:2" dataUsingEncoding:NSUTF8StringEncoding]).count == 0, "没有长度前缀不算");

    NSMutableData *bad = [NSMutableData data];
    XRXAppendField(bad, @"LocationID:95.0:10.0");
    XRXAppendField(bad, @"Nowhere");
    XRXAppendField(bad, @"LocationID:abc:10.0");
    XRXAppendField(bad, @"Nowhere");
    XRXExpect(XRXParseSavedLocations(bad).count == 0, "坏坐标跳过");

    XRXExpect(XRXHasLocationRecord(bad), "有记录但读不懂，算格式变了");
    NSMutableData *empty = [NSMutableData dataWithBytes:"crdt\x05\x00\x00\x00\x0a\x9a\x03" length:11];
    XRXAppendField(empty, @"savedLocations");
    XRXExpect(XRXParseSavedLocations(empty).count == 0 && !XRXHasLocationRecord(empty), "空收藏不算格式问题");
    XRXExpect(!XRXHasLocationRecord([NSData data]), "空文件不崩");

    // 截断：名字的长度超出文件末尾
    NSMutableData *cut = [NSMutableData data];
    XRXAppendField(cut, @"LocationID:10.0:20.0");
    uint8_t truncated[] = {0x12, 0x20, 'A', 'B'};
    [cut appendBytes:truncated length:sizeof(truncated)];
    XRXExpect(XRXParseSavedLocations(cut).count == 0, "截断不崩、不算");
}
