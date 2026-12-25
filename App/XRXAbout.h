// 「关于」一节背后做的事：查新版本、拼问题信息、恢复默认
#pragma once
#import <Foundation/Foundation.h>

NSString *XRXAppVersion(void);
NSString *XRXVersionTitle(void);   // 「圣诞 1.2.1」，界面上显示用
NSURL *XRXFeedbackURL(void);
NSURL *XRXDiscordURL(void);
BOOL XRXVersionNewer(NSString *latest, NSString *installed);
// 查公开的最新版本，主线程回调。page 有值 = 有新版本；否则 message 是要告诉用户的话
void XRXCheckUpdate(void (^done)(NSString *message, NSURL *page));
// 版本、机型、系统和各项开关；不含城市和坐标
NSString *XRXProblemInfo(void);
// 各项设置回到默认，选好的城市留着
void XRXResetSettings(void);
