// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import "HyBidContentInfoView.h"
#import "HyBidVideoAdCacheItem.h"
#import "HyBidAd.h"
#import "HyBidEndCard.h"
#import "HyBidCustomCTAViewDelegate.h"
#import "HyBidSKOverlayDelegate.h"
#if __has_include(<HyBid/HyBid-Swift.h>)
    #import <UIKit/UIKit.h>
    #import <HyBid/HyBid-Swift.h>
#else
    #import <UIKit/UIKit.h>
    #import "HyBid-Swift.h"
#endif

@class PNLiteVASTPlayerViewController;

typedef enum {
    HyBidAdFormatBanner,
    HyBidAdFormatInterstitial,
    HyBidAdFormatRewarded
} HyBidAdFormatForVASTPlayer;

@protocol PNLiteVASTPlayerViewControllerDelegate <NSObject>

@required
- (void)vastPlayerDidFinishLoading:(PNLiteVASTPlayerViewController*)vastPlayer;
- (void)vastPlayer:(PNLiteVASTPlayerViewController*)vastPlayer didFailLoadingWithError:(NSError*)error;
- (void)vastPlayerDidStartPlaying:(PNLiteVASTPlayerViewController*)vastPlayer;
- (void)vastPlayerDidPause:(PNLiteVASTPlayerViewController*)vastPlayer;
- (void)vastPlayerDidComplete:(PNLiteVASTPlayerViewController*)vastPlayer;
- (void)vastPlayerDidOpenOffer:(PNLiteVASTPlayerViewController*)vastPlayer;
@optional
- (void)vastPlayerDidClose:(PNLiteVASTPlayerViewController*)vastPlayer;
- (void)vastPlayerDidCloseOffer:(PNLiteVASTPlayerViewController*)vastPlayer;
- (void)vastPlayerWillShowEndCard:(PNLiteVASTPlayerViewController*)vastPlayer
                  isCustomEndCard:(BOOL)isCustomEndCard
                skOverlayDelegate:(id<HyBidSKOverlayDelegate>)skOverlayDelegate
                customCTADelegate:(id<HyBidCustomCTAViewDelegate>)customCTADelegate;
- (void)vastPlayerDidShowEndCard:(PNLiteVASTPlayerViewController*)vastPlayer endcard:(HyBidEndCard*) endcard;
- (void)vastPlayerDidShowSKOverlayWithClickType:(HyBidSKOverlayAutomaticCLickType)clickType;
- (void)vastPlayerDidShowStorekitWithClickType:(HyBidStorekitAutomaticClickType)clickType;
- (void)vastPlayerDidShowAutoStorekit;
- (void)vastPlayerDidClickCustomCTAOnEndCard:(BOOL)onEndCard;
- (void)vastPlayerDidShowCustomCTA;
- (void)vastPlayerDidReplay;

@end

@interface PNLiteVASTPlayerViewController : UIViewController

@property (nonatomic, assign) NSTimeInterval loadTimeout;
@property (nonatomic, assign) BOOL canResize;
@property (nonatomic, assign) BOOL closeOnFinish;
@property (nonatomic, weak) NSObject<PNLiteVASTPlayerViewControllerDelegate> *delegate;
@property (nonatomic, strong) HyBidVideoAdCacheItem *videoAdCacheItem;
@property (nonatomic, strong) HyBidSkipOffset *skipOffset;
@property (nonatomic, weak) NSObject<HyBidCustomCTAViewDelegate> *customCTADelegate;
@property (nonatomic, weak) NSObject<HyBidSKOverlayDelegate> *skOverlayDelegate;

- (instancetype)initPlayerWithAdModel:(HyBidAd *)adModel
                         withAdFormat:(HyBidAdFormatForVASTPlayer)adFormat;
- (void)loadWithVastUrl:(NSURL*)url;
- (void)loadWithVastString:(NSString*)vast;
- (void)loadWithVideoAdCacheItem:(HyBidVideoAdCacheItem*)videoAdCacheItem;
// Loads the ad model's own cache item, else the zone's cached item, else its VAST string.
// Returns the cache item it loaded; a failed load can clear the player's own reference before this returns.
- (HyBidVideoAdCacheItem *)loadAdModel;
- (void)play;
- (void)pause;
- (void)stop;
- (void)close;
- (void)embedInParentViewController:(UIViewController *)parentViewController containerView:(UIView *)containerView;
// For the fullscreen view controller that hosts the player: an app screen presented over it pauses the ad instead of closing it (VMI-1946).
// The host passes every present through both: the first before its super call (it gives the completion to pass on), the second right after it
- (void (^)(void))hostViewController:(UIViewController *)hostViewController willPresentViewController:(UIViewController *)viewController completion:(void (^)(void))completion;
- (void)hostViewController:(UIViewController *)hostViewController didAskToPresentViewController:(UIViewController *)viewController;
- (void)hostViewControllerDidAppear:(UIViewController *)hostViewController;
- (void)hostViewControllerDidDisappear:(UIViewController *)hostViewController;

@end
