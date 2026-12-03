// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import "HyBidNativeAd.h"
#import "PNLiteAsset.h"
#import "HyBidDataModel.h"
#import "PNLiteTrackingManager.h"
#import "PNLiteImpressionTracker.h"
#import "HyBidSkAdNetworkModel.h"
#import "HyBidAdImpression.h"
#import "UIApplication+PNLiteTopViewController.h"
#import "HyBidURLDriller.h"
#import "HyBidJSBeaconLoader.h"
#import "HyBid.h"
#import "HyBidSKAdNetworkParameter.h"
#import "HyBidCustomClickUtil.h"
#import "HyBidStoreKitUtils.h"
#import "HyBidDeeplinkHandler.h"
#import "PNLiteData.h"
#import "HyBidNativeAd+Internal.h"

#if __has_include(<HyBid/HyBid-Swift.h>)
    #import <UIKit/UIKit.h>
    #import <HyBid/HyBid-Swift.h>
#else
    #import <UIKit/UIKit.h>
    #import "HyBid-Swift.h"
#endif

NSString * const PNLiteNativeAdBeaconImpression = @"impression";
NSString * const PNLiteNativeAdBeaconClick = @"click";

@interface HyBidNativeAd () <PNLiteImpressionTrackerDelegate, HyBidContentInfoViewDelegate, HyBidURLDrillerDelegate, HyBidInterruptionDelegate, PercentVisibleDelegate>

@property (nonatomic, strong) PNLiteImpressionTracker *impressionTracker;
@property (nonatomic, strong) NSDictionary *trackingExtras;
@property (nonatomic, strong) NSMutableDictionary *fetchedAssets;
@property (nonatomic, strong) NSArray *clickableViews;
@property (nonatomic, strong) NSMutableArray<UITapGestureRecognizer *> *tapRecognizers;
@property (nonatomic, strong) UIImageView *bannerImageView;
@property (nonatomic, weak) NSObject<HyBidNativeAdDelegate> *delegate;
@property (nonatomic, weak) NSObject<HyBidNativeAdFetchDelegate> *fetchDelegate;
@property (atomic, assign) BOOL isImpressionConfirmed;
@property (nonatomic, weak) UIView *impressionView;
@property (nonatomic, assign) NSInteger remainingFetchableAssets;
@property (nonatomic, strong) HyBidNativeAdRenderer *renderer;
@property (nonatomic, strong) NSMutableDictionary *sessionReportingProperties;
@property (nonatomic, strong) HyBidAdAttributionCustomClickAdsWrapper* aakCustomClickAd;

@end

@implementation HyBidNativeAd

@synthesize contentInfo = _contentInfo;

- (void)dealloc {
    [HyBidNativeAd stopOMIDAdSession:_omidAdSession withViewabilityAdSession:_viewabilityAdSession];
    self.ad = nil;
    self.renderer = nil;
    self.trackingExtras = nil;
    self.fetchedAssets = nil;
    [self stopTrackingClicks];
    self.tapRecognizers = nil;
    self.clickableViews = nil;
    [self.impressionTracker clear];
    self.impressionTracker = nil;
    self.bannerImageView = nil;
    self.delegate = nil;
    self.fetchDelegate = nil;
    self.sessionReportingProperties = nil;
    self.aakCustomClickAd = nil;
    [[HyBidInterruptionHandler shared] deactivateContext:HyBidAdContextNativeAd];
}

#pragma mark HyBidNativeAd

- (instancetype)initWithAd:(HyBidAd *)ad {
    self = [super init];
    if (self) {
        self.ad = ad;
        self.sessionReportingProperties = [NSMutableDictionary new];
        [[HyBidInterruptionHandler shared] activateContext:HyBidAdContextNativeAd with:self];
        self.aakCustomClickAd = [[HyBidAdAttributionCustomClickAdsWrapper alloc] initWithAd:self.ad
                                                                                   adFormat:HyBidReportingAdFormat.NATIVE];
        self.viewabilityAdSession = [HyBidViewabilityNativeAdSession sharedInstance];
    }
    return self;
}

