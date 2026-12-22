#import "XRXPrefs.h"

static NSDictionary *gValues;

void XRXPrefsSetValuesForTesting(NSDictionary *values) {
    gValues = [values copy] ?: @{};
}

void XRXPrefsReload(void) {
    CFStringRef domain = (__bridge CFStringRef)XRX_PREFS_DOMAIN;
    CFPreferencesAppSynchronize(domain);
    NSDictionary *values = nil;
    CFArrayRef keys = CFPreferencesCopyKeyList(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    if (keys) {
        values = (__bridge_transfer NSDictionary *)CFPreferencesCopyMultiple(keys, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        CFRelease(keys);
    }
    gValues = values ?: @{};
}

static id XRXPrefValue(NSString *key) {
    if (!gValues) XRXPrefsReload();
    return gValues[key];
}

BOOL XRXPrefBool(NSString *key, BOOL fallback) {
    id v = XRXPrefValue(key);
    return [v respondsToSelector:@selector(boolValue)] ? [v boolValue] : fallback;
}

double XRXPrefDouble(NSString *key, double fallback) {
    id v = XRXPrefValue(key);
    return [v respondsToSelector:@selector(doubleValue)] ? [v doubleValue] : fallback;
}

NSString *XRXPrefString(NSString *key) {
    id v = XRXPrefValue(key);
    return [v isKindOfClass:NSString.class] ? v : nil;
}

BOOL XRXPrefHere(double *latitude, double *longitude) {
    id lat = XRXPrefValue(kXRXHereLat), lon = XRXPrefValue(kXRXHereLon);
    if (![lat respondsToSelector:@selector(doubleValue)] || ![lon respondsToSelector:@selector(doubleValue)]) return NO;
    double a = [lat doubleValue], b = [lon doubleValue];
    // 0,0 当成没选：真实城市不会在那里，多半是没取到坐标
    if (fabs(a) > 90 || fabs(b) > 180 || (a == 0 && b == 0)) return NO;
    *latitude = a;
    *longitude = b;
    return YES;
}

void XRXPostPrefsChanged(void) {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFSTR(XRX_PREFS_CHANGED), NULL, NULL, YES);
}

void XRXWritePref(NSString *key, id value, BOOL notify) {
    CFStringRef domain = (__bridge CFStringRef)XRX_PREFS_DOMAIN;
    CFPreferencesSetValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)value, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    NSMutableDictionary *values = [gValues mutableCopy] ?: [NSMutableDictionary dictionary];
    values[key] = value;
    gValues = values;
    if (notify) XRXPostPrefsChanged();
}
