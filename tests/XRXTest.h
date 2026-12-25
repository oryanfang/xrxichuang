// 极简单测：失败只计数、打印，不中断，一次看到所有问题
#pragma once
#import <Foundation/Foundation.h>

extern int gXRXFailures;

#define XRXExpect(cond, ...) do { \
    if (!(cond)) { \
        gXRXFailures++; \
        fprintf(stderr, "✗ %s:%d %s %s\n", __FILE__, __LINE__, #cond, [[NSString stringWithFormat:@"" __VA_ARGS__] UTF8String]); \
    } \
} while (0)

void test_sunmoon(void);
void test_shadow(void);
void test_prefs(void);
void test_saved_locations(void);
void test_weather(void);
void test_shake(void);
void test_storm(void);
void test_after_rain(void);
void XRXTestDropSim(void);
void test_now(void);
void test_flash(void);
void test_lang(void);
void test_live_icon(void);
void test_christmas(void);
