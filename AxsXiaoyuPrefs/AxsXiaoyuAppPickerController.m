#import "AxsXiaoyuAppPickerController.h"
#import <Preferences/PSSpecifier.h>
#import <UIKit/UIKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import "AxsXiaoyuPrefsPrivate.h"

// LSApplicationWorkspace 的最小私有接口声明（运行时按类名取，不存在时不崩溃）。
@interface NSObject (AxsXiaoyuLSApplicationWorkspace)
+ (id)defaultWorkspace;
- (NSArray *)allInstalledApplications;
- (id)iconForApplicationIdentifier:(NSString *)identifier;
@end

@interface NSObject (AxsXiaoyuLSApplicationProxy)
- (NSString *)applicationIdentifier;
- (NSString *)localizedName;
- (NSArray *)appTags;
@end

static NSString *const kAxsXiaoyuDomain = @"com.axs.xiaoyu";
static NSString *const kAxsXiaoyuPrefsChanged = @"com.axs.xiaoyu/prefs";

@implementation AxsXiaoyuAppPickerController

- (NSMutableArray *)specifiers {
    if (!_specifiers) {
        NSMutableArray *items = [NSMutableArray array];
        [items addObject:[PSSpecifier preferenceSpecifierNamed:@"Choose app" target:self set:nil get:nil detail:nil cell:PSGroupCell edit:nil]];
        NSString *chosen = [self axs_readString:@"holdApp"];
        Class wsClass = NSClassFromString(@"LSApplicationWorkspace");
        NSMutableArray<NSDictionary *> *apps = [NSMutableArray array];
        @try {
            id workspace = [wsClass performSelector:NSSelectorFromString(@"defaultWorkspace")];
            NSArray *list = [workspace performSelector:NSSelectorFromString(@"allInstalledApplications")];
            for (id app in list) {
                @try {
                    if (![app respondsToSelector:NSSelectorFromString(@"applicationIdentifier")]) continue;
                    NSArray *tags = [app respondsToSelector:NSSelectorFromString(@"appTags")] ? [app performSelector:NSSelectorFromString(@"appTags")] : nil;
                    // 跳过隐藏项（样本按 appTags 含 hidden 过滤）。
                    if ([tags containsObject:@"hidden"]) continue;
                    NSString *bundle = [app performSelector:NSSelectorFromString(@"applicationIdentifier")];
                    NSString *name = [app respondsToSelector:NSSelectorFromString(@"localizedName")] ? [app performSelector:NSSelectorFromString(@"localizedName")] : bundle;
                    if (bundle.length == 0) continue;
                    [apps addObject:@{@"bundle": bundle, @"name": name ?: bundle}];
                } @catch (NSException *e) {
                }
            }
        } @catch (NSException *e) {
        }
        [apps sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]];
        }];
        for (NSDictionary *app in apps) {
            PSSpecifier *spec = [PSSpecifier preferenceSpecifierNamed:app[@"name"] target:self
                                                                 set:nil get:nil detail:nil cell:PSListItemCell edit:nil];
            [spec setProperty:app[@"bundle"] forKey:@"xyBundle"];
            [spec setProperty:app[@"bundle"] forKey:@"key"];
            [spec setProperty:kAxsXiaoyuDomain forKey:@"defaults"];
            [spec setProperty:app[@"name"] forKey:@"xyChosen"];
            [spec setProperty:@([app[@"bundle"] isEqualToString:chosen]) forKey:@"default"];
            [spec setProperty:[self axs_iconForBundle:app[@"bundle"]] forKey:@"iconImage"];
            [items addObject:spec];
        }
        _specifiers = items;
    }
    return _specifiers;
}

- (UIImage *)axs_iconForBundle:(NSString *)bundle {
    @try {
        Class wsClass = NSClassFromString(@"LSApplicationWorkspace");
        id workspace = [wsClass performSelector:NSSelectorFromString(@"defaultWorkspace")];
        id icon = [workspace performSelector:NSSelectorFromString(@"iconForApplicationIdentifier:") withObject:bundle];
        return [icon isKindOfClass:[UIImage class]] ? icon : nil;
    } @catch (NSException *e) {
        return nil;
    }
}

- (NSString *)axs_readString:(NSString *)key {
    id v = (__bridge id)CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kAxsXiaoyuDomain);
    return [v isKindOfClass:[NSString class]] ? v : @"";
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    PSSpecifier *spec = [self specifierForRowAtIndexPath:indexPath];
    NSString *bundle = [spec propertyForKey:@"xyBundle"];
    if (bundle != nil) {
        CFPreferencesSetAppValue(CFSTR("holdApp"), (__bridge CFStringRef)bundle, (__bridge CFStringRef)kAxsXiaoyuDomain);
        CFPreferencesAppSynchronize((__bridge CFStringRef)kAxsXiaoyuDomain);
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                            (__bridge CFStringRef)kAxsXiaoyuPrefsChanged, NULL, NULL, YES);
    }
    [super tableView:tableView didSelectRowAtIndexPath:indexPath];
}

@end
