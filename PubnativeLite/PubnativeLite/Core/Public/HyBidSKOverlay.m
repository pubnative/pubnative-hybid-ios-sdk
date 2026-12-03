// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import "HyBidSKOverlay.h"
#import "HyBidSKOverlayPresentationObserver.h"
#import "HyBidSKAdNetworkParameter.h"
#import "UIApplication+PNLiteTopViewController.h"

#if __has_include(<HyBid/HyBid-Swift.h>)
    #import <UIKit/UIKit.h>
    #import <HyBid/HyBid-Swift.h>
#else
    #import <UIKit/UIKit.h>
    #import "HyBid-Swift.h"
#endif

#define SKOVERLAY_AUTOCLOSE_MAXIMUM_VALUE 60
#define SKOVERLAY_DELAY_MAXIMUM_VALUE 60
#define SKOVERLAY_ENDCARDDELAY_MAXIMUM_VALUE 60
// StoreKit answers a presentation in about 1 s; past this the creative gets its close button back anyway
#define SKOVERLAY_PRESENTATION_IN_FLIGHT_MAXIMUM_SECONDS 2.0

typedef enum : NSUInteger {
    HyBidSKOverlayWillStartPresentation,
    HyBidSKOverlayDidFinishPresentation,
    HyBidSKOverlayWillStartDismissal,
} HyBidSKOverlaySimulateMethod;

@interface HyBidSKOverlay() <SKOverlayDelegate, HyBidInterruptionDelegate>

@property (nonatomic, strong) SKOverlay *overlay API_AVAILABLE(ios(14.0));
// Set by the close. The overlay may be made later, when the AdAttributionKit setup answers, and must not be made then (VMI-1930)
@property (nonatomic, assign) BOOL isDismissedEntirely;
@property (nonatomic, assign) BOOL isOverlayShown;
@property (nonatomic, assign) BOOL isSecondViewPrepared;
@property (nonatomic, strong) HyBidAd *ad;

@property (nonatomic, assign) BOOL autoClosePerformsDefaultBehaviour;
@property (nonatomic, assign) NSInteger autoCloseOffset;
@property (nonatomic, strong) NSTimer *autoCloseTimer;
@property (nonatomic, assign) NSInteger autoCloseTimeRemaining;
@property (nonatomic, assign) BOOL autoCloseTimerCompleted;
@property (nonatomic, assign) BOOL autoCloseTimerNeeded;

@property (nonatomic, assign) BOOL delayPerformsDefaultBehaviour;
@property (nonatomic, assign) NSInteger delayOffset;
@property (nonatomic, strong) NSTimer *delayTimer;
@property (nonatomic, assign) NSInteger delayTimeRemaining;
@property (nonatomic, assign) BOOL delayTimerCompleted;
@property (nonatomic, assign) BOOL delayTimerNeeded;
@property (nonatomic, assign) BOOL hasBeenPresented;

@property (nonatomic, assign) BOOL endCardDelayPerformsDefaultBehaviour;
@property (nonatomic, assign) NSInteger endCardDelayOffset;
@property (nonatomic, strong) NSTimer *endCardDelayTimer;
@property (nonatomic, strong) NSTimer *presentationInFlightTimer;
@property (nonatomic, assign) NSInteger endCardDelayTimeRemaining;
@property (nonatomic, assign) BOOL endCardDelayTimerCompleted;
@property (nonatomic, assign) BOOL endCardReadyToShow;
@property (nonatomic, assign) BOOL isEndCardPresentationAwaitingDismissal;
@property (nonatomic, assign) BOOL isEndCardDismissalAwaitingPresentation;

@property (nonatomic, assign) BOOL isRewarded;
@property (nonatomic, assign) BOOL impressionEventFired;

@property (nonatomic, strong) NSObject <HyBidSKOverlayDelegate> *delegate;
@property (nonatomic, assign) HyBidOnTopOfType onTopOf;

@property (nonatomic, assign) BOOL simulateSKOverlayDismissal;
@property (nonatomic, assign) BOOL isSKOverlayPresentationStarted;
// SKOverlay ignores a presentation made while its dismissal is still running, so adHasFocus waits for it to finish (VMI-1821)
@property (nonatomic, assign) BOOL isDismissalInProgress;
@property (nonatomic, assign) BOOL isPresentationAwaitingDismissal;
// A dismissal asked for while a presentation still runs is done by StoreKit after it, so adHasFocus waits for that one too (VMI-1821)
@property (nonatomic, assign) BOOL isDismissalRequestedDuringPresentation;
@end

@implementation HyBidSKOverlay

- (void)dealloc {
    self.ad = nil;
    self.delegate = nil;
    if (@available(iOS 14.0, *)) {
        if (self.overlay) {
            self.overlay = nil;
        }
    } else {
        [HyBidLogger warningLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"SKOverlay is available from iOS 14.0"];
    }
}