- (NSString *)title {
    NSString *result = nil;
    if (self.ad.isUsingOpenRTB) {
        HyBidOpenRTBDataModel *data = [self.ad openRTBAssetDataWithType:PNLiteAsset.title];
        if (data) {
            result = data.text;
        }
    } else {
        HyBidDataModel *data = [self.ad assetDataWithType:PNLiteAsset.title];
        if (data) {
            result = data.text;
        }
    }
    return result;
}

- (NSString *)body {
    NSString *result = nil;
    if (self.ad.isUsingOpenRTB) {
        HyBidOpenRTBDataModel *data = [self.ad openRTBAssetDataWithType:PNLiteAsset.body];
        if (data) {
            result = data.text;
        }
    } else {
        HyBidDataModel *data = [self.ad assetDataWithType:PNLiteAsset.body];
        if (data) {
            result = data.text;
        }
    }
    return result;
}

- (NSString *)callToActionTitle {
    NSString *result = nil;
    if (self.ad.isUsingOpenRTB) {
        HyBidOpenRTBDataModel *data = [self.ad openRTBAssetDataWithType:PNLiteAsset.callToAction];
        if (data) {
            result = data.text;
        }
    } else {
        HyBidDataModel *data = [self.ad assetDataWithType:PNLiteAsset.callToAction];
        if (data) {
            result = data.text;
        }
    }
    return result;
}

- (NSString *)iconUrl {
    NSString *result = nil;
    if (self.ad.isUsingOpenRTB) {
        HyBidOpenRTBDataModel *data = [self.ad openRTBAssetDataWithType:PNLiteAsset.icon];
        if (data) {
            result = data.url;
        }
    } else {
        HyBidDataModel *data = [self.ad assetDataWithType:PNLiteAsset.icon];
        if (data) {
            result = data.url;
        }
    }
    return result;
}

- (NSString *)bannerUrl {
    NSString *result = nil;
    if (self.ad.isUsingOpenRTB) {
        HyBidOpenRTBDataModel *data = [self.ad openRTBAssetDataWithType:PNLiteAsset.banner];
        if (data) {
            result = data.url;
        }
    } else {
        HyBidDataModel *data = [self.ad assetDataWithType:PNLiteAsset.banner];
        if (data) {
            result = data.url;
        }
    }
    return result;
}

- (NSString *)clickUrl {
    NSString *result = nil;
    NSString *URLString = self.ad.link;
    if (URLString) {
        NSURL *clickURL = [NSURL URLWithString:URLString];
        result = [self injectExtrasWithUrl:clickURL].absoluteString;
    }
    return result;
}

- (NSNumber *)rating {
    NSNumber *result = nil;
    if (self.ad.isUsingOpenRTB) {
        HyBidOpenRTBDataModel *data = [self.ad openRTBAssetDataWithType:PNLiteAsset.rating];
        if (data) {
            result = data.number;
        }
    } else {
        HyBidDataModel *data = [self.ad assetDataWithType:PNLiteAsset.rating];
        if (data) {
            result = data.number;
        }
    }
    return result;
}

- (UIView *)banner {
    if (!self.bannerImageView) {
        if(self.bannerUrl && self.bannerUrl.length > 0) {
            NSData *bannerData = self.fetchedAssets[self.bannerUrl];
            if(bannerData && bannerData.length > 0) {
                UIImage *bannerImage = [UIImage imageWithData:bannerData];
                if(bannerImage) {
                    self.bannerImageView = [[UIImageView alloc] initWithImage:bannerImage];
                    self.bannerImageView.contentMode = UIViewContentModeScaleAspectFit;
                }
            }
        }
    }
    return self.bannerImageView;
}

- (UIImage *)bannerImage {
    UIImage *image = nil;
    if(self.bannerUrl && self.bannerUrl.length > 0) {
        NSData *bannerData = self.fetchedAssets[self.bannerUrl];
        if(bannerData && bannerData.length > 0) {
            image = [UIImage imageWithData:bannerData];
        }
    }
    return image;
}

- (UIImage *)icon {
    UIImage *result = nil;
    if(self.iconUrl && self.iconUrl.length > 0) {
        NSData *imageData = self.fetchedAssets[self.iconUrl];
        if(imageData && imageData.length > 0) {
            result = [UIImage imageWithData:imageData];
        }
    }
    return result;
}

