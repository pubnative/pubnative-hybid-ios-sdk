// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import <UIKit/UIKit.h>
#import "HyBidAd.h"

@interface HyBidCloseButton : UIButton

- (instancetype)initWithRootView:(UIView *)rootView action:(SEL)action target:(id)target ad:(HyBidAd *)ad;
- (instancetype)initWithRootView:(UIView *)rootView action:(SEL)action target:(id)target showSkipButton:(BOOL)showSkipButton ad:(HyBidAd *)ad;
- (instancetype)initWithRootView:(UIView *)rootView action:(SEL)action target:(id)target showSkipButton:(BOOL)showSkipButton useCustomClose:(BOOL)useCustomClose ad:(HyBidAd *)ad;
+ (CGSize)buttonSizeBasedOn:(HyBidAd *)ad;
+ (BOOL)isDefaultSize:(CGSize)size;
+ (CGSize)buttonDefaultSize;
+ (CGFloat)touchSizeBasedOn:(HyBidAd *)ad;
+ (CGFloat)initialTouchSizeBasedOn:(HyBidAd *)ad;
+ (CGRect)touchAreaForBounds:(CGRect)bounds touchSize:(CGFloat)touchSize;

@property (nonatomic, strong) NSNumber *touchSize;
// Not drawn and does nothing, but still takes the tap, so a tap where it is does not reach the ad under it.
// A hidden or see-through view lets the tap fall through (VMI-1930: the X during an SKOverlay presentation)
@property (nonatomic, assign, getter=isInert) BOOL inert;

@end
