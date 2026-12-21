#pragma once

// theos 自带 Preferences 头文件缺少的 PSListController / PSSpecifier 私有声明（按 iOS 15~17 Preferences 框架真实签名补齐）。
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>

@interface PSListController (AxsXiaoyuPrivate)
- (PSSpecifier *)specifierForRowAtIndexPath:(NSIndexPath *)indexPath;
- (void)setPreferenceValue:(id)value forSpecifier:(PSSpecifier *)specifier;
- (id)readPreferenceValue:(PSSpecifier *)specifier;
- (void)showValue:(id)sender;
@end

@interface PSSpecifier (AxsXiaoyuPrivate)
@property (nonatomic, copy) id value;
- (NSDictionary *)properties;
@end