- (HyBidContentInfoView *)contentInfo {
    if (!_contentInfo && self.ad) {
        _contentInfo = self.ad.contentInfo;
        [self addContentInfoObstructionToOMIDAdSession:self.omidAdSession];
    }
    return _contentInfo;
}

- (HyBidSkAdNetworkModel *)skAdNetworkModel {
    HyBidSkAdNetworkModel *result = nil;
    if (self.ad) {
        result = [self.ad getSkAdNetworkModel];
    }
    return result;
}

- (HyBidSkAdNetworkModel *)openRTBSkAdNetworkModel {
     HyBidSkAdNetworkModel *result = nil;
     if (self.ad) {
         result = [self.ad getOpenRTBSkAdNetworkModel];
     }
     return result;
 }

- (void)addSessionReportingProperties:(NSMutableDictionary *)reportingDictionary {
    if (self.ad.zoneID != nil && self.ad.zoneID.length > 0){
        [reportingDictionary setObject:self.ad.zoneID forKey:HyBidReportingCommon.ZONE_ID];
    }
    NSDictionary *impressionCounter = [[HyBidSessionManager sharedInstance] safeImpressionCounter];
    if (impressionCounter != nil) {
        [reportingDictionary setObject:impressionCounter forKey:HyBidReportingCommon.IMPRESSION_SESSION_COUNT];
    }
    NSString *sessionDuration = [[NSUserDefaults standardUserDefaults] stringForKey:HyBidReportingCommon.SESSION_DURATION];
    if (sessionDuration != nil) {
        [reportingDictionary setObject:sessionDuration forKey:HyBidReportingCommon.SESSION_DURATION];
    }
    if ([[HyBidSessionManager sharedInstance] getAgeOfApp] != nil){
        [reportingDictionary setObject:[[HyBidSessionManager sharedInstance] getAgeOfApp] forKey: HyBidReportingCommon.AGE_OF_APP];
    }
}

- (void)reportEvent:(NSString *)eventType withProperties:(NSMutableDictionary *)properties {
    if ([HyBidSDKConfig sharedConfig].reporting) {
        HyBidReportingEvent* reportingEvent = [[HyBidReportingEvent alloc] initWith:eventType
                                                                           adFormat:HyBidReportingAdFormat.NATIVE
                                                                         properties:[NSDictionary dictionaryWithDictionary:properties]];
        [[HyBid reportingManager] reportEventFor:reportingEvent];
    }
}
#pragma mark Tracking & Clicking

- (void)startTrackingView:(UIView *)view withDelegate:(NSObject<HyBidNativeAdDelegate> *)delegate {
    [self startTrackingView:view withClickableViews:nil withDelegate:delegate];
}

- (void)startTrackingView:(UIView *)view withClickableViews:(NSArray *)clickableViews withDelegate:(NSObject<HyBidNativeAdDelegate> *)delegate {
    [self startTrackingView:view withClickableViews:clickableViews withTrackingExtras:nil withDelegate:delegate];
}

- (void)startTrackingView:(UIView *)view withClickableViews:(NSArray *)clickableViews withTrackingExtras:(NSDictionary *)trackingExtras withDelegate:(NSObject<HyBidNativeAdDelegate> *)delegate {
    self.trackingExtras = trackingExtras;
    self.delegate = delegate;
    [self startTrackingImpressionWithView:view];
    [self startTrackingClicksWithView:view withClickableViews:clickableViews];
    [self.aakCustomClickAd startImpressionWithAdView:view];
}

