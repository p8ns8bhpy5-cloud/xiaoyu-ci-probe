#import <UIKit/UIKit.h>
#import "AxsXiaoyuConfig.h"
#import "AxsXiaoyuController.h"
#import "AxsXiaoyuLog.h"

%hook SpringBoard

- (void)applicationDidFinishLaunching:(id)application {
    %orig;
    // 不论 Enabled 当前值都启动控制器：开关状态由每次渲染/模块事件实时读取，面板拨动后立即生效。
    axs_xiaoyu_log(@"SB didFinishLaunching: enabled=%d", [[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_isEnabled] ? 1 : 0);
    // 延迟到主线程启动，确保 SB 类与场景就绪；控制器内部再做一次主线程派发。
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        @try {
            [[AxsXiaoyuController sharedController] start];
        } @catch (NSException *e) {
            axs_xiaoyu_log(@"controller start exception: %@", e.reason);
        }
    });
}

%end

%ctor {
    @autoreleasepool {
        // 读者加载快照，从不写默认偏好。
        [AxsXiaoyuConfig axs_xiaoyu_shared];
    }
}
