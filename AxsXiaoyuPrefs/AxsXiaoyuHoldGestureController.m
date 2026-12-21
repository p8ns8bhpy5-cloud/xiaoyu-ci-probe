#import "AxsXiaoyuHoldGestureController.h"
#import "AxsXiaoyuPrefsPrivate.h"
#import "AxsXiaoyuAppPickerController.h"
#import <Preferences/PSSpecifier.h>
#import <Preferences/PSListController.h>
#import <UIKit/UIKit.h>

// 动作定义（顺序与分组按样本字符串表：Quick / Toggles / Open / Contacts）。
// action → holdAction 取值；key = "hold." + action；symbol/color 为样本面板图标。
typedef struct {
    const char *action;
    const char *value;
    const char *title;
    const char *symbol;
    const char *color;
} AxsXiaoyuHoldOption;

static const AxsXiaoyuHoldOption kAxsXiaoyuHoldQuick[] = {
    {"flashlight", "notchFlashlight", "手电筒", "flashlight.on.fill", "#FF9F0A"},
    {"camera", "camera", "相机", "camera.fill", "#636366"},
    {"screenshot", "screenshot", "截图", "camera.viewfinder", "#5E5CE6"},
    {"playpause", "playpause", "播放 / 暂停", "playpause.fill", "#FF2D55"},
    {"clipboard", "clipboard", "剪贴板", "doc.on.clipboard.fill", "#64D2FF"},
};
static const AxsXiaoyuHoldOption kAxsXiaoyuHoldToggles[] = {
    {"lock", "lock", "锁定 iPhone", "lock.fill", "#8E8E93"},
    {"lowpower", "lowpower", "低电量模式", "battery.25", "#FFD60A"},
    {"rotationlock", "rotationlock", "旋转锁定", "lock.rotation", "#FF453A"},
    {"controlcenter", "controlcenter", "控制中心", "switch.2", "#FFFFFF"},
    {"note", "note", "备忘录", "note.text", "#FFCC00"},
};
static const AxsXiaoyuHoldOption kAxsXiaoyuHoldOpen[] = {
    {"app", "app", "打开应用", "square.grid.2x2.fill", "#0A84FF"},
    {"url", "url", "打开网站", "safari.fill", "#007AFF"},
    {"shortcut", "shortcut", "运行快捷指令", "square.on.square", "#BF5AF2"},
};
static const AxsXiaoyuHoldOption kAxsXiaoyuHoldContacts[] = {
    {"message", "message", "给联系人发信息", "message.fill", "#34C759"},
    {"call", "call", "给联系人打电话", "phone.fill", "#30D158"},
};

static NSString *const kAxsXiaoyuDomain = @"com.axs.xiaoyu";
static NSString *const kAxsXiaoyuPrefsChanged = @"com.axs.xiaoyu/prefs";

@implementation AxsXiaoyuHoldGestureController {
    NSMutableDictionary<NSString *, PSSpecifier *> *_optionSpecs;
}

- (NSMutableArray *)specifiers {
    if (!_specifiers) {
        _optionSpecs = [NSMutableDictionary dictionary];
        NSMutableArray *items = [NSMutableArray array];
        NSString *current = [self axs_currentAction];

        PSSpecifier *footer = [PSSpecifier preferenceSpecifierNamed:@"长按" target:self set:nil get:nil detail:nil cell:PSGroupCell edit:nil];
        [footer setProperty:@"长按空闲刘海时执行此操作" forKey:@"footerText"];
        [items addObject:footer];
        [items addObject:[self axs_switchForOption:NULL title:@"无" symbol:@"nosign" color:@"#8E8E93" action:@"off" current:current]];

        [items addObject:[PSSpecifier preferenceSpecifierNamed:@"快捷操作" target:self set:nil get:nil detail:nil cell:PSGroupCell edit:nil]];
        [self axs_addOptions:kAxsXiaoyuHoldQuick count:sizeof(kAxsXiaoyuHoldQuick) / sizeof(AxsXiaoyuHoldOption) to:items current:current];

        [items addObject:[PSSpecifier preferenceSpecifierNamed:@"开关切换" target:self set:nil get:nil detail:nil cell:PSGroupCell edit:nil]];
        [self axs_addOptions:kAxsXiaoyuHoldToggles count:sizeof(kAxsXiaoyuHoldToggles) / sizeof(AxsXiaoyuHoldOption) to:items current:current];

        [items addObject:[PSSpecifier preferenceSpecifierNamed:@"打开" target:self set:nil get:nil detail:nil cell:PSGroupCell edit:nil]];
        [self axs_addOptions:kAxsXiaoyuHoldOpen count:sizeof(kAxsXiaoyuHoldOpen) / sizeof(AxsXiaoyuHoldOption) to:items current:current];
        [items addObject:[self axs_appPickerSpecifier]];
        [items addObject:[self axs_textSpecifierWithTitle:@"网站" key:@"holdURL" placeholder:@"apple.com" isURL:YES]];
        [items addObject:[self axs_textSpecifierWithTitle:@"快捷指令名称" key:@"holdShortcut" placeholder:@"在设置中填写快捷指令名称" isURL:NO]];

        [items addObject:[PSSpecifier preferenceSpecifierNamed:@"联系人" target:self set:nil get:nil detail:nil cell:PSGroupCell edit:nil]];
        [self axs_addOptions:kAxsXiaoyuHoldContacts count:sizeof(kAxsXiaoyuHoldContacts) / sizeof(AxsXiaoyuHoldOption) to:items current:current];
        [items addObject:[self axs_textSpecifierWithTitle:@"电话号码" key:@"holdContact" placeholder:@"在设置中填写电话号码" isURL:NO]];

        _specifiers = items;
    }
    return _specifiers;
}

