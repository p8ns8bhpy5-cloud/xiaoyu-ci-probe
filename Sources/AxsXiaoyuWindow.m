#import "AxsXiaoyuWindow.h"
#import "AxsXiaoyuView.h"
#import "AxsXiaoyuLog.h"

@implementation AxsXiaoyuWindow

// 样本实证（DSIslandController.install 0x24ee0-0x24f68 + 取 scene 函数 0x5306c）：
//   scene = 遍历 connectedScenes：仅 UIWindowScene、screen == mainScreen；
//           activationState == 0（Unattached）的直接选中，否则取第一个；
//   scene 非空 → [[Window alloc] initWithWindowScene:scene]，为空才兜底 initWithFrame:；
//   随后 setFrame:mainScreen.bounds、setWindowLevel:1e7。
// 不要求 foregroundActive（锁屏时 SB 自身 scene 不是前台活跃态，按前台活跃选会拿不到）。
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

- (instancetype)init {
    // 样本实证：优先挂 scene（iOS 17 下不挂 scene 的 UIWindow 不会上屏），initWithFrame 仅为无 scene 时的兜底。
    UIWindowScene *scene = [AxsXiaoyuWindow axs_xiaoyu_pickScene];
    axs_xiaoyu_log(@"island window init: scene=%@ state=%ld",
                       NSStringFromClass(scene.class), (long)scene.activationState);
    self = scene ? [super initWithWindowScene:scene] : [super initWithFrame:[UIScreen mainScreen].bounds];
    if (self) {
        self.frame = [UIScreen mainScreen].bounds;
        // 样本反汇编实证：主岛窗口 setWindowLevel: 常量 1e7（install 0x24f7c），
        // 远高于锁屏层；原 UIWindowLevelStatusBar+2 在锁屏会被盖住导致锁屏不显示岛。
        self.windowLevel = 10000000.0;
        self.backgroundColor = [UIColor clearColor];
    }
    return self;
}

// 不抢键盘 / 焦点。
- (BOOL)canBecomeKeyWindow {
    return NO;
}

- (BOOL)_canBecomeKeyWindow {
    return NO;
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (self.island == nil) return nil;
    CGPoint local = [self convertPoint:point toView:self.island];
    // 岛显示时，岛内触摸一律归岛视图拦截，避免垂直滑动穿透到系统通知中心。
    if (CGRectContainsPoint(self.island.bounds, local)) {
        return self.island;
    }
    if (self.outsideTouchHandler != nil) {
        self.outsideTouchHandler();
    }
    return nil;
}

@end