- (void)startTrackingImpressionWithView:(UIView *)view {
    if (!view) {
        [HyBidLogger warningLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Ad view is nil, cannot start tracking."];
        return;
    }

    PNLiteImpressionTracker *replacedTracker = nil;
    PNLiteImpressionTracker *impressionTracker = nil;
    // Same lock as impressionDetectedWithView:. A late report from an earlier tracker sees either the state before
    // this call, or the new tracker with its OM session, never the tracker without the session.
    @synchronized (self) {
        if (self.isImpressionConfirmed) {
            [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Impression is already confirmed, dropping impression tracking."];
            // Keep measuring the counted impression in the new view, without a session that would never get one.
            [self moveOMIDAdSessionToView:view];
        } else {
            // The ad moved to another view (cell reuse, re-render): count the impression only on the view that shows it now.
            if (self.impressionTracker && self.impressionView != view) {
                replacedTracker = self.impressionTracker;
                self.impressionTracker = nil;
            }
            if (!self.impressionTracker) {
                PNLiteImpressionTracker *newTracker = [[PNLiteImpressionTracker alloc] init];
                newTracker.visibilityTracker.visibilityDelegate = self;
                [newTracker determineViewbilityRemoteConfig:self.ad];
                newTracker.delegate = self;
                self.impressionTracker = newTracker;
            }
            self.impressionView = view;
            [self startOMIDAdSessionWithView:view];
            impressionTracker = self.impressionTracker;
        }
    }
    replacedTracker.delegate = nil;
    [replacedTracker clear];
    [impressionTracker addView:view];

    // Every bind, also after the impression: stopTracking ends SKAN/AAK, so a re-shown ad needs them started again.
    [[HyBidSessionManager sharedInstance] sessionDurationWithZoneID:self.ad.zoneID];

    if(self.sessionReportingProperties && [HyBidSDKConfig sharedConfig].reporting){
        [self addSessionReportingProperties:self.sessionReportingProperties];
        [self reportEvent:HyBidReportingEventType.SESSION_REPORT_INFO withProperties:self.sessionReportingProperties];
    }

#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 140500
    [[HyBidAdImpression sharedInstance] startSKANImpressionForAd:self.ad];
#endif

#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 170400
    [[HyBidAdImpression sharedInstance] startAAKImpressionForAd:self.ad adFormat:HyBidReportingAdFormat.NATIVE];
#endif
}

- (void)startTrackingClicksWithView:(UIView*)view withClickableViews:(NSArray*)clickableViews {
    if (!view && !clickableViews) {
        [HyBidLogger warningLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Click view is nil, clicks won't be tracked."];
    } else if (!self.clickUrl || self.clickUrl.length == 0) {
        [HyBidLogger warningLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Click URL is empty, clicks won't be tracked."];
    } else {
        [self stopTrackingClicks];
        self.clickableViews = [clickableViews mutableCopy];
        if (!self.clickableViews && view) {
            self.clickableViews = @[view];
        }
        self.tapRecognizers = [NSMutableArray arrayWithCapacity:self.clickableViews.count];
        for (UIView *clickableView in self.clickableViews) {
            // A UIGestureRecognizer can only be attached to one view at a time.
            // Create a separate recognizer per view so all views receive tap events.
            UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self
                                                                                  action:@selector(handleTap:)];
            clickableView.userInteractionEnabled = YES;
            [clickableView addGestureRecognizer:tap];
            [self.tapRecognizers addObject:tap];
        }
    }
}

- (void)stopTracking {
    [self stopTrackingImpression];
    [self stopTrackingClicks];
}

- (void)stopTrackingImpression {
    // The tracker reports outside its own lock, so a view it picked up just before this stop can still arrive after
    // it. Dropping the tracker under the impression's lock makes that late impression a no-op, like the OM session.
    PNLiteImpressionTracker *impressionTracker;
    @synchronized (self) {
        impressionTracker = self.impressionTracker;
        self.impressionTracker = nil;
        [self stopOMIDAdSession];
    }
    [impressionTracker clear];

#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 140500
    [[HyBidAdImpression sharedInstance] endSKANImpressionForAd:self.ad];
#endif
    
#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 170400
    [[HyBidAdImpression sharedInstance] endAAKImpressionForAd:self.ad adFormat:HyBidReportingAdFormat.NATIVE];
#endif
    
}

- (void)startOMIDAdSessionWithView:(UIView *)view {
    if (self.omidAdSession) {
        [self moveOMIDAdSessionToView:view];
        return;
    }

    HyBidOMIDAdSessionWrapper *omidAdSession = [self.viewabilityAdSession createOMIDAdSessionforNative:view withScript:[NSMutableArray arrayWithArray:self.omidVerificationScriptResources ?: @[]]];
    if (!omidAdSession) return;

    [self addContentInfoObstructionToOMIDAdSession:omidAdSession];
    [self.viewabilityAdSession startOMIDAdSession:omidAdSession];
    [self.viewabilityAdSession fireOMIDAdLoadEvent:omidAdSession];
    self.omidAdSession = omidAdSession;
}

- (void)addContentInfoObstructionToOMIDAdSession:(HyBidOMIDAdSessionWrapper *)omidAdSession {
    if (!_contentInfo || !omidAdSession) return;

    [self.viewabilityAdSession addFriendlyObstruction:_contentInfo
                                      toOMIDAdSession:omidAdSession
                                           withReason:@"This view is related to Content Info"
                                       isInterstitial:NO];
}

// A publisher may track the same ad in another view (cell reuse, re-render) without stopping first.
- (void)moveOMIDAdSessionToView:(UIView *)view {
    if (!self.omidAdSession) return;

    [self.viewabilityAdSession updateMainAdView:view forOMIDAdSession:self.omidAdSession];
}

+ (void)stopOMIDAdSession:(HyBidOMIDAdSessionWrapper *)omidAdSession withViewabilityAdSession:(HyBidViewabilityNativeAdSession *)viewabilityAdSession {
    if (!omidAdSession) return;

    // OM SDK calls must run on main. Queue the stop even on main: an impression the tracker already queued
    // must reach the session before it finishes, or OM rejects it.
    dispatch_async(dispatch_get_main_queue(), ^{
        [viewabilityAdSession stopOMIDAdSession:omidAdSession];
    });
}

- (void)stopOMIDAdSession {
    // Same lock as the impression in impressionDetectedWithView:, so the stop is queued after an impression that
    // already saw the session.
    @synchronized (self) {
        HyBidOMIDAdSessionWrapper *omidAdSession = self.omidAdSession;
        self.omidAdSession = nil;
        [HyBidNativeAd stopOMIDAdSession:omidAdSession withViewabilityAdSession:self.viewabilityAdSession];
    }
}

- (void)stopTrackingClicks {
    for (UITapGestureRecognizer *tap in self.tapRecognizers) {
        [tap.view removeGestureRecognizer:tap];
    }
    [self.tapRecognizers removeAllObjects];
}

- (void)handleTap:(UITapGestureRecognizer *)sender {
    if (sender.state == UIGestureRecognizerStateEnded) {
        [self invokeDidClick];
        [self confirmBeaconsWithType:PNLiteNativeAdBeaconClick];
        
        NSString *customUrl = [HyBidCustomClickUtil extractPNClickUrl:self.clickUrl];
        if (customUrl != nil) {
            [self openBrowser:customUrl navigationType:HyBidWebBrowserNavigationExternalValue];
            return;
        }
        
        if(![self.aakCustomClickAd adHasCustomMarketPlace]){
            [self triggerClickFlow];
        } else {
            [self.aakCustomClickAd handlingCustomMarketPlaceWithCompletion:^(BOOL successful) {
                if (!successful) { [self triggerClickFlow]; }
            }];
        }
    }
}

- (void)triggerClickFlow {
    HyBidDeeplinkHandler *deeplinkHandler = [[HyBidDeeplinkHandler alloc] initWithLink:self.ad.link];
    HyBidSkAdNetworkModel* skAdNetworkModel = self.ad.isUsingOpenRTB ? [self.ad getOpenRTBSkAdNetworkModel] : [self.ad getSkAdNetworkModel];
    
    if (skAdNetworkModel) {
        NSMutableDictionary* productParams = [[skAdNetworkModel getStoreKitParameters] mutableCopy];
        
        [HyBidStoreKitUtils insertFidelitiesIntoDictionaryIfNeeded:productParams];
        
        if ([productParams count] > 0 && [skAdNetworkModel isSKAdNetworkIDVisible:productParams]) {
            if (deeplinkHandler.isCapable && deeplinkHandler.fallbackURL) {
                [[HyBidURLDriller alloc] startDrillWithURLString:deeplinkHandler.fallbackURL.absoluteString delegate:self];
            }
            [[HyBidURLDriller alloc] startDrillWithURLString:self.clickUrl delegate:self];
            
            NSDictionary *cleanedParams = [HyBidStoreKitUtils cleanUpProductParams:productParams];
            NSLog(@"HyBid SKAN params dictionary: %@", cleanedParams);
            [HyBidSKAdNetworkViewController.shared presentStoreKitViewWithProductParameters: cleanedParams adFormat:HyBidReportingAdFormat.NATIVE isAutoStoreKitView:NO ad:self.ad];
        } else if (deeplinkHandler.isCapable) {
            [deeplinkHandler openWithNavigationType:self.ad.navigationMode clickthroughURL:self.clickUrl];
        } else {
            [self openBrowser:self.clickUrl navigationType:self.ad.navigationMode];
        }
    } else {
        [self openBrowser:self.clickUrl navigationType:self.ad.navigationMode];
    }
}

- (void)openBrowser:(NSString*)url navigationType:(NSString *)navigationType {
    if (!url) {
        [HyBidLogger warningLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Click URL is nil, nothing to open."];
        return;
    }

    HyBidWebBrowserNavigation navigation = [HyBidInternalWebBrowser.shared webBrowserNavigationBehaviourFromString: navigationType];

    if (navigation == HyBidWebBrowserNavigationInternal) {
        [HyBidInternalWebBrowser.shared navigateToURL:url];
    } else {
        NSURL *clickURL = [NSURL URLWithString:url];
        if (!clickURL) {
            [HyBidLogger warningLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Click URL is not valid, nothing to open."];
            return;
        }
        [[UIApplication sharedApplication] openURL:clickURL options:@{} completionHandler:nil];
    }
}

#pragma Confirm Beacons

- (void)confirmBeaconsWithType:(NSString *)type {
    if (!self.ad || !self.ad.beacons || self.ad.beacons.count == 0) {
        [HyBidLogger warningLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat:@"Ad beacons not found for type: %@", type]];
    } else {
        for (HyBidDataModel *beacon in self.ad.beacons) {
            if ([beacon.type isEqualToString:type]) {
                NSString *beaconJs = [beacon stringFieldWithKey:@"js"];
                if (beacon.url && beacon.url.length > 0) {
                    NSURL *beaconUrl = [NSURL URLWithString:beacon.url];
                    NSURL *injectedUrl = [self injectExtrasWithUrl:beaconUrl];
                    HyBidReportingBeacon *reportingBeacon = [self beaconReportObjectWith:beacon.type
                                                                                 content:@{PNLiteData.url : beacon.url}];
                    if ([HyBidSDKConfig sharedConfig].reporting && reportingBeacon) {
                        [[HyBid reportingManager] reportBeaconFor:reportingBeacon];
                    }
                    [PNLiteTrackingManager trackWithURL:injectedUrl withType:type forAd: self.ad];
                } else if (beaconJs && beaconJs.length > 0) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        [HyBidJSBeaconLoader loadBeacon:beaconJs completion:^(NSError * _Nullable error) {
                            if (!error) {
                                HyBidReportingBeacon *reportingBeacon = [self beaconReportObjectWith:beacon.type content:@{PNLiteData.js : beacon.js}];
                                if ([HyBidSDKConfig sharedConfig].reporting && reportingBeacon) {
                                    [[HyBid reportingManager] reportBeaconFor:reportingBeacon];
                                }
                            }
                        }];
                    });
                }
            }
        }
    }
}

- (NSURL*)injectExtrasWithUrl:(NSURL*)url {
    NSURL *result = url;
    if (self.trackingExtras != nil) {
        NSString *query = result.query;
        if(!query) {
            query = @"";
        }
        for (NSString *key in self.trackingExtras) {
            NSString *value = self.trackingExtras[key];
            query = [NSString stringWithFormat:@"%@&%@=%@", query, key, value];
        }
        NSURLComponents *urlComponents = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:YES];
        [urlComponents setQuery:query];
        result = urlComponents.URL;
    }
    return result;
}

