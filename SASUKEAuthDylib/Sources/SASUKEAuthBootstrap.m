#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif
void SASUKEAuthStart(void);
#ifdef __cplusplus
}
#endif

// Start the gate as soon as the image is loaded. The Swift coordinator waits
// for a foreground-active UIWindowScene before presenting its overlay, so this
// also handles libraries loaded before UIApplication/UIScene finishes launch.
__attribute__((constructor))
static void SASUKEAuthAutomaticLaunch(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        SASUKEAuthStart();
    });
}
