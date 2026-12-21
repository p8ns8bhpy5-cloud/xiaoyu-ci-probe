#pragma once

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@class AxsXiaoyuActivity;
@class AxsXiaoyuModule;

// 主控：持有活动队列与模块数组，负责选型内容视图、渲染与可见性。
@interface AxsXiaoyuController : NSObject

// 当前队列内活动（按优先级/加入顺序）。
@property (nonatomic, copy, readonly) NSArray<AxsXiaoyuActivity *> *activities;

+ (instancetype)sharedController;

// 启动：创建窗口/视图、注册并启动模块。重复调用安全。
- (void)start;

// 偏好变更：转发给各模块并刷新可见性。
- (void)prefsDidChange;

// 上交/更新一条活动（按 identifier 去重替换）。
- (void)updateActivity:(AxsXiaoyuActivity *)activity;

// 移除指定标识活动。
- (void)removeActivityWithIdentifier:(NSString *)identifier;

// 按标识取活动。
- (nullable AxsXiaoyuActivity *)activityWithIdentifier:(NSString *)identifier;

// 仅刷新音乐卡电平条，不重建活动/视图（高频轮询用）。
- (void)axs_refreshMediaLevels:(NSArray<NSNumber *> *)levels;

// 系统弹窗进刘海：标题 / 消息 / 按钮文案 / 首选索引 / 选择回调（模块层共用入口）。
- (void)presentAlertWithTitle:(NSString *)title message:(NSString *)message
                      buttons:(NSArray<NSString *> *)buttons preferred:(NSInteger)preferred
                       choice:(void (^ _Nullable)(NSInteger index))choice;

@end

NS_ASSUME_NONNULL_END
