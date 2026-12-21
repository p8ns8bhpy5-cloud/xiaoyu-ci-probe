#import "AxsXiaoyuPageController.h"
#import "AxsXiaoyuPrefsPrivate.h"
#import "AxsXiaoyuRootListController.h"
#import "AxsXiaoyuPreferences.h"
#import <Preferences/PSSpecifier.h>
#import <UIKit/UIKit.h>

static NSString *const kAxsXiaoyuPrefsDomain = @"com.axs.xiaoyu";
static NSString *const kAxsXiaoyuPrefsChanged = @"com.axs.xiaoyu/prefs";

@implementation AxsXiaoyuPageController

- (NSMutableArray *)specifiers {
    if (!_specifiers) {
        // 样本键名：dsPlist；根页面（无 specifier）默认加载 Root。
        NSString *plist = [self.specifier propertyForKey:@"dsPlist"];
        if (plist.length == 0) plist = @"Root";
        NSBundle *bundle = [NSBundle bundleForClass:[self class]];
        _specifiers = [[self loadSpecifiersFromPlistName:plist target:self bundle:bundle] mutableCopy];
        if (_specifiers == nil) _specifiers = [NSMutableArray array];
        [self axs_decorateIconsIn:_specifiers];
    }
    return _specifiers;
}

// 链接项左侧彩色图标（样本键名：dsColor / dsSymbol → specifier 的 iconImage）。
- (void)axs_decorateIconsIn:(NSArray *)items {
    for (PSSpecifier *spec in items) {
        if (![spec isKindOfClass:[PSSpecifier class]]) continue;
        NSString *symbol = [spec propertyForKey:@"dsSymbol"];
        NSString *colorHex = [spec propertyForKey:@"dsColor"];
        if (symbol.length == 0 || colorHex.length == 0) continue;
        UIImage *image = [AxsXiaoyuPageController axs_iconWithSymbol:symbol colorHex:colorHex];
        if (image != nil) {
            [spec setProperty:image forKey:@"iconImage"];
        }
    }
}

+ (UIImage *)axs_iconWithSymbol:(NSString *)symbol colorHex:(NSString *)hex {
    UIColor *color = [UIColor colorWithRed:0.5 green:0.5 blue:0.5 alpha:1.0];
    if ([hex hasPrefix:@"#"] && hex.length == 7) {
        unsigned rgb = 0;
        [[NSScanner scannerWithString:[hex substringFromIndex:1]] scanHexInt:&rgb];
        color = [UIColor colorWithRed:((rgb >> 16) & 0xff) / 255.0
                               green:((rgb >> 8) & 0xff) / 255.0
                                blue:(rgb & 0xff) / 255.0 alpha:1.0];
    }
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:22 weight:UIImageSymbolWeightMedium];
    UIImage *base = [UIImage systemImageNamed:symbol withConfiguration:config];
    if (base == nil) return nil;
    return [base imageWithTintColor:color renderingMode:UIImageRenderingModeAlwaysOriginal];
}

// 所有控件（含滑杆/分段）写入后统一同步 cfprefsd 并补发通知，保证 SpringBoard 立即重载尺寸等参数。
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    [super setPreferenceValue:value specifier:specifier];
    NSString *domain = [specifier propertyForKey:@"defaults"];
    NSNumber *num = [value isKindOfClass:[NSNumber class]] ? value : nil;
    NSString *key = [specifier propertyForKey:@"key"];
    // 滑杆/分段/开关都自己落盘一次（文件 + cfprefsd + 通知），不依赖 Preferences 进程的异步写盘。
    if (key.length > 0 && num != nil) {
        axs_xiaoyu_writePreference(key, num, NULL);
    }
    if (domain.length > 0) CFPreferencesAppSynchronize((__bridge CFStringRef)domain);
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                        (__bridge CFStringRef)kAxsXiaoyuPrefsChanged, NULL, NULL, true);
}

#pragma mark - 位掩码开关（edgeStyle / dsBit）

