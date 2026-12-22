// 雷雨的闪光现在能不能亮。为光敏的人留的：App「关于」里能关，系统开着「调暗闪烁灯光」时也不亮
#pragma once
#import <Foundation/Foundation.h>

BOOL XRXSystemDimsFlashing(void);   // iOS 16.4 起才有这个系统设置，更早的系统返回 NO
BOOL XRXFlashAllowed(void);
