#import "AxsXiaoyuLiveActivityObserver.h"
#import "AxsXiaoyuLiveActivityModule.h"

@implementation AxsXiaoyuLiveActivityObserver

- (BOOL)shouldHandleActivityItem:(id)item {
    return YES;
}

- (void)activityDidStart:(id)item {
    [self forwardItem:item ended:NO];
}

- (void)activityDidUpdate:(id)item {
    [self forwardItem:item ended:NO];
}

- (void)activityDidEnd:(id)item {
    [self forwardItem:item ended:YES];
}

- (void)activityDidDismiss:(id)item {
    [self forwardItem:item ended:YES];
}

- (void)forwardItem:(id)item ended:(BOOL)ended {
    @try {
        AxsXiaoyuLiveActivityModule *module = (AxsXiaoyuLiveActivityModule *)self.module;
        if ([module respondsToSelector:@selector(itemChanged:ended:)]) {
            [module itemChanged:item ended:ended];
        }
    } @catch (NSException *e) {
        // 兜底基类已静默忽略未实现回调；此处仅记录异常。
    }
}

@end
