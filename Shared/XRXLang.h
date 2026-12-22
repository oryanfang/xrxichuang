// 界面文字的中英文。源码里写中文，XRXT 按现在的语言给出要显示的那一句；对照表在 XRXLang.m，漏翻的由 tools/check_lang.py 查出来
#pragma once
#import <Foundation/Foundation.h>

BOOL XRXEnglish(void);                 // App 里选了就按选的，没选跟系统：系统是中文用中文，其他都用英文
NSString *XRXT(NSString *chinese);
