#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif
void SASUKEAuthStart(void);
#ifdef __cplusplus
}
#endif

// A constructor may run before UIApplication/UIScene is ready. Retry after
// launch and every time the host app becomes active instead of relying on a
// single early call.
static void TBLRequestAuthStart(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        SASUKEAuthStart();
    });
}

__attribute__((constructor))
static void TBLAuthBootstrap(void) {
    @autoreleasepool {
        NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
        [center addObserverForName:UIApplicationDidBecomeActiveNotification
                            object:nil
                             queue:NSOperationQueue.mainQueue
                        usingBlock:^(__unused NSNotification *note) {
            TBLRequestAuthStart();
        }];

        // Covers injection before UIApplication finishes launching. The Swift
        // coordinator itself waits for a foreground-active UIWindowScene.
        const int delays[] = {1, 2, 4, 8};
        for (NSUInteger i = 0; i < sizeof(delays) / sizeof(delays[0]); i++) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                         (int64_t)(delays[i] * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                TBLRequestAuthStart();
            });
        }
    }
}
