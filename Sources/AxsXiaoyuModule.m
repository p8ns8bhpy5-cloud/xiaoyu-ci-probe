#import "AxsXiaoyuModule.h"

@interface AxsXiaoyuModule ()
@property (nonatomic, weak, readwrite) AxsXiaoyuController *controller;
@end

@implementation AxsXiaoyuModule

- (instancetype)initWithController:(AxsXiaoyuController *)controller {
    self = [super init];
    if (self) {
        _controller = controller;
    }
    return self;
}

- (void)start {
    // 子类覆盖。
}

- (void)prefsDidChange {
    // 子类覆盖。
}

- (BOOL)wanted {
    return YES;
}

@end
