//
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import "SceneDelegate.h"
#import "AppDelegate.h"

@implementation SceneDelegate

- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)connectionOptions {
    // UIKit creates self.window from UISceneStoryboardFile but only shows it after this method returns,
    // so make it visible now for the QA config alert presented below.
    [self.window makeKeyAndVisible];

    AppDelegate *appDelegate = (AppDelegate *)[UIApplication sharedApplication].delegate;
    // TODO: VMI-1772 Remove once the SDK finds its window through UIWindowScene.
    // HyBidAdView (sticky banner) still reads UIApplication.delegate.window and never shows without this.
    appDelegate.window = self.window;
    [appDelegate configureInitialFlowForWindow:self.window];
}

@end