- (HyBidReportingBeacon *)beaconReportObjectWith:(NSString *)beaconType content:(NSDictionary *)content {
    
    NSArray<NSString *> *beaconsKeys = @[PNLiteNativeAdBeaconImpression, PNLiteNativeAdBeaconClick];

    if (![beaconsKeys containsObject:beaconType]) { return nil; }
    if ([beaconType isEqualToString:PNLiteNativeAdBeaconImpression]) { beaconType = HyBidReportingBeaconType.IMPRESSION; }
    if ([beaconType isEqualToString:PNLiteNativeAdBeaconClick]) { beaconType = HyBidReportingBeaconType.CLICK; }
    
    NSMutableDictionary* beaconProperties = [NSMutableDictionary new];
    [beaconProperties setObject: beaconType forKey: @"type"];
    [beaconProperties setObject: content forKey: @"data"];
    
    HyBidReportingBeacon *reportingBeacon = [[HyBidReportingBeacon alloc] initWith:beaconType properties:beaconProperties];
    return reportingBeacon;
}

#pragma mark Ad Rendering

- (void)renderAd:(HyBidNativeAdRenderer *)renderer {
    self.renderer = renderer;
    
    if(self.renderer.titleView) {
        self.renderer.titleView.text = self.title;
    }
    
    if(self.renderer.bodyView) {
        self.renderer.bodyView.text = self.body;
    }
    
    if(self.renderer.callToActionView) {
        if ([self.renderer.callToActionView isKindOfClass:[UIButton class]]) {
            [(UIButton *) self.renderer.callToActionView setTitle:self.callToActionTitle forState:UIControlStateNormal];
        } else if ([self.renderer.callToActionView isKindOfClass:[UILabel class]]) {
            [(UILabel *) self.renderer.callToActionView setText:self.callToActionTitle];
        }
    }
    
    if (self.renderer.starRatingView) {
        self.renderer.starRatingView.value = [self.rating floatValue];
    }
    
    if(self.renderer.iconView && self.icon) {
        self.renderer.iconView.image = self.icon;
    }
    
    UIView *banner = self.banner;
    if(self.renderer.bannerView && banner) {
        [self.renderer.bannerView addSubview:banner];
        banner.frame = self.renderer.bannerView.bounds;
    }
    
    HyBidContentInfoView *contentInfo = self.contentInfo;
    contentInfo.delegate = self;
    if (self.renderer.contentInfoView && contentInfo) {
        [self.renderer.contentInfoView addSubview:contentInfo];
        contentInfo.frame = self.renderer.contentInfoView.bounds;
    }
}

