#pragma once

#import "AxsXiaoyuModule.h"

NS_ASSUME_NONNULL_BEGIN

/// 实时活动模块：订阅 SBActivityManager，承接导航/录屏/镜像等系统活动，构造活动卡片上交控制器。
@interface AxsXiaoyuLiveActivityModule : AxsXiaoyuModule

/// 观察者回调入口：item 为 SBActivityItem；ended 表示结束/ Dismiss。
- (void)itemChanged:(id)item ended:(BOOL)ended;

@end

NS_ASSUME_NONNULL_END
