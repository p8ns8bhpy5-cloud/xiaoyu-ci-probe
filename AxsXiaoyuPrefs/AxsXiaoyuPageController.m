#import "AxsXiaoyuPageController.h"
#import "AxsXiaoyuPrefsPrivate.h"
#import "AxsXiaoyuRootListController.h"
#import "AxsXiaoyuPreferences.h"
#import <Preferences/PSSpecifier.h>
#import <UIKit/UIKit.h>

static NSString *const kAxsXiaoyuPrefsDomain = @"com.axs.xiaoyu";
static NSString *const kAxsXiaoyuPrefsChanged = @"com.axs.xiaoyu/prefs";

@interface AxsXiaoyuPageController ()
@end

@implementation AxsXiaoyuPageController

- (NSMutableArray *)specifiers {
    if (!_specifiers) {
        NSString *plist = [self.specifier propertyForKey:@"xyPlist"];
        if (plist.length == 0) plist = @"AxsXiaoyuRoot";
        _specifiers = [[self loadSpecifiersFromPlistName:plist target:self] mutableCopy];
        [self axs_decorateIconsIn:_specifiers];
        [self axs_applyTextPlaceholdersIn:_specifiers];
    }
    return _specifiers;
}

/// 链接项左侧彩色图标（样本 dsColor/dsSymbol → xyColor/xySymbol）。
- (void)axs_decorateIconsIn:(NSArray *)items {
    for (PSSpecifier *spec in items) {
        if (![spec isKindOfClass:[PSSpecifier class]]) continue;
        NSString *symbol = [spec propertyForKey:@"xySymbol"];
        NSString *colorHex = [spec propertyForKey:@"xyColor"];
        if (symbol.length == 0 || colorHex.length == 0) continue;
        UIImage *image = [AxsXiaoyuPageController axs_iconWithSymbol:symbol colorHex:colorHex];
        if (image != nil) {
            [spec setProperty:image forKey:@"xyIconImage"];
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
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightMedium];
    UIImage *base = [UIImage systemImageNamed:symbol withConfiguration:config];
    if (base == nil) return nil;
    return [AxsXiaoyuPageController axs_image:base tinted:color];
}

+ (UIImage *)axs_image:(UIImage *)image tinted:(UIColor *)color {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = image.scale;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:image.size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [color setFill];
        [image drawInRect:(CGRect){CGPointZero, image.size}];
        [image drawAtPoint:CGPointZero blendMode:kCGBlendModeDestinationIn alpha:1.0];
    }];
}

/// 文本输入框占位（样本 placeholder 键）。
- (void)axs_applyTextPlaceholdersIn:(NSArray *)items {
    for (PSSpecifier *spec in items) {
        if (![spec isKindOfClass:[PSSpecifier class]]) continue;
        NSString *placeholder = [spec propertyForKey:@"placeholder"];
        if (placeholder.length > 0 && [spec propertyForKey:@"key"] != nil) {
            [spec setProperty:placeholder forKey:@"placeholder"];
        }
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [super tableView:tableView cellForRowAtIndexPath:indexPath];
    PSSpecifier *spec = [self specifierForRowAtIndexPath:indexPath];
    UIImage *icon = [spec propertyForKey:@"xyIconImage"];
    if (icon != nil) {
        cell.imageView.image = icon;
        cell.imageView.tintColor = [UIColor clearColor];
    }
    return cell;
}

#pragma mark - 位掩码开关（edgeStyle）

- (id)edgeBit:(PSSpecifier *)specifier {
    NSInteger bit = [[specifier propertyForKey:@"xyBit"] integerValue];
    NSInteger value = [[AxsXiaoyuPageController axs_readInt:@"edgeStyle" defaultValue:0] integerValue];
    return @((value & (1 << bit)) != 0);
}

- (void)setEdgeBit:(PSSpecifier *)specifier {
    NSInteger bit = [[specifier propertyForKey:@"xyBit"] integerValue];
    // Preferences 的开关单元格在调用 set 后会重新读取 get，这里按当前值取反即可。
    BOOL on = ![[self edgeBit:specifier] boolValue];
    NSInteger value = [[AxsXiaoyuPageController axs_readInt:@"edgeStyle" defaultValue:0] integerValue];
    if (on) value |= (1 << bit); else value &= ~(1 << bit);
    [AxsXiaoyuPageController axs_writeInt:@"edgeStyle" value:value];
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

#pragma mark - 按钮动作（action 键）

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    PSSpecifier *spec = [self specifierForRowAtIndexPath:indexPath];
    NSString *action = [spec propertyForKey:@"action"];
    if ([action length] > 0) {
        SEL sel = NSSelectorFromString(action);
        if ([self respondsToSelector:sel]) {
            [tableView deselectRowAtIndexPath:indexPath animated:YES];
            ((void (*)(id, SEL))[self methodForSelector:sel])(self, sel);
            return;
        }
    }
    [super tableView:tableView didSelectRowAtIndexPath:indexPath];
}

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
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Reset All Settings?"
                                                                   message:@"Every Xiaoyu setting goes back to its default"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Reset" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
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

+ (void)axs_writeDouble:(NSString *)key value:(double)value {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)@(value), (__bridge CFStringRef)kAxsXiaoyuPrefsDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kAxsXiaoyuPrefsDomain);
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                        (__bridge CFStringRef)kAxsXiaoyuPrefsChanged, NULL, NULL, YES);
}

@end