- (NSString *)axs_currentAction {
    id v = (__bridge id)CFPreferencesCopyAppValue(CFSTR("holdAction"), (__bridge CFStringRef)kAxsXiaoyuDomain);
    return [v isKindOfClass:[NSString class]] ? v : @"off";
}

- (PSSpecifier *)axs_switchForOption:(const char *)opt title:(NSString *)title symbol:(NSString *)symbol color:(NSString *)color action:(NSString *)action current:(NSString *)current {
    PSSpecifier *spec = [PSSpecifier preferenceSpecifierNamed:title target:self
                                                          set:nil get:nil detail:nil cell:PSSwitchCell edit:nil];
    NSString *key = opt != NULL ? [NSString stringWithFormat:@"hold.%s", opt] : @"hold.nothing";
    [spec setProperty:key forKey:@"key"];
    [spec setProperty:kAxsXiaoyuDomain forKey:@"defaults"];
    [spec setProperty:@([action isEqualToString:current]) forKey:@"default"];
    [spec setProperty:action forKey:@"dsAction"];
    [spec setProperty:[AxsXiaoyuPageController axs_iconWithSymbol:symbol colorHex:color] forKey:@"iconImage"];
    _optionSpecs[action] = spec;
    return spec;
}

- (void)axs_addOptions:(const AxsXiaoyuHoldOption *)opts count:(NSUInteger)count to:(NSMutableArray *)items current:(NSString *)current {
    for (NSUInteger i = 0; i < count; i++) {
        AxsXiaoyuHoldOption o = opts[i];
        [items addObject:[self axs_switchForOption:o.action title:[NSString stringWithUTF8String:o.title]
                                             symbol:[NSString stringWithUTF8String:o.symbol]
                                              color:[NSString stringWithUTF8String:o.color]
                                            action:[NSString stringWithUTF8String:o.value] current:current]];
    }
}

- (PSSpecifier *)axs_textSpecifierWithTitle:(NSString *)title key:(NSString *)key placeholder:(NSString *)placeholder isURL:(BOOL)isURL {
    PSSpecifier *spec = [PSSpecifier preferenceSpecifierNamed:title target:self set:nil get:nil detail:nil cell:PSEditTextCell edit:nil];
    [spec setProperty:key forKey:@"key"];
    [spec setProperty:kAxsXiaoyuDomain forKey:@"defaults"];
    [spec setProperty:placeholder forKey:@"placeholder"];
    [spec setProperty:@(YES) forKey:@"noAutoCorrect"];
    [spec setProperty:@(isURL) forKey:@"isURL"];
    [spec setProperty:@(!isURL) forKey:@"isNumeric"];
    return spec;
}

- (PSSpecifier *)axs_appPickerSpecifier {
    PSSpecifier *spec = [PSSpecifier preferenceSpecifierNamed:@"选择应用" target:self
                                                          set:nil get:nil detail:[AxsXiaoyuAppPickerController class] cell:PSLinkCell edit:nil];
    [spec setProperty:@"appPicker" forKey:@"id"];
    return spec;
}

/// 开关写入：保证单选；关闭当前动作则回到 Nothing。
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    NSString *action = [specifier propertyForKey:@"dsAction"];
    if ([key hasPrefix:@"hold."] && action != nil) {
        BOOL on = [value isKindOfClass:[NSNumber class]] ? [value boolValue] : NO;
        NSString *target = on ? action : @"off";
        CFPreferencesSetAppValue(CFSTR("holdAction"), (__bridge CFStringRef)target, (__bridge CFStringRef)kAxsXiaoyuDomain);
        for (NSString *a in _optionSpecs) {
            NSString *k = [_optionSpecs[a] propertyForKey:@"key"];
            CFPreferencesSetAppValue((__bridge CFStringRef)k, (__bridge CFPropertyListRef)@([a isEqualToString:target]), (__bridge CFStringRef)kAxsXiaoyuDomain);
        }
        CFPreferencesAppSynchronize((__bridge CFStringRef)kAxsXiaoyuDomain);
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                            (__bridge CFStringRef)kAxsXiaoyuPrefsChanged, NULL, NULL, YES);
        [self reloadSpecifiers];
        return;
    }
    [super setPreferenceValue:value specifier:specifier];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                        (__bridge CFStringRef)kAxsXiaoyuPrefsChanged, NULL, NULL, YES);
}

@end
