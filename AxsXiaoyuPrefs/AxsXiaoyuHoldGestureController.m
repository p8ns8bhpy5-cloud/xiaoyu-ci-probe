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
    {"flashlight", "notchFlashlight", "Flashlight", "flashlight.on.fill", "#FF9F0A"},
    {"camera", "camera", "Camera", "camera.fill", "#636366"},
    {"screenshot", "screenshot", "Screenshot", "camera.viewfinder", "#5E5CE6"},
    {"playpause", "playpause", "Play / Pause", "playpause.fill", "#FF2D55"},
    {"clipboard", "clipboard", "Clipboard", "doc.on.clipboard.fill", "#64D2FF"},
};
static const AxsXiaoyuHoldOption kAxsXiaoyuHoldToggles[] = {
    {"lock", "lock", "Lock iPhone", "lock.fill", "#8E8E93"},
    {"lowpower", "lowpower", "Low Power Mode", "battery.25", "#FFD60A"},
    {"rotationlock", "rotationlock", "Rotation lock", "lock.rotation", "#FF453A"},
    {"controlcenter", "controlcenter", "Control Center", "switch.2", "#FFFFFF"},
    {"note", "note", "Notes", "note.text", "#FFCC00"},
};
static const AxsXiaoyuHoldOption kAxsXiaoyuHoldOpen[] = {
    {"app", "app", "Open app", "square.grid.2x2.fill", "#0A84FF"},
    {"url", "url", "Open website", "safari.fill", "#007AFF"},
    {"shortcut", "shortcut", "Run shortcut", "square.on.square", "#BF5AF2"},
};
static const AxsXiaoyuHoldOption kAxsXiaoyuHoldContacts[] = {
    {"message", "message", "Text a contact", "message.fill", "#34C759"},
    {"call", "call", "Call a contact", "phone.fill", "#30D158"},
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

        PSSpecifier *footer = [PSSpecifier preferenceSpecifierNamed:@"Hold" target:self set:nil get:nil detail:nil cell:PSGroupCell edit:nil];
        [footer setProperty:@"Hold the empty notch to do this" forKey:@"footerText"];
        [items addObject:footer];
        [items addObject:[self axs_switchForOption:NULL title:@"Nothing" symbol:@"nosign" color:@"#8E8E93" action:@"off" current:current]];

        [items addObject:[PSSpecifier preferenceSpecifierNamed:@"Quick" target:self set:nil get:nil detail:nil cell:PSGroupCell edit:nil]];
        [self axs_addOptions:kAxsXiaoyuHoldQuick count:sizeof(kAxsXiaoyuHoldQuick) / sizeof(AxsXiaoyuHoldOption) to:items current:current];

        [items addObject:[PSSpecifier preferenceSpecifierNamed:@"Toggles" target:self set:nil get:nil detail:nil cell:PSGroupCell edit:nil]];
        [self axs_addOptions:kAxsXiaoyuHoldToggles count:sizeof(kAxsXiaoyuHoldToggles) / sizeof(AxsXiaoyuHoldOption) to:items current:current];

        [items addObject:[PSSpecifier preferenceSpecifierNamed:@"Open" target:self set:nil get:nil detail:nil cell:PSGroupCell edit:nil]];
        [self axs_addOptions:kAxsXiaoyuHoldOpen count:sizeof(kAxsXiaoyuHoldOpen) / sizeof(AxsXiaoyuHoldOption) to:items current:current];
        [items addObject:[self axs_appPickerSpecifier]];
        [items addObject:[self axs_textSpecifierWithTitle:@"Website" key:@"holdURL" placeholder:@"apple.com" isURL:YES]];
        [items addObject:[self axs_textSpecifierWithTitle:@"Shortcut name" key:@"holdShortcut" placeholder:@"Add a shortcut name in Settings" isURL:NO]];

        [items addObject:[PSSpecifier preferenceSpecifierNamed:@"Contacts" target:self set:nil get:nil detail:nil cell:PSGroupCell edit:nil]];
        [self axs_addOptions:kAxsXiaoyuHoldContacts count:sizeof(kAxsXiaoyuHoldContacts) / sizeof(AxsXiaoyuHoldOption) to:items current:current];
        [items addObject:[self axs_textSpecifierWithTitle:@"Phone number" key:@"holdContact" placeholder:@"Add a phone number in Settings" isURL:NO]];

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
    PSSpecifier *spec = [PSSpecifier preferenceSpecifierNamed:@"Choose app" target:self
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
