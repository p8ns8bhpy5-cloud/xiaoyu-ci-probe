#import <UIKit/UIKit.h>
#import "AxsXiaoyuConfig.h"
#import "AxsXiaoyuController.h"
#import "AxsXiaoyuLog.h"

%hook SpringBoard

- (void)applicationDidFinishLaunching:(id)application {
    %orig;
    if (![[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_isEnabled]) {
        return;
    }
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
