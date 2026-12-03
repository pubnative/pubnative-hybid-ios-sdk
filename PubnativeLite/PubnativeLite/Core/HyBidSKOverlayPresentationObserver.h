//
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import <Foundation/Foundation.h>

// Not public. StoreKit cannot cancel an SKOverlay presentation it accepted, so a creative
// hides its close button while one is in flight, and the overlay does not show over the app after the ad closed.
@protocol HyBidSKOverlayPresentationObserver <NSObject>

- (void)skOverlayPresentationInFlightDidChange:(BOOL)isInFlight;

@end