#pragma mark Asset Fetching

- (void)fetchNativeAdAssetsWithDelegate:(NSObject<HyBidNativeAdFetchDelegate> *)delegate {
    NSMutableArray *assets = [NSMutableArray array];
    if (self.bannerUrl) {
        [assets addObject:self.bannerUrl];
    }
    if (self.iconUrl) {
        [assets addObject:self.iconUrl];
    }
    if (delegate) {
        self.fetchDelegate = delegate;
        [self fetchAssets:assets];
    } else {
        [HyBidLogger warningLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Fetch asssets with delegate nil, dropping this call."];
    }
}

- (void)fetchAssets:(NSArray<NSString *> *)assets {
    if(assets && assets.count > 0) {
        if (!self.fetchedAssets) {
            self.fetchedAssets = [NSMutableDictionary dictionary];
        }
        self.remainingFetchableAssets = assets.count;
        for (NSString *assetURLString in assets) {
            [self fetchAsset:assetURLString];
        }
    } else {
        [self invokeFetchDidFailWithError:[NSError errorWithDomain:@"No assets to fetch." code:0 userInfo:nil]];
    }
}

- (void)fetchAsset:(NSString *)assetURLString {
    if (assetURLString && assetURLString.length > 0) {
        NSURL *url = [NSURL URLWithString:assetURLString];
        // The blocks keep the ad alive until the fetch callback: a mediation adapter may hold it only from that callback on.
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            NSData *data = [NSData dataWithContentsOfURL:url];
            // Downloads run in parallel; storing the result and counting what is left happen on main, one asset at a time.
            dispatch_async(dispatch_get_main_queue(), ^{
                if (data) {
                    [self cacheFetchedAssetData:data withUrlString:[url absoluteString]];
                    [self checkFetchProgress];
                } else {
                    [self invokeFetchDidFailWithError:[NSError errorWithDomain:@"Asset can not be downloaded."
                                                                          code:0
                                                                      userInfo:nil]];
                }
            });
        });
    } else {
        [self invokeFetchDidFailWithError:[NSError errorWithDomain:@"Asset URL is nil or empty."
                                                              code:0
                                                          userInfo:nil]];
    }
}

