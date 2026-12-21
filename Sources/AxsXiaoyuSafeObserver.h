#pragma once

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 观察者兜底基类：承接系统协议回调，对未实现的 selector 用空签名 + 空转发静默忽略，
/// 避免 doesNotRecognizeSelector 经默认转发抛异常导致 std::terminate。
@interface AxsXiaoyuSafeObserver : NSObject

/// 回指所属模块（弱引用）。
@property (nonatomic, weak) id module;

@end

NS_ASSUME_NONNULL_END
