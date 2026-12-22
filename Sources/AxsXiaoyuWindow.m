#import "AxsXiaoyuWindow.h"
#import "AxsXiaoyuIslandView.h"
#import "AxsXiaoyuLog.h"

@implementation AxsXiaoyuWindow

// 样本实证（DSIslandController.install + 取 scene 函数 0x5306c）：
//   遍历 connectedScenes：仅 UIWindowScene、screen == mainScreen；
//   activationState == 0（Unattached）的直接选中，否则取第一个；
//   scene 非空 → [[Window alloc] initWithWindowScene:scene]，为空才兜底 initWithFrame:；
//   随后 setFrame:mainScreen.bounds、setWindowLevel:1e7。
+ (nullable UIWindowScene *)axs_xiaoyu_pickScene {
    UIWindowScene *first = nil;
    UIScreen *main = [UIScreen mainScreen];
    NSSet *scenes = [UIApplication sharedApplication].connectedScenes;
    for (UIScene *scene in scenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        UIWindowScene *ws = (UIWindowScene *)scene;
        if (ws.screen != main) continue;
        if (scene.activationState == UISceneActivationStateUnattached) return ws;
        if (first == nil) first = ws;
    }
    return first;
}

// 锁屏/封面窗口（SBCoverSheetWindow 等）：锁屏显示时把主岛窗口切到它所在的 UIWindowScene，
// 否则主岛窗口留在桌面 scene 的层级里，锁屏上真机不显示但截图仍能截到。
+ (nullable UIWindow *)axs_xiaoyu_lockScreenWindow {
    UIWindow *best = nil;
    CGFloat bestLevel = -CGFLOAT_MAX;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        UIWindowScene *ws = (UIWindowScene *)scene;
        if (ws.screen != [UIScreen mainScreen]) continue;
        for (UIWindow *w in ws.windows) {
            if (w.hidden || w.alpha < 0.05) continue;
            NSString *cls = NSStringFromClass(w.class);
            if (![cls containsString:@"CoverSheet"] && ![cls containsString:@"LockScreen"] &&
                ![cls containsString:@"Wallpaper"]) continue;
            if (w.windowLevel > bestLevel) { bestLevel = w.windowLevel; best = w; }
        }
    }
    return best;
}

- (void)axs_xiaoyu_attachToSceneOfWindow:(nullable UIWindow *)target {
    UIWindowScene *scene = target.windowScene;
    if (scene == nil || scene == self.windowScene) return;
    axs_xiaoyu_log(@"island window scene switch: %@ -> %@ (via %@)",
                   NSStringFromClass(self.windowScene.class), NSStringFromClass(scene.class),
                   NSStringFromClass(target.class));
    self.windowScene = scene;
    self.frame = [UIScreen mainScreen].bounds;
    self.windowLevel = 1000000000.0;
    [self setNeedsLayout];
}

- (instancetype)init {
    UIWindowScene *scene = [AxsXiaoyuWindow axs_xiaoyu_pickScene];
    axs_xiaoyu_log(@"island window init: scene=%@ state=%ld",
                   NSStringFromClass(scene.class), (long)scene.activationState);
    self = scene ? [super initWithWindowScene:scene] : [super initWithFrame:[UIScreen mainScreen].bounds];
    if (self) {
        self.frame = [UIScreen mainScreen].bounds;
        // 锁屏 CoverSheet 等系统窗口在部分场景高于 1e7，导致真机锁屏被盖住但截图仍能截到；抬高到 1e9 确保锁屏最上层。
        self.windowLevel = 1000000000.0;
        self.backgroundColor = [UIColor clearColor];
    }
    return self;
}

- (BOOL)canBecomeKeyWindow {
    return NO;
}

- (BOOL)_canBecomeKeyWindow {
    return NO;
}

- (BOOL)_canAffectStatusBarAppearance {
    return NO;
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (self.island == nil) return nil;
    CGPoint local = [self convertPoint:point toView:self.island];
    UIView *hit = [self.island hitTest:local withEvent:event];
    if (hit != nil) return hit;
    if (self.outsideTouchHandler != nil) self.outsideTouchHandler();
    return nil;
}

@end
