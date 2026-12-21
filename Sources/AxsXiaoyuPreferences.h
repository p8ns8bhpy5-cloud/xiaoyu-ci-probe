#pragma once

#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import "AxsXiaoyuPaths.h"
#import "AxsXiaoyuDefaults.h"

static NSString * const AxsXiaoyuPreferencesDomain = @"com.axs.xiaoyu";
static NSString * const AxsXiaoyuPreferencesChanged = @"com.axs.xiaoyu/prefs";

static inline NSDictionary *axs_xiaoyu_readPreferences(void) {
    // 1) 先铺满全部样本默认值（enabled 默认 YES 等），保证首装未改过任何开关时也按默认值工作。
    NSMutableDictionary *merged = [AXS_XIAOYU_DEFAULTS mutableCopy];
    // 2) 再叠加落盘文件（偏好面板写的 com.axs.xiaoyu.plist）。
    NSString *path = axs_xiaoyu_preferencesPath();
    NSDictionary *fileValues = path.length > 0 ? [NSDictionary dictionaryWithContentsOfFile:path] : nil;
    if ([fileValues isKindOfClass:[NSDictionary class]]) {
        [merged addEntriesFromDictionary:fileValues];
    }
    // 3) 最后叠加 cfprefsd 当前值（设置面板刚拨动的开关可能尚未刷盘，这里读到的才是最新值）。
    CFStringRef domain = CFSTR("com.axs.xiaoyu");
    CFArrayRef keys = CFPreferencesCopyKeyList(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    if (keys != NULL) {
        CFDictionaryRef values = CFPreferencesCopyMultiple(keys, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        if (values != NULL) {
            if ([((__bridge NSDictionary *)values) isKindOfClass:[NSDictionary class]]) {
                [merged addEntriesFromDictionary:(__bridge NSDictionary *)values];
            }
            CFRelease(values);
        }
        CFRelease(keys);
    }
    return merged;
}

// The PreferenceBundle is the only caller allowed to write.
static inline BOOL axs_xiaoyu_writePreference(NSString *key, id value, NSError **error) {
    NSString *path = axs_xiaoyu_preferencesPath();
    if (key.length == 0 || path.length == 0) {
        if (error) {
            *error = [NSError errorWithDomain:AxsXiaoyuPreferencesDomain code:1
                                    userInfo:@{NSLocalizedDescriptionKey: @"Invalid preference path or key"}];
        }
        return NO;
    }
    NSFileManager *manager = [NSFileManager defaultManager];
    NSMutableDictionary *values;
    if ([manager fileExistsAtPath:path]) {
        NSData *existing = [NSData dataWithContentsOfFile:path options:0 error:error];
        id decoded = existing ? [NSPropertyListSerialization propertyListWithData:existing
                         options:NSPropertyListMutableContainers format:NULL error:error] : nil;
        if (![decoded isKindOfClass:[NSDictionary class]]) {
            if (error && !*error) {
                *error = [NSError errorWithDomain:AxsXiaoyuPreferencesDomain code:2
                                        userInfo:@{NSLocalizedDescriptionKey: @"Preferences are not a dictionary"}];
            }
            return NO;
        }
        values = [decoded mutableCopy];
    } else {
        values = [axs_xiaoyu_readPreferences() mutableCopy];
    }
    if (value) values[key] = value;
    else [values removeObjectForKey:key];
    if (![manager createDirectoryAtPath:[path stringByDeletingLastPathComponent]
            withIntermediateDirectories:YES attributes:nil error:error]) {
        return NO;
    }
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:values
                         format:NSPropertyListBinaryFormat_v1_0 options:0 error:error];
    if (!data || ![data writeToFile:path options:NSDataWritingAtomic error:error]) {
        return NO;
    }
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:AxsXiaoyuPreferencesDomain];
    // Mirror the whole snapshot so cfprefsd cannot flush stale unrelated keys.
    [defaults setPersistentDomain:values forName:AxsXiaoyuPreferencesDomain];
    [defaults synchronize];
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
        (__bridge CFStringRef)AxsXiaoyuPreferencesChanged, NULL, NULL, true);
    return YES;
}
