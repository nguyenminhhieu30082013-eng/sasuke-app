#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif
void SASUKEAuthStart(void);
#ifdef __cplusplus
}
#endif

// Runs when the dylib is loaded into the host app. Wait until UIKit reports
// the app is active before presenting the KEY gate.
__attribute__((constructor))
static void SASUKEAuthAutomaticLaunch(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
        if ([UIApplication sharedApplication].applicationState == UIApplicationStateActive) {
            SASUKEAuthStart();
            return;
        }

        __block id observer = nil;
        observer = [center addObserverForName:UIApplicationDidBecomeActiveNotification
                                       object:nil
                                        queue:[NSOperationQueue mainQueue]
                                   usingBlock:^(__unused NSNotification *note) {
            [center removeObserver:observer];
            observer = nil;
            SASUKEAuthStart();
        }];
    });
}
