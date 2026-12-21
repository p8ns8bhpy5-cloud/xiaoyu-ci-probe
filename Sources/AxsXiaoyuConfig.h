#pragma once

#import <Foundation/Foundation.h>

@interface AxsXiaoyuConfig : NSObject
+ (instancetype)axs_xiaoyu_shared;
- (BOOL)axs_xiaoyu_isEnabled;
- (id)axs_xiaoyu_valueForKey:(NSString *)key defaultValue:(id)defaultValue;
- (BOOL)axs_xiaoyu_boolForKey:(NSString *)key defaultValue:(BOOL)defaultValue;
- (double)axs_xiaoyu_doubleForKey:(NSString *)key defaultValue:(double)defaultValue;
- (void)axs_xiaoyu_reload;
@end