- (id)edgeBit:(PSSpecifier *)specifier {
    NSInteger bit = [[specifier propertyForKey:@"dsBit"] integerValue];
    NSInteger value = [[AxsXiaoyuPageController axs_readInt:@"edgeStyle" defaultValue:0] integerValue];
    return @((value & (1 << bit)) != 0);
}

- (void)setEdgeBit:(id)value specifier:(PSSpecifier *)specifier {
    NSInteger bit = [[specifier propertyForKey:@"dsBit"] integerValue];
    BOOL on = [value isKindOfClass:[NSNumber class]] ? [value boolValue] : NO;
    NSInteger current = [[AxsXiaoyuPageController axs_readInt:@"edgeStyle" defaultValue:0] integerValue];
    if (on) current |= (1 << bit); else current &= ~(1 << bit);
    [AxsXiaoyuPageController axs_writeInt:@"edgeStyle" value:current];
}

+ (id)axs_readInt:(NSString *)key defaultValue:(NSInteger)def {
    id v = (__bridge id)CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kAxsXiaoyuPrefsDomain);
    if ([v isKindOfClass:[NSNumber class]]) return v;
    return @(def);
}

+ (void)axs_writeInt:(NSString *)key value:(NSInteger)value {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)@(value), (__bridge CFStringRef)kAxsXiaoyuPrefsDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kAxsXiaoyuPrefsDomain);
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                        (__bridge CFStringRef)kAxsXiaoyuPrefsChanged, NULL, NULL, YES);
}

+ (void)axs_writeDouble:(NSString *)key value:(double)value {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)@(value), (__bridge CFStringRef)kAxsXiaoyuPrefsDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kAxsXiaoyuPrefsDomain);
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                        (__bridge CFStringRef)kAxsXiaoyuPrefsChanged, NULL, NULL, YES);
}

#pragma mark - 状态信息

// 样本：Experimental.plist 的 “Actual build version” 行（get: buildVersion:）。
- (id)buildVersion:(PSSpecifier *)specifier {
    NSString *version = [[NSBundle bundleForClass:[self class]] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    return version.length > 0 ? version : @"5.2.0";
}

#pragma mark - 按钮动作（action 键，由 Preferences 原生分发到 target 的 selector）

- (void)calibrate {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                        CFSTR("com.axs.xiaoyu/calibrate"), NULL, NULL, YES);
}

- (void)resetCalibration {
    [AxsXiaoyuPageController axs_writeDouble:@"notchWidthOffset" value:0.0];
    [AxsXiaoyuPageController axs_writeDouble:@"notchHeightOffset" value:0.0];
    [AxsXiaoyuPageController axs_writeDouble:@"notchRoundness" value:1.0];
}

- (void)resetAllSettings {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"重置所有设置？"
                                                                   message:@"小雨的所有设置都会恢复为默认值"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"重置" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        CFArrayRef keys = CFPreferencesCopyKeyList((__bridge CFStringRef)kAxsXiaoyuPrefsDomain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        if (keys != NULL) {
            CFPreferencesSetMultiple(NULL, keys, (__bridge CFStringRef)kAxsXiaoyuPrefsDomain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
            CFPreferencesAppSynchronize((__bridge CFStringRef)kAxsXiaoyuPrefsDomain);
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                                (__bridge CFStringRef)kAxsXiaoyuPrefsChanged, NULL, NULL, YES);
        }
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showWhatsNewPopup {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                        CFSTR("com.axs.xiaoyu/popup.whatsnew"), NULL, NULL, YES);
}

- (void)checkForUpdatesNow {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                        CFSTR("com.axs.xiaoyu/updatecheck"), NULL, NULL, YES);
}

- (void)previewUpdateAlert {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                        CFSTR("com.axs.xiaoyu/updatepreview"), NULL, NULL, YES);
}

- (void)copyDiagnostics {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                        CFSTR("com.axs.xiaoyu/diagnose"), NULL, NULL, YES);
}

- (void)showTestPopup {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                        CFSTR("com.axs.xiaoyu/testpopup"), NULL, NULL, YES);
}

@end