#import "XRXTest.h"
#import "XRXLang.h"
#import "XRXPrefs.h"

void test_lang(void) {
    XRXPrefsSetValuesForTesting(@{ kXRXLanguage: @"en" });
    XRXExpect([XRXT(@"影子") isEqualToString:@"Shadows"] && [XRXT(@"没有的句子") isEqualToString:@"没有的句子"]);
    XRXPrefsSetValuesForTesting(@{ kXRXLanguage: @"zh" });
    XRXExpect([XRXT(@"影子") isEqualToString:@"影子"]);
    XRXPrefsSetValuesForTesting(@{});
}
