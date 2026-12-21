#pragma once

#import <Foundation/Foundation.h>

@interface AxsXiaoyuConfig : NSObject
+ (instancetype)axs_xiaoyu_shared;
- (BOOL)axs_xiaoyu_isEnabled;
- (id)axs_xiaoyu_valueForKey:(NSString *)key defaultValue:(id)defaultValue;
- (void)axs_xiaoyu_reload;
@end
