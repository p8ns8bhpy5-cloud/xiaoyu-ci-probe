#import "AxsXiaoyuSafeObserver.h"

@implementation AxsXiaoyuSafeObserver

- (NSMethodSignature *)methodSignatureForSelector:(SEL)aSelector {
    NSMethodSignature *signature = [super methodSignatureForSelector:aSelector];
    if (signature != nil) {
        return signature;
    }
    // 协议要求但本类未实现的回调：返回空签名，配合空 forwardInvocation 静默忽略。
    return [NSMethodSignature signatureWithObjCTypes:"v@:"];
}

- (void)forwardInvocation:(NSInvocation *)anInvocation {
    // 静默忽略：不调用原实现、不抛 doesNotRecognizeSelector。
}

@end
