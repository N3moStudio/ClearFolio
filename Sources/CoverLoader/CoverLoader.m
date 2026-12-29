#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

extern void CoverShell_Bootstrap(void);
extern void CoverShell_HandleShake(void);

@implementation UIWindow (PageFineCoverShake)

+ (void)pf_installShakeSwizzle {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Method original = class_getInstanceMethod(self, @selector(motionEnded:withEvent:));
        Method swizzled = class_getInstanceMethod(self, @selector(pf_motionEnded:withEvent:));
        if (original && swizzled) {
            method_exchangeImplementations(original, swizzled);
        }
    });
}

- (void)pf_motionEnded:(UIEventSubtype)motion withEvent:(UIEvent *)event {
    [self pf_motionEnded:motion withEvent:event];
    if (motion == UIEventSubtypeMotionShake) {
        CoverShell_HandleShake();
    }
}

@end

__attribute__((constructor, used))
static void PageFineCoverInit(void) {
    [UIWindow pf_installShakeSwizzle];

    [[NSNotificationCenter defaultCenter]
        addObserverForName:UIApplicationDidFinishLaunchingNotification
                    object:nil
                     queue:[NSOperationQueue mainQueue]
                usingBlock:^(__unused NSNotification *note) {
                    CoverShell_Bootstrap();
                }];

    dispatch_async(dispatch_get_main_queue(), ^{
        CoverShell_Bootstrap();
    });
}