- (instancetype)initWithAd:(HyBidAd *)ad isRewarded:(BOOL)isRewarded delegate:(NSObject <HyBidSKOverlayDelegate> *)delegate {
    self = [super init];
    if (self) {
        if (@available(iOS 14.0, *)) {
            self.ad = ad;
            self.isRewarded = isRewarded;
            self.delegate = delegate;
            HyBidSkAdNetworkModel* skAdNetworkModel = self.ad.isUsingOpenRTB ? [self.ad getOpenRTBSkAdNetworkModel] : [self.ad getSkAdNetworkModel];
            SKOverlayPosition position = SKOverlayPositionBottom;
            BOOL userDismissible = YES;
            self.onTopOf = HyBidOnTopOfTypeDISPLAY;
            if ([HyBidSKOverlay isValidToCreateSKOverlayWithModel: skAdNetworkModel]) {
                if ([skAdNetworkModel.productParameters objectForKey:HyBidSKAdNetworkParameter.dismissible] != [NSNull null] && [skAdNetworkModel.productParameters objectForKey:HyBidSKAdNetworkParameter.dismissible]) {
                    userDismissible = [[skAdNetworkModel.productParameters objectForKey:HyBidSKAdNetworkParameter.dismissible] boolValue];
                }
                if ([skAdNetworkModel.productParameters objectForKey:HyBidSKAdNetworkParameter.position] != [NSNull null] && [skAdNetworkModel.productParameters objectForKey:HyBidSKAdNetworkParameter.position]) {
                    position = [[skAdNetworkModel.productParameters objectForKey:HyBidSKAdNetworkParameter.position] boolValue] ? SKOverlayPositionBottom : SKOverlayPositionBottomRaised;
                }
                NSString *appIdentifier = [skAdNetworkModel.productParameters objectForKey:HyBidSKAdNetworkParameter.itunesitem];
                SKOverlayAppConfiguration *configuration = [[SKOverlayAppConfiguration alloc]
                                                            initWithAppIdentifier:appIdentifier
                                                            position:position];
                configuration.userDismissible = userDismissible;
                
                
                if (@available(iOS 15.0, *)) {
                    NSString *productPageId = [skAdNetworkModel.productParameters objectForKey:HyBidSKAdNetworkParameter.productPageId];
                    if (productPageId && productPageId.length > 0) {
                        configuration.customProductPageIdentifier = productPageId;
                    }
                }
                
                if (@available(iOS 17.4, *)) {
                    [[[HyBidAdAttributionSKOverlayManager alloc] init] getAppConfigurationWithAppIdentifier:appIdentifier position:position userDismissible:userDismissible ad:self.ad adFormat:isRewarded ? HyBidReportingAdFormat.REWARDED : HyBidReportingAdFormat.FULLSCREEN completionHandler:^(SKOverlayAppConfiguration * _Nullable appConfiguration) {
                                                
                        [self startSKOverlayAndDelaysWithConfiguration:appConfiguration ? appConfiguration : configuration
                                                              delegate:self
                                                      skAdNetworkModel:skAdNetworkModel];
                    }];
                } else {
                    [self startSKOverlayAndDelaysWithConfiguration:configuration delegate:self skAdNetworkModel:skAdNetworkModel];
                }
            }
        } else {
            [HyBidLogger warningLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"SKOverlay is available from iOS 14.0"];
        }
    }
    return self;
}