- (void)cacheFetchedAssetData:(NSData *)data withUrlString:(NSString*)urlString {
    if (urlString && data) {
        self.fetchedAssets[urlString] = data;
    }
}

- (void)checkFetchProgress {
    self.remainingFetchableAssets --;
    if (self.remainingFetchableAssets == 0) {
        [self invokeFetchDidFinish];
    }
}

#pragma mark HyBidContentInfoViewDelegate

- (void)contentInfoViewWidthNeedsUpdate:(NSNumber *)width {
    self.renderer.contentInfoView.layer.frame = CGRectMake(self.renderer.contentInfoView.frame.origin.x, self.renderer.contentInfoView.frame.origin.y, [width floatValue], self.renderer.contentInfoView.frame.size.height);
}

#pragma mark PNLiteImpressionTrackerDelegate

- (void)impressionDetectedWithView:(UIView *)view {
    // One impression per ad, whatever views it was tracked in. The tracker reports from a background queue.
    @synchronized (self) {
        if (self.isImpressionConfirmed) return;
        // Tracking stopped, or the ad moved to another view, after the tracker picked this view up. Verve doesn't count
        // it, just as OM can't. Tracking again can still count the impression.
        if (!self.impressionTracker || self.impressionView != view) {
            [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Impression detected after tracking stopped or moved to another view, dropping it."];
            return;
        }
        self.isImpressionConfirmed = YES;
        // Under the stop's lock: reading the session and queuing the impression can't be split by a stop.
        [self fireOMIDImpression];
    }
    [self confirmBeaconsWithType:PNLiteNativeAdBeaconImpression];
    [self invokeImpressionConfirmedWithView:view];
}

- (void)fireOMIDImpression {
    HyBidOMIDAdSessionWrapper *omidAdSession = self.omidAdSession;
    if (!omidAdSession) return;

    // The impression tracker reports from a background queue, and OM SDK calls must run on main.
    // Only the OM call hops, so beacons and the publisher callback keep their thread. The block captures the session,
    // not the ad: a publisher that stops tracking inside the impression callback must not lose the impression, and the
    // queued stop lands on main after it.
    HyBidViewabilityNativeAdSession *viewabilityAdSession = self.viewabilityAdSession;
    if (NSThread.isMainThread) {
        [viewabilityAdSession fireOMIDImpressionOccuredEvent:omidAdSession];
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        [viewabilityAdSession fireOMIDImpressionOccuredEvent:omidAdSession];
    });
}

