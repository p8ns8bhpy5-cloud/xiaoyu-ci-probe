#import "AxsXiaoyuConfig.h"
#import "AxsXiaoyuPreferences.h"

@interface AxsXiaoyuConfig ()
@property (atomic, copy) NSDictionary *snapshot;
@property (nonatomic, strong) dispatch_queue_t reloadQueue;
@end

static void axs_xiaoyu_preferencesDidChange(CFNotificationCenterRef center, void *observer,
                                          CFStringRef name, const void *object, CFDictionaryRef info) {
    AxsXiaoyuConfig *config = (__bridge AxsXiaoyuConfig *)observer;
    dispatch_async(config.reloadQueue, ^{
        [config axs_xiaoyu_reload];
    });
}

@implementation AxsXiaoyuConfig

+ (instancetype)axs_xiaoyu_shared {
    static AxsXiaoyuConfig *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[self alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _reloadQueue = dispatch_queue_create("com.axs.xiaoyu.preferences", DISPATCH_QUEUE_SERIAL);
        [self axs_xiaoyu_reload];
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
            (__bridge const void *)self, axs_xiaoyu_preferencesDidChange,
            (__bridge CFStringRef)AxsXiaoyuPreferencesChanged, NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately);
        // Close the window between the first read and observer registration.
        dispatch_async(_reloadQueue, ^{ [self axs_xiaoyu_reload]; });
    }
    return self;
}

- (void)axs_xiaoyu_reload {
    self.snapshot = axs_xiaoyu_readPreferences();
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:AxsXiaoyuPreferencesChanged object:self];
    });
}

- (id)axs_xiaoyu_valueForKey:(NSString *)key defaultValue:(id)defaultValue {
    return self.snapshot[key] ?: defaultValue;
}

- (BOOL)axs_xiaoyu_isEnabled {
    id value = [self axs_xiaoyu_valueForKey:@"enabled" defaultValue:@(NO)];
    return [value isKindOfClass:[NSNumber class]] ? [value boolValue] : NO;
}

- (BOOL)axs_xiaoyu_boolForKey:(NSString *)key defaultValue:(BOOL)defaultValue {
    id value = [self axs_xiaoyu_valueForKey:key defaultValue:@(defaultValue)];
    return [value isKindOfClass:[NSNumber class]] ? [value boolValue] : defaultValue;
}

- (double)axs_xiaoyu_doubleForKey:(NSString *)key defaultValue:(double)defaultValue {
    id value = [self axs_xiaoyu_valueForKey:key defaultValue:@(defaultValue)];
    return [value isKindOfClass:[NSNumber class]] ? [value doubleValue] : defaultValue;
}

- (void)dealloc {
    CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                            (__bridge const void *)self);
}

@end