- (void)startSKOverlayAndDelaysWithConfiguration:(SKOverlayAppConfiguration *)configuration delegate:(id <SKOverlayDelegate>)delegate skAdNetworkModel:(HyBidSkAdNetworkModel *)skAdNetworkModel API_AVAILABLE(ios(14.0)){
    if (self.isDismissedEntirely) {
        [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Not creating the SKOverlay: the ad closed before its setup finished."];
        return;
    }
    self.overlay = [[SKOverlay alloc] initWithConfiguration:configuration];
    self.overlay.delegate = delegate;
    [self determineAutoCloseOffsetAndBehaviour:skAdNetworkModel];
    [self determineDelayOffsetAndBehaviour:skAdNetworkModel];
    [self determineEndCardDelayOffsetAndBehaviour:skAdNetworkModel];
}

+ (BOOL)isValidToCreateSKOverlayWithModel:(HyBidSkAdNetworkModel *)skAdNetworkModel {
    if (!skAdNetworkModel) {
        return NO;
    }
    
    NSString *appIdentifier = [skAdNetworkModel.productParameters objectForKey:HyBidSKAdNetworkParameter.itunesitem];
    if ([appIdentifier isKindOfClass:[NSString class]]) {
        if (appIdentifier && appIdentifier.length > 0) {
            if ([skAdNetworkModel.productParameters objectForKey:HyBidSKAdNetworkParameter.present] != [NSNull null] && [skAdNetworkModel.productParameters objectForKey:HyBidSKAdNetworkParameter.present] && ![[skAdNetworkModel.productParameters objectForKey:HyBidSKAdNetworkParameter.present] boolValue]) {
                [HyBidLogger warningLogFromClass:NSStringFromClass([HyBidSKOverlay class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Parameter \"present\" is specifically set to NO, will not create SKOverlay."];
                return NO;
            }
        } else {
            [HyBidLogger warningLogFromClass:NSStringFromClass([HyBidSKOverlay class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Parameter \"itunesitem\" is not valid, can not create SKOverlay."];
            return NO;
        }
    } else {
        [HyBidLogger warningLogFromClass:NSStringFromClass([HyBidSKOverlay class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Parameter \"itunesitem\" is not valid, can not create SKOverlay."];
        return NO;
    }
    
    return YES;
}

- (void)determineAutoCloseOffsetAndBehaviour:(HyBidSkAdNetworkModel *)skAdNetworkModel {
    if ([skAdNetworkModel.productParameters objectForKey:HyBidSKAdNetworkParameter.autoClose] != [NSNull null]) {
        self.autoCloseOffset = [[skAdNetworkModel.productParameters objectForKey:HyBidSKAdNetworkParameter.autoClose] integerValue];
        if (self.autoCloseOffset && self.autoCloseOffset > 0) {
            self.autoClosePerformsDefaultBehaviour = NO;
            if (self.autoCloseOffset > SKOVERLAY_AUTOCLOSE_MAXIMUM_VALUE) {
                self.autoCloseOffset = SKOVERLAY_AUTOCLOSE_MAXIMUM_VALUE;
            }
            self.autoCloseTimeRemaining = self.autoCloseOffset;
            [self updateTimerStateWithRemainingSeconds:self.autoCloseOffset
                                        withTimerState:HyBidTimerState_Pause
                                          forTimerType:HyBidSKOverlayTimerType_AutoClose];
        } else {
            self.autoClosePerformsDefaultBehaviour = YES;
        }
    } else {
        self.autoClosePerformsDefaultBehaviour = YES;
    }
}

- (void)determineDelayOffsetAndBehaviour:(HyBidSkAdNetworkModel *)skAdNetworkModel {
    self.delayTimerNeeded = YES;
    if ([skAdNetworkModel.productParameters objectForKey:HyBidSKAdNetworkParameter.delay] != [NSNull null]) {
        self.delayOffset = [[skAdNetworkModel.productParameters objectForKey:HyBidSKAdNetworkParameter.delay] integerValue];
        if (self.delayOffset && self.delayOffset > 0) {
            self.delayPerformsDefaultBehaviour = NO;
            if (self.delayOffset > SKOVERLAY_DELAY_MAXIMUM_VALUE) {
                self.delayOffset = SKOVERLAY_DELAY_MAXIMUM_VALUE;
            }
            self.delayTimeRemaining = self.delayOffset;
            [self updateTimerStateWithRemainingSeconds:self.delayOffset
                                        withTimerState:HyBidTimerState_Pause
                                          forTimerType:HyBidSKOverlayTimerType_Delay];
        } else {
            self.delayPerformsDefaultBehaviour = YES;
        }
    } else {
        self.delayPerformsDefaultBehaviour = YES;
    }
}

- (void)determineEndCardDelayOffsetAndBehaviour:(HyBidSkAdNetworkModel *)skAdNetworkModel {
    self.endCardReadyToShow = NO;
    if ([skAdNetworkModel.productParameters objectForKey:HyBidSKAdNetworkParameter.endcardDelay] != [NSNull null]) {
        self.endCardDelayOffset = [[skAdNetworkModel.productParameters objectForKey:HyBidSKAdNetworkParameter.endcardDelay] integerValue];
        if (self.endCardDelayOffset && self.endCardDelayOffset == -1) {
            return;
        } else if (self.endCardDelayOffset && (self.endCardDelayOffset > 0 || !(self.endCardDelayOffset < -1))) {
            self.endCardDelayPerformsDefaultBehaviour = NO;
            if (self.endCardDelayOffset > SKOVERLAY_ENDCARDDELAY_MAXIMUM_VALUE) {
                self.endCardDelayOffset = SKOVERLAY_ENDCARDDELAY_MAXIMUM_VALUE;
            }
            self.endCardDelayTimeRemaining = self.endCardDelayOffset;
            [self updateTimerStateWithRemainingSeconds:self.endCardDelayOffset
                                        withTimerState:HyBidTimerState_Pause
                                          forTimerType:HyBidSKOverlayTimerType_EndCardDelay];
        } else {
            self.endCardDelayPerformsDefaultBehaviour = YES;
        }
    } else {
        self.endCardDelayPerformsDefaultBehaviour = YES;
    }
}

#pragma mark Observers

- (void)addObservers {
    HyBidInterruptionHandler.shared.overlappingElementDelegate = self;
}

- (void)removeObservers {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    HyBidInterruptionHandler.shared.overlappingElementDelegate = nil;
}

#pragma mark SKOverlay Manipulations

- (void)presentWithAd:(HyBidAd *)ad {
    self.isSecondViewPrepared = NO;
    if (ad.skOverlayEnabled) {
        if ([ad.skOverlayEnabled boolValue]) {
            [self checkSKOverlayAvailabilityAndPresent];
        }
    }
}

- (void)checkSKOverlayAvailabilityAndPresent {
    if (@available(iOS 14.0, *)) {
        if (self.overlay && !self.isOverlayShown && !self.isEndCardPresentationAwaitingDismissal && !self.isEndCardDismissalAwaitingPresentation) {
            if(self.delayTimerNeeded) {
                if(self.delayTimerCompleted || self.delayPerformsDefaultBehaviour) {
                    if (self.simulateSKOverlayDismissal) {
                        [self simulateSKOverlayMethod: HyBidSKOverlayWillStartPresentation];
                        [self simulateSKOverlayMethod: HyBidSKOverlayDidFinishPresentation];
                    } else {
                        if (!self.isSKOverlayPresentationStarted) {
                            [self presentOverlayInTopScene];
                        }
                    }
                } else {
                    [self updateTimerStateWithRemainingSeconds:[self getRemainingTimeForTimerType:HyBidSKOverlayTimerType_Delay]
                                                withTimerState:HyBidTimerState_Start
                                                  forTimerType:HyBidSKOverlayTimerType_Delay];
                }
            }
            
            if(self.endCardReadyToShow) {
                if(self.endCardDelayTimerCompleted || self.endCardDelayPerformsDefaultBehaviour) {
                    if (self.simulateSKOverlayDismissal) {
                        [self simulateSKOverlayMethod: HyBidSKOverlayWillStartPresentation];
                        [self simulateSKOverlayMethod: HyBidSKOverlayDidFinishPresentation];
                    } else {
                        [self presentOverlayInTopScene];
                    }
                } else {
                    [self updateTimerStateWithRemainingSeconds:[self getRemainingTimeForTimerType:HyBidSKOverlayTimerType_EndCardDelay]
                                                withTimerState:HyBidTimerState_Start
                                                  forTimerType:HyBidSKOverlayTimerType_EndCardDelay];
                }
            }
        }
    } else {
        [HyBidLogger warningLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"SKOverlay is available from iOS 14.0"];
    }
}

- (UIViewController *)getTopViewControllerRemovingStoreKitView:(BOOL)removeStoreKitView {
    UIViewController * topViewController = [UIApplication sharedApplication].topViewController;
    if ([topViewController isMemberOfClass:[SKStoreProductViewController class]] && topViewController.presentingViewController) {
        UIViewController * presentingViewController = topViewController.presentingViewController;
        
        if (removeStoreKitView) {
            [topViewController dismissViewControllerAnimated:NO completion:nil];
            topViewController = nil;
        }
        
        topViewController = presentingViewController;

    }
    return topViewController;
}

- (void)dismissEntirely:(BOOL)completed withAd:(HyBidAd *)ad causedByAutoCloseTimerCompletion:(BOOL)autoCloseTimerCompleted {
    if (ad.skOverlayEnabled) {
        if ([ad.skOverlayEnabled boolValue]) {
            [self checkSKOverlayAvailabilityAndDismiss:completed causedByAutoCloseTimerCompletion:autoCloseTimerCompleted];
        }
    } 
}

- (void)checkSKOverlayAvailabilityAndDismiss:(BOOL)isSKOverlayDismissedEntirely causedByAutoCloseTimerCompletion:(BOOL)autoCloseTimerCompleted {
    if (@available(iOS 14.0, *)) {
        if (isSKOverlayDismissedEntirely) {
            self.isDismissedEntirely = YES;
            // No overlay yet: its setup has not answered, so only the focus events must be let go here
            if (!self.overlay) {
                [self removeObservers];
            }
        }
        if (self.overlay) {
            if (self.simulateSKOverlayDismissal) {
                [self simulateSKOverlayMethod: HyBidSKOverlayWillStartDismissal];
            } else {
                UIViewController * topViewController = [self getTopViewControllerRemovingStoreKitView:NO];
                [SKOverlay dismissOverlayInScene:topViewController.view.window.windowScene];
                if (self.isSKOverlayPresentationStarted) {
                    self.isDismissalRequestedDuringPresentation = YES;
                }
            }
            if (isSKOverlayDismissedEntirely) {
                self.overlay = nil;
                [self removeObservers];
                if(self.autoCloseTimer && [self.autoCloseTimer isValid]) {
                    [self.autoCloseTimer invalidate];
                    self.autoCloseTimer = nil;
                    self.autoCloseTimerNeeded = NO;
                }
                if(self.delayTimer && [self.delayTimer isValid]) {
                    [self.delayTimer invalidate];
                    self.delayTimer = nil;
                    self.delayTimerNeeded = NO;
                }
                if(self.endCardDelayTimer && [self.endCardDelayTimer isValid]) {
                    [self.endCardDelayTimer invalidate];
                    self.endCardDelayTimer = nil;
                    self.endCardReadyToShow = NO;
                }
                self.isEndCardPresentationAwaitingDismissal = NO;
                self.isEndCardDismissalAwaitingPresentation = NO;
            } else {
                if(self.delayTimerNeeded) {
                    if((self.delayTimer && [self.delayTimer isValid]) && (!self.delayTimerCompleted || !self.delayPerformsDefaultBehaviour)) {
                        [self updateTimerStateWithRemainingSeconds:[self getRemainingTimeForTimerType:HyBidSKOverlayTimerType_Delay]
                                                    withTimerState:HyBidTimerState_Pause
                                                      forTimerType:HyBidSKOverlayTimerType_Delay];
                    }
                }
                if(self.endCardReadyToShow) {
                    if(!autoCloseTimerCompleted && (self.endCardDelayTimer && [self.endCardDelayTimer isValid]) && (!self.endCardDelayTimerCompleted || !self.endCardDelayPerformsDefaultBehaviour)) {
                        [self updateTimerStateWithRemainingSeconds:[self getRemainingTimeForTimerType:HyBidSKOverlayTimerType_EndCardDelay]
                                                    withTimerState:HyBidTimerState_Pause
                                                      forTimerType:HyBidSKOverlayTimerType_EndCardDelay];
                        
                        [self updateTimerStateWithRemainingSeconds:[self getRemainingTimeForTimerType:HyBidSKOverlayTimerType_AutoClose]
                                                    withTimerState:HyBidTimerState_Pause
                                                      forTimerType:HyBidSKOverlayTimerType_AutoClose];
                    }
                }
            }
        }
    } else {
        [HyBidLogger warningLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"SKOverlay is available from iOS 14.0"];
    }
}

#pragma mark Timer Manipulations

-(void)updateTimerStateWithRemainingSeconds:(NSInteger)seconds
                             withTimerState:(HyBidTimerState)timerState
                               forTimerType:(HyBidSKOverlayTimerType)timerType {
    if (@available(iOS 14.0, *)) {
        if (self.overlay) {
            switch (timerType) {
                case HyBidSKOverlayTimerType_AutoClose:
                    if (seconds <= 0 && self.autoCloseTimeRemaining <= 0) {
                        [self timerFinishedForType:timerType];
                        return;
                    }
                    break;
                case HyBidSKOverlayTimerType_Delay:
                    if (seconds <= 0 && self.delayTimeRemaining <= 0) {
                        [self timerFinishedForType:timerType];
                        return;
                    }
                    break;
                case HyBidSKOverlayTimerType_EndCardDelay:
                    if (seconds <= 0 && self.endCardDelayTimeRemaining <= 0) {
                        [self timerFinishedForType:timerType];
                        return;
                    }
                    break;
            }
            
            switch (timerState) {
                case HyBidTimerState_Start:
                    switch (timerType) {
                        case HyBidSKOverlayTimerType_AutoClose:
                            if (self.autoCloseTimeRemaining != -1) {
                                __weak typeof(self) weakSelf = self;
                                dispatch_async(dispatch_get_main_queue(), ^{
                                    weakSelf.autoCloseTimeRemaining = seconds;
                                    if(!weakSelf.autoCloseTimer) {
                                        weakSelf.autoCloseTimer = [NSTimer scheduledTimerWithTimeInterval:1 target:weakSelf selector:@selector(autoCloseTimerTicked) userInfo:nil repeats:YES];
                                        weakSelf.autoCloseTimerCompleted = NO;
                                    }
                                });
                            }
                            break;
                        case HyBidSKOverlayTimerType_Delay:
                            if (self.delayTimeRemaining != -1) {
                                __weak typeof(self) weakSelf = self;
                                dispatch_async(dispatch_get_main_queue(), ^{
                                    weakSelf.delayTimeRemaining = seconds;
                                    if(!weakSelf.delayTimer) {
                                        weakSelf.delayTimer = [NSTimer scheduledTimerWithTimeInterval:1 target:weakSelf selector:@selector(delayTimerTicked) userInfo:nil repeats:YES];
                                        weakSelf.delayTimerCompleted = NO;
                                    }
                                });
                            }
                            break;
                        case HyBidSKOverlayTimerType_EndCardDelay:
                            if (self.endCardDelayTimeRemaining != -1) {
                                __weak typeof(self) weakSelf = self;
                                dispatch_async(dispatch_get_main_queue(), ^{
                                    weakSelf.endCardDelayTimeRemaining = seconds;
                                    if(!weakSelf.endCardDelayTimer) {
                                        weakSelf.endCardDelayTimer = [NSTimer scheduledTimerWithTimeInterval:1 target:weakSelf selector:@selector(endCardDelayTimerTicked) userInfo:nil repeats:YES];
                                        weakSelf.endCardDelayTimerCompleted = NO;
                                    }
                                });
                            }
                            break;
                    }
                    break;
                case HyBidTimerState_Pause:
                    switch (timerType) {
                        case HyBidSKOverlayTimerType_AutoClose:
                            if ([self.autoCloseTimer isValid]) {
                                [self invalidateTimerForType:timerType];
                                self.autoCloseTimeRemaining = seconds;
                            }
                            break;
                        case HyBidSKOverlayTimerType_Delay:
                            if ([self.delayTimer isValid]) {
                                [self invalidateTimerForType:timerType];
                                self.delayTimeRemaining = seconds;
                            }
                            break;
                        case HyBidSKOverlayTimerType_EndCardDelay:
                            if ([self.endCardDelayTimer isValid]) {
                                [self invalidateTimerForType:timerType];
                                self.endCardDelayTimeRemaining = seconds;
                            }
                            break;
                    }
                    break;
                case HyBidTimerState_Stop:
                    switch (timerType) {
                        case HyBidSKOverlayTimerType_AutoClose:
                            [self invalidateTimerForType:timerType];
                            self.autoCloseTimeRemaining = -1;
                            break;
                        case HyBidSKOverlayTimerType_Delay:
                            [self invalidateTimerForType:timerType];
                            self.delayTimeRemaining = -1;
                            break;
                        case HyBidSKOverlayTimerType_EndCardDelay:
                            [self invalidateTimerForType:timerType];
                            self.endCardDelayTimeRemaining = -1;
                            break;
                    }
                    break;
            }
        }
    } else {
        [HyBidLogger warningLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"SKOverlay is available from iOS 14.0"];
    }
    
}

- (NSInteger)getRemainingTimeForTimerType:(HyBidSKOverlayTimerType)timerType {
    switch (timerType) {
        case HyBidSKOverlayTimerType_AutoClose:
            return self.autoCloseTimeRemaining;
            break;
        case HyBidSKOverlayTimerType_Delay:
            return self.delayTimeRemaining;
            break;
        case HyBidSKOverlayTimerType_EndCardDelay:
            return self.endCardDelayTimeRemaining;
            break;
    }
    return -1;
}

- (void)timerFinishedForType:(HyBidSKOverlayTimerType)timerType {
    switch (timerType) {
        case HyBidSKOverlayTimerType_AutoClose:
            [self invalidateTimerForType:timerType];
            self.autoCloseTimeRemaining = -1;
            self.autoCloseTimerCompleted = YES;
            self.delayTimerNeeded = NO;
            if([self getRemainingTimeForTimerType:HyBidSKOverlayTimerType_EndCardDelay] > 0 && [self.endCardDelayTimer isValid]) {
                self.endCardReadyToShow = YES;
            } else {
                self.endCardReadyToShow = NO;
            }
            [self dismissEntirely:NO withAd:self.ad causedByAutoCloseTimerCompletion:YES];
            break;
        case HyBidSKOverlayTimerType_Delay:
            [self invalidateTimerForType:timerType];
            self.delayTimeRemaining = -1;
            self.delayTimerCompleted = YES;
            [self presentWithAd:self.ad];
            break;
        case HyBidSKOverlayTimerType_EndCardDelay:
            [self invalidateTimerForType:timerType];
            self.endCardDelayTimeRemaining = -1;
            self.delayTimerNeeded = NO;
            self.endCardDelayTimerCompleted = YES;
            // Autoclose applies to every SKOverlay presentation, so re-arm it for the end card
            // presentation (VMI-1711; supersedes the OMI-1998 Scenario 1 sign-off from 2023)
            if (self.autoCloseTimerCompleted && !self.autoClosePerformsDefaultBehaviour) {
                self.autoCloseTimerCompleted = NO;
                self.autoCloseTimeRemaining = self.autoCloseOffset;
            }
            [self presentWithAd:self.ad];
            break;
    }
}

- (void)invalidateTimerForType:(HyBidSKOverlayTimerType)timerType {
    switch (timerType) {
        case HyBidSKOverlayTimerType_AutoClose:{
            __weak typeof(self) weakSelf = self;
            dispatch_async(dispatch_get_main_queue(), ^{
                [weakSelf.autoCloseTimer invalidate];
                weakSelf.autoCloseTimer = nil;
            });
            break;
        }
        case HyBidSKOverlayTimerType_Delay: {
            __weak typeof(self) weakSelf = self;
            dispatch_async(dispatch_get_main_queue(), ^{
                [weakSelf.delayTimer invalidate];
                weakSelf.delayTimer = nil;
            });
            break;
        }
        case HyBidSKOverlayTimerType_EndCardDelay: {
            __weak typeof(self) weakSelf = self;
            dispatch_async(dispatch_get_main_queue(), ^{
                [weakSelf.endCardDelayTimer invalidate];
                weakSelf.endCardDelayTimer = nil;
            });
            break;
        }
    }
}

- (void)autoCloseTimerTicked {
    self.autoCloseTimeRemaining -= 1;
    if (self.autoCloseTimeRemaining <= 0) {
        [self timerFinishedForType:HyBidSKOverlayTimerType_AutoClose];
    }
}

- (void)delayTimerTicked {
    self.delayTimeRemaining -= 1;
    if (self.delayTimeRemaining <= 0) {
        [self timerFinishedForType:HyBidSKOverlayTimerType_Delay];
    }
}

- (void)endCardDelayTimerTicked {
    self.endCardDelayTimeRemaining -= 1;
    if (self.endCardDelayTimeRemaining <= 0) {
        [self timerFinishedForType:HyBidSKOverlayTimerType_EndCardDelay];
    }
}

- (void)presentOverlayInTopScene API_AVAILABLE(ios(14.0)) {
    UIViewController * topViewController = [self getTopViewControllerRemovingStoreKitView:YES];
    UIWindowScene *scene = topViewController.view.window.windowScene;
    // StoreKit shows nothing without a scene, so it is not asked then
    if (scene) {
        [self.overlay presentInScene:scene];
    }
    // So a StoreKit request made while it runs knows StoreKit dismisses the overlay after it (VMI-1821)
    self.isSKOverlayPresentationStarted = YES;
    // Nothing is in flight without a scene
    if (scene) {
        [self startPresentationInFlight];
    }
}

- (void)startPresentationInFlight {
    [self notifyPresentationInFlight:YES];
    [self.presentationInFlightTimer invalidate];
    __weak typeof(self) weakSelf = self;
    self.presentationInFlightTimer = [NSTimer scheduledTimerWithTimeInterval:SKOVERLAY_PRESENTATION_IN_FLIGHT_MAXIMUM_SECONDS repeats:NO block:^(NSTimer *timer) {
        [weakSelf endPresentationInFlight];
    }];
}

- (void)endPresentationInFlight {
    // A simulated presentation, a late StoreKit answer after the cap or a failure after the finish has nothing in flight,
    // and telling the creative would give back an X and countdown state saved at an older presentation
    if (!self.presentationInFlightTimer) { return; }
    [self.presentationInFlightTimer invalidate];
    self.presentationInFlightTimer = nil;
    [self notifyPresentationInFlight:NO];
}

- (void)notifyPresentationInFlight:(BOOL)isInFlight {
    if ([self.delegate respondsToSelector:@selector(skOverlayPresentationInFlightDidChange:)]) {
        [(id<HyBidSKOverlayPresentationObserver>)self.delegate skOverlayPresentationInFlightDidChange:isInFlight];
    }
}

#pragma mark SKOverlayDelegate

- (void)storeOverlay:(SKOverlay *)overlay willStartPresentation:(SKOverlayTransitionContext *)transitionContext  API_AVAILABLE(ios(14.0)){
    BOOL isCurrentOverlay = [overlay isEqual:self.overlay];
    // A new presentation means an earlier dismissal is over, even if StoreKit never sent its didFinishDismissal
    if (isCurrentOverlay) {
        self.isDismissalInProgress = NO;
    }
    if (!self.isSecondViewPrepared) {
        if(!self.autoCloseTimerCompleted && !self.autoClosePerformsDefaultBehaviour) {
            self.autoCloseTimerNeeded = YES;
            [self updateTimerStateWithRemainingSeconds:[self getRemainingTimeForTimerType:HyBidSKOverlayTimerType_AutoClose]
                                        withTimerState:HyBidTimerState_Start
                                          forTimerType:HyBidSKOverlayTimerType_AutoClose];
        }
        if (isCurrentOverlay) {
            self.isOverlayShown = YES;
        }
        
        // StoreKit cannot cancel a presentation it accepted, so it can start after the ad closed and dropped the overlay
        if (isCurrentOverlay && self.delegate && [self.delegate respondsToSelector:@selector(skOverlayDidShowOnCreative:)]){
            [self.delegate skOverlayDidShowOnCreative:!self.hasBeenPresented];
            self.hasBeenPresented = YES;
        }
    }
}

- (void)storeOverlay:(SKOverlay *)overlay didFinishPresentation:(SKOverlayTransitionContext *)transitionContext  API_AVAILABLE(ios(14.0)){
    // A present that finishes after the ad closed must not take the focus events of the next ad (VMI-1930)
    if (self.overlay) {
        HyBidInterruptionHandler.shared.overlappingElementDelegate = self;
    }
    self.isSKOverlayPresentationStarted = NO;
    [self endPresentationInFlight];
    
    // Before the autoclose below starts, as the end card presentation gets its own autoclose
    if (self.isEndCardDismissalAwaitingPresentation) {
        self.isEndCardDismissalAwaitingPresentation = NO;
        [self endPresentationOnPreviousSurface];
    }
    
    if(self.autoCloseTimerNeeded && !self.autoCloseTimerCompleted && !self.autoClosePerformsDefaultBehaviour) {
        [self updateTimerStateWithRemainingSeconds:[self getRemainingTimeForTimerType:HyBidSKOverlayTimerType_AutoClose]
                                    withTimerState:HyBidTimerState_Start
                                      forTimerType:HyBidSKOverlayTimerType_AutoClose];
    }
    
    if ([HyBidInterruptionHandler.shared hasOnlyAppLifeCycleInterruption]) { [self adHasNoFocus]; }
    
    if (!self.impressionEventFired) {
        if ([HyBidSDKConfig sharedConfig].reporting) {
            NSMutableDictionary* reportingDictionary = [NSMutableDictionary new];
            if ([HyBidSDKConfig sharedConfig].appToken != nil && [HyBidSDKConfig sharedConfig].appToken.length > 0) {
                [reportingDictionary setObject:[HyBidSDKConfig sharedConfig].appToken forKey:HyBidReportingCommon.APPTOKEN];
            }
            if (self.ad != nil && self.ad.zoneID != nil && self.ad.zoneID.length > 0) {
                [reportingDictionary setObject:self.ad.zoneID forKey:HyBidReportingCommon.ZONE_ID];
            }
            if (self.ad != nil && self.ad.campaignID != nil && self.ad.campaignID.length > 0) {
                [reportingDictionary setObject:self.ad.campaignID forKey:HyBidReportingCommon.CAMPAIGN_ID];
            }
        
            HyBidReportingEvent* reportingEvent = [[HyBidReportingEvent alloc] initWith:HyBidReportingEventType.SKOVERLAY_IMPRESSION
                                                                               adFormat:self.isRewarded ? HyBidReportingAdFormat.REWARDED : HyBidReportingAdFormat.FULLSCREEN
                                                                             properties:[NSDictionary dictionaryWithDictionary:reportingDictionary]];
            [[HyBid reportingManager] reportEventFor:reportingEvent];
        }
        
        [[HyBidVASTEventBeaconsManager shared] reportVASTEventWithType:HyBidReportingEventType.SKOVERLAY_IMPRESSION
                                                                    ad:self.ad
                                                               onTopOf:self.onTopOf];
        self.impressionEventFired = YES;
    }
}

- (void)storeOverlay:(SKOverlay *)overlay willStartDismissal:(SKOverlayTransitionContext *)transitionContext  API_AVAILABLE(ios(14.0)){
    [self overlay:overlay willStartDismissalSimulated:NO];
}

// A simulated dismissal never finishes, so only a real one makes adHasFocus wait. The simulated callback runs
// on the main queue after simulateSKOverlayDismissal may have been reset, so it says so itself (VMI-1821)
- (void)overlay:(SKOverlay *)overlay willStartDismissalSimulated:(BOOL)isSimulated API_AVAILABLE(ios(14.0)){
    if(!self.autoCloseTimerCompleted && !self.autoClosePerformsDefaultBehaviour) {
        [self updateTimerStateWithRemainingSeconds:[self getRemainingTimeForTimerType:HyBidSKOverlayTimerType_AutoClose]
                                    withTimerState:HyBidTimerState_Pause
                                      forTimerType:HyBidSKOverlayTimerType_AutoClose];
    }
    if ([overlay isEqual:self.overlay]) {
        self.isOverlayShown = NO;
        if (!isSimulated) {
            self.isDismissalInProgress = YES;
            self.isDismissalRequestedDuringPresentation = NO;
        }
    }
}

- (void)storeOverlay:(SKOverlay *)overlay didFinishDismissal:(SKOverlayTransitionContext *)transitionContext  API_AVAILABLE(ios(14.0)){
    if ([overlay isEqual:self.overlay]) {
        self.isOverlayShown = NO;
        self.isDismissalInProgress = NO;
        if (self.isEndCardPresentationAwaitingDismissal || self.isPresentationAwaitingDismissal) {
            self.isEndCardPresentationAwaitingDismissal = NO;
            self.isPresentationAwaitingDismissal = NO;
            [self presentWithAd:self.ad];
        }
    }
}
- (void)storeOverlay:(SKOverlay *)overlay didFailToLoadWithError:(NSError *)error  API_AVAILABLE(ios(14.0)){
    self.isSKOverlayPresentationStarted = NO;
    [self endPresentationInFlight];
    [[HyBidVASTEventBeaconsManager shared] reportVASTEventWithType:HyBidReportingEventType.SKOVERLAY_IMPRESSION_ERROR
                                                                ad:self.ad
                                                           onTopOf:self.onTopOf
                                                         errorCode:error.code];
    HyBidInterruptionHandler.shared.overlappingElementDelegate = nil;
    
    if ([overlay isEqual:self.overlay]) {
        self.isOverlayShown = NO;
        self.isEndCardPresentationAwaitingDismissal = NO;
        self.isEndCardDismissalAwaitingPresentation = NO;
        self.isDismissalInProgress = NO;
        self.isDismissalRequestedDuringPresentation = NO;
        self.isPresentationAwaitingDismissal = NO;
    }
}

// Simulating presenting/dismiss methods to load SKOverlay immediately after background mode and avoid its delay. SKOverlayTransitionContext is never use on our logic (no need to create an object of it)
- (void)simulateSKOverlayMethod:(HyBidSKOverlaySimulateMethod) method {
    if (@available(iOS 14.0, *)) {
        SKOverlay *overlay = self.overlay;
        if (!overlay ) { return; }

        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) { return; }

            SKOverlayTransitionContext *context = [SKOverlayTransitionContext alloc];

            switch (method) {
                case HyBidSKOverlayWillStartPresentation:
                    [strongSelf storeOverlay:overlay willStartPresentation:context];
                    break;
                case HyBidSKOverlayDidFinishPresentation:
                    [strongSelf storeOverlay:overlay didFinishPresentation:context];
                    break;
                case HyBidSKOverlayWillStartDismissal:
                    [strongSelf overlay:overlay willStartDismissalSimulated:YES];
                    break;
            }
        });
    }
}

#pragma mark HyBidSKOverlayDelegate

- (void)changeDelegateFor:(NSObject <HyBidSKOverlayDelegate> *)delegate {
    // The creative that hands over (the video, for its end card) must not keep its X hidden or its close held
    BOOL isPresentationInFlight = self.presentationInFlightTimer != nil;
    if (isPresentationInFlight) {
        [self notifyPresentationInFlight:NO];
    }
    self.delegate = delegate;
    if (isPresentationInFlight) {
        [self notifyPresentationInFlight:YES];
    }
}

#pragma mark HyBidInterruptionDelegate

- (void)adHasFocus {
    if (self.isDismissalInProgress || self.isDismissalRequestedDuringPresentation) {
        self.isPresentationAwaitingDismissal = YES;
        self.simulateSKOverlayDismissal = NO;
        return;
    }
    [self presentWithAd:self.ad];
    self.simulateSKOverlayDismissal = NO;
}

- (void)adHasNoFocus {
    // The overlay is dismissed below and adHasFocus presents it again, so a pending end card presentation must not block that
    self.isEndCardPresentationAwaitingDismissal = NO;
    self.isEndCardDismissalAwaitingPresentation = NO;
    self.isPresentationAwaitingDismissal = NO;
    if (![HyBidInterruptionHandler.shared hasOnlyAppLifeCycleInterruption]){
        self.isSecondViewPrepared = YES;
    } else if (!self.isSecondViewPrepared) {
        // The overlay goes to the background with the app, so its dismissal and the presentation on return are only simulated.
        // One that an earlier interruption already dismissed for real isn't on screen, so it is presented for real on return (VMI-1821)
        self.simulateSKOverlayDismissal = YES;
    }
    [self dismissEntirely:NO withAd:self.ad causedByAutoCloseTimerCompletion:NO];
}

- (void)endCardWillShow {
    [self endCardWillShowOnTopOf:HyBidOnTopOfTypeCOMPANION_AD];
}

- (void)customEndCardWillShow {
    [self endCardWillShowOnTopOf:HyBidOnTopOfTypeCUSTOM_ENDCARD];
}

- (void)endCardWillShowOnTopOf:(HyBidOnTopOfType)onTopOf {
    // A second end card (companion skipped or failed to load, then the custom end card) keeps the overlay
    // and endcarddelay of the first one, so only the switch from the creative gets a new presentation
    BOOL isAlreadyOnEndCard = self.onTopOf == HyBidOnTopOfTypeCOMPANION_AD || self.onTopOf == HyBidOnTopOfTypeCUSTOM_ENDCARD;
    self.endCardReadyToShow = YES;
    self.onTopOf = onTopOf;
    if (!isAlreadyOnEndCard) {
        [self endPresentationOnPreviousSurface];
    }
    [self updateTimerStateWithRemainingSeconds:[self getRemainingTimeForTimerType:HyBidSKOverlayTimerType_EndCardDelay]
                                withTimerState:HyBidTimerState_Start
                                  forTimerType:HyBidSKOverlayTimerType_EndCardDelay];
}

// The end card is a new surface, so only endcarddelay decides when the overlay presents on it (VMI-1744):
// a pending creative delay must not present it early, and an overlay still on screen from the creative
// is dismissed, so the end card gets its own presentation once the dismissal has finished and
// endcarddelay has elapsed.
- (void)endPresentationOnPreviousSurface {
    if (@available(iOS 14.0, *)) {
        if (!self.overlay) { return; }

        [self.delayTimer invalidate];
        self.delayTimer = nil;
        self.delayTimerNeeded = NO;

        if (!self.isOverlayShown) {
            // The creative presentation is already on its way, so dismiss it once it has finished
            self.isEndCardDismissalAwaitingPresentation = self.isSKOverlayPresentationStarted;
            return;
        }

        UIWindowScene *windowScene = self.simulateSKOverlayDismissal ? nil : [self getTopViewControllerRemovingStoreKitView:NO].view.window.windowScene;
        // Without a window scene the overlay can't be dismissed, so it stays on screen with the autoclose it has
        if (!windowScene && !self.simulateSKOverlayDismissal) { return; }

        // Autoclose applies to every presentation, so the end card one starts from the full offset
        if (!self.autoClosePerformsDefaultBehaviour) {
            [self.autoCloseTimer invalidate];
            self.autoCloseTimer = nil;
            self.autoCloseTimerNeeded = NO;
            self.autoCloseTimerCompleted = NO;
            self.autoCloseTimeRemaining = self.autoCloseOffset;
        }

        if (windowScene) {
            self.isEndCardPresentationAwaitingDismissal = YES;
            [SKOverlay dismissOverlayInScene:windowScene];
        } else {
            // A simulated dismissal never finishes, so endcarddelay presents on the end card directly
            self.isOverlayShown = NO;
        }
    }
}

- (void)productViewControllerDidFinish {
    if ([HyBidInterruptionHandler.shared hasOnlyAppLifeCycleInterruption]) { [self adHasFocus]; }
}

- (void)productViewControllerWillShow {
    [self adHasNoFocus];
}

- (void)feedbackViewWillShow {
    [self adHasNoFocus];
}

@end
