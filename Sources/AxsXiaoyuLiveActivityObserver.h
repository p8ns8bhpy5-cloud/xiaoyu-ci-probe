#pragma once

#import "AxsXiaoyuSafeObserver.h"

NS_ASSUME_NONNULL_BEGIN

/// SBActivityObserver 承接者：活动开始/更新/结束/ Dismiss 统一转发给所属模块。
@interface AxsXiaoyuLiveActivityObserver : AxsXiaoyuSafeObserver
@end

NS_ASSUME_NONNULL_END
