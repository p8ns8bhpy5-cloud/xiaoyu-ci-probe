#pragma once

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@class AxsXiaoyuController;

/// 模块基类：只做事件采集 + 构造 AxsXiaoyuActivity，经控制器入队，不直接碰 UI 层级。
@interface AxsXiaoyuModule : NSObject

/// 主控（弱引用，避免循环持有）。
@property (nonatomic, weak, readonly) AxsXiaoyuController *controller;

- (instancetype)initWithController:(AxsXiaoyuController *)controller;

/// 模块启动（注册观察者 / 通知 / hook / 轮询）。基类空实现，子类覆盖。
- (void)start;

/// 偏好变更回调。基类空实现，子类覆盖。
- (void)prefsDidChange;

/// 该模块是否应启用（读配置快照）。默认 YES。
- (BOOL)wanted;

@end

NS_ASSUME_NONNULL_END