#pragma mark Callback Helpers

- (void)invokeFetchDidFinish {
    __block NSObject<HyBidNativeAdFetchDelegate> *delegate = self.fetchDelegate;
    self.fetchDelegate = nil;
    if (delegate) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __weak typeof(self) weakSelf = self;
            if (weakSelf) {
                __strong HyBidNativeAd *strongSelf = weakSelf;
                if (!strongSelf) {return;}
                if (delegate && [delegate respondsToSelector:@selector(nativeAdDidFinishFetching:)]) {
                    [delegate nativeAdDidFinishFetching:strongSelf];
                }
                delegate = nil;
                strongSelf = nil;
            }
        });
    }
}

- (void)invokeFetchDidFailWithError:(NSError *)error {
    __block NSError *blockError = error;
    __block NSObject<HyBidNativeAdFetchDelegate> *delegate = self.fetchDelegate;
    self.fetchDelegate = nil;
    [HyBidLogger errorLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:error.localizedDescription];
    if (delegate) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __weak typeof(self) weakSelf = self;
            if (weakSelf) {
                __strong HyBidNativeAd *strongSelf = weakSelf;
                if (!strongSelf) {return;}
                if (delegate && [delegate respondsToSelector:@selector(nativeAd:didFailFetchingWithError:)]) {
                    [delegate nativeAd:strongSelf didFailFetchingWithError:blockError];
                }
                delegate = nil;
                blockError = nil;
                strongSelf = nil;
            }
        });
    }
}

- (void)invokeImpressionConfirmedWithView:(UIView *)view {
    if (self.delegate && [self.delegate respondsToSelector:@selector(nativeAd:impressionConfirmedWithView:)]) {
        [self.delegate nativeAd:self impressionConfirmedWithView:view];
    }
}

- (void)invokeDidClick {
    if (self.delegate && [self.delegate respondsToSelector:@selector(nativeAdDidClick:)]) {
        [self.delegate nativeAdDidClick:self];
    }
}

#pragma mark - Visibility Delegate

- (void)percentVisibleDidChange:(CGFloat)newValue {
    self.adSessionData.viewability = [NSNumber numberWithFloat:newValue];
}

@end
