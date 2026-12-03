// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import <UIKit/UIKit.h>

@class PNLiteMRAIDModalViewController;
@class PNLiteMRAIDOrientationProperties;

@protocol PNLiteMRAIDModalViewControllerDelegate <NSObject>

- (void)mraidModalViewControllerDidRotate:(PNLiteMRAIDModalViewController *)modalViewController;
- (void)mraidModalViewControllerDidDismiss:(PNLiteMRAIDModalViewController *)modalViewController;

@end

@interface PNLiteMRAIDModalViewController : UIViewController

@property (nonatomic, weak) id<PNLiteMRAIDModalViewControllerDelegate> delegate;
@property (nonatomic, assign) BOOL willShowFeedbackScreen;
@property (nonatomic, readonly) BOOL isRepresentingForOrientation;
@property (nonatomic, readonly) BOOL isPresentingForOrientation;
@property (nonatomic, copy) void (^afterOrientationRepresent)(void);


- (id)initWithOrientationProperties:(PNLiteMRAIDOrientationProperties *)orientationProperties;
- (void)forceToOrientation:(PNLiteMRAIDOrientationProperties *)orientationProperties;

@end
