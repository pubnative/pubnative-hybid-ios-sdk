// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import "PNLiteVASTPlayerViewController.h"
#import "HyBidVASTParser.h"
#import "HyBidVASTTrackingEvents.h"
#import "HyBidVASTEventProcessor.h"
#import "HyBidVASTMediaFilePicker.h"
#import "UIApplication+PNLiteTopViewController.h"
#import "HyBidViewabilityNativeVideoAdSession.h"
#import "HyBidAd.h"
#import "HyBidAd+Internal.h"
#import "HyBidVideoAdCache.h"
#import "HyBidAdExperienceManager.h"
#import "HyBidURLDriller.h"
#import "HyBidError.h"
#import "HyBid.h"
#import "HyBidVASTIconUtils.h"
#import "HyBidEndCard.h"
#import "HyBidEndCardManager.h"
#import "HyBidEndCardView.h"
#import "HyBidEndCardView+Internal.h"
#import "HyBidAutomaticClickTrackingUtil.h"
#import "UIApplication+PNLiteTopViewController.h"
#import <StoreKit/SKOverlay.h>
#import "StoreKit/StoreKit.h"
#import <QuartzCore/QuartzCore.h>
#import "HyBidSkipOverlay.h"
#import "HyBidCloseButton.h"
#import "PNLiteOrientationManager.h"
#import "HyBidSKAdNetworkParameter.h"
#import "HyBidCustomClickUtil.h"
#import "HyBidVASTParserError.h"
#import "HyBidStoreKitUtils.h"
#import "PNLiteMRAIDModalViewController.h"
#import "HyBidDeeplinkHandler.h"
#import "HyBidOMIDAdSessionWrapper.h"
#import "HyBidOMIDVerificationScriptResourceWrapper.h"
#import "HyBidSKOverlayPresentationObserver.h"

#define kContentInfoContainerTag 2343

#if __has_include(<HyBid/HyBid-Swift.h>)
    #import <UIKit/UIKit.h>
    #import <HyBid/HyBid-Swift.h>
#else
    #import <UIKit/UIKit.h>
    #import "HyBid-Swift.h"
#endif

NSString * const PNLiteVASTPlayerStatusKeyPath         = @"status";
NSString * const PNLiteVASTPlayerBundleName            = @"player.resources";
NSString * const PNLiteVASTPlayerMuteImageName         = @"sound-off";
NSString * const PNLiteVASTPlayerUnMuteImageName       = @"sound-on";
NSString * const PNLiteVASTPlayerFullScreenImageName   = @"PNLiteFullScreen";
NSString * const PNLiteVASTPlayerOpenImageName         = @"PNLiteExternalLink1";

NSTimeInterval const PNLiteVASTPlayerDefaultLoadTimeout        = 20.0f;
NSTimeInterval const PNLiteVASTPlayerParseTimeoutMargin        = 1.0f;
NSTimeInterval const PNLiteVASTPlayerDefaultPlaybackInterval   = 0.25f;
// How much of the end of the timeline may be missing from the loaded media before reaching the end counts as a failure.
NSTimeInterval const PNLiteVASTPlayerLoadedMediaEndTolerance   = 1.0f;
// Progress bar fill animation runs slightly longer than the playback tick interval so each
// segment overlaps the next tick's update instead of leaving a visible gap between them.
NSTimeInterval const PNLiteVASTPlayerProgressBarAnimationOverlap = 0.05f;
CGFloat const PNLiteVASTPlayerViewProgressBottomConstant       = 0.0f;
CGFloat const PNLiteVASTPlayerViewProgressTrailingConstant      = 0.0f;
CGFloat const PNLiteVASTPlayerViewProgressLeadingConstant       = 0.0f;
CGFloat const PNLiteContentViewDefaultSize = 15.0f;
CGFloat const PNLiteMaxContentInfoHeight = 20.0f;
NSUInteger const PNLiteVASTPlayerCustomEndCardValue = 2;
NSUInteger const PNLiteVASTPlayerWrapperMaximumValue = 5;
CGSize buttonSize;

typedef enum : NSUInteger {
    PNLiteVASTPlayerState_IDLE = 1 << 0,
    PNLiteVASTPlayerState_LOAD = 1 << 1,
    PNLiteVASTPlayerState_READY = 1 << 2,
    PNLiteVASTPlayerState_PLAY = 1 << 3,
    PNLiteVASTPlayerState_PAUSE = 1 << 4
}PNLiteVASTPlayerState;

typedef enum : NSUInteger {
    PNLiteVASTPlaybackState_FirstQuartile = 1 << 0,
    PNLiteVASTPlaybackState_SecondQuartile = 1 << 1,
    PNLiteVASTPlaybackState_ThirdQuartile = 1 << 2,
    PNLiteVASTPlaybackState_FourthQuartile = 1 << 3
}PNLiteVASTPlaybackState;

typedef enum : NSUInteger {
    HyBidVASTInLineLevelError,
    HyBidVASTWrapperLevelError,
    HyBidVASTAdLevelError,
}HyBidVASTLevelErrorType;

HyBidCloseButton *closeButton;

#define HYBID_PNLiteVAST_CLOSE_BUTTON_TAG 1001
#define kAudioMuteSize 30
#define kIPadOS26ControlTopPadding 44.f
#define kIPadOS26ControlSidePadding 16.f
// How often a covered ad looks for the app screen over it to be gone (VMI-1946)
static const NSTimeInterval kAppScreenWatchInterval = 0.25;

@interface PNLiteVASTPlayerViewController ()<HyBidVASTEventProcessorDelegate, HyBidContentInfoViewDelegate, HyBidURLDrillerDelegate, HyBidInterruptionDelegate, HyBidEndCardViewDelegate, HyBidSkipOverlayDelegate, PNLiteOrientationManagerDelegate, HyBidCustomCTAViewDelegate, HyBidSKOverlayDelegate, HyBidSKOverlayPresentationObserver>

@property (nonatomic, assign) BOOL shown;
@property (nonatomic, assign) BOOL isSKOverlayPresentationInFlight;
@property (nonatomic, assign) BOOL isCloseHeldForSKOverlayPresentation;
// The closeButton global is shared by all players, so the in-flight updates go only to this player's own X
@property (nonatomic, weak) HyBidCloseButton *ownCloseButton;
@property (nonatomic, assign) BOOL wantsToPlay;
@property (nonatomic, assign) BOOL hasStyledFullScreenCTA;
@property (nonatomic, assign) BOOL muted;
@property (nonatomic, assign) BOOL fullScreen;
@property (nonatomic, assign) BOOL isAdSessionCreated;
@property (nonatomic, assign) BOOL endCardShown;
@property (nonatomic, assign) BOOL isMoviePlaybackFinished;
@property (nonatomic, assign) BOOL hasPlaybackFailed;
@property (nonatomic, assign) bool isCountdownTimerStarted;
@property (nonatomic, assign) PNLiteVASTPlayerState currentState;
@property (nonatomic, assign) PNLiteVASTPlaybackState playback;
@property (nonatomic, strong) NSURL *vastUrl;
@property (nonatomic, strong) NSString *vastString;
@property (nonatomic) HyBidAdFormatForVASTPlayer adFormat;
@property (nonatomic, strong) NSDictionary<NSString *, NSMutableArray<NSString *> *> *events;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *progressTrackingEvents;

@property (nonatomic, strong) HyBidVASTModel *hyBidVastModel;
@property (nonatomic, strong) HyBidVASTParser *vastParser;
@property (nonatomic, strong) HyBidVASTAd *vastAd;
@property (nonatomic, strong) HyBidVASTEventProcessor *vastEventProcessor;
@property (nonatomic, strong)NSArray *vastDocumentArray;

@property (nonatomic, strong) HyBidContentInfoView *contentInfoView;
@property (nonatomic, strong) HyBidAd *ad;
@property (nonatomic, strong) HyBidSkAdNetworkModel *skAdModel;
@property (nonatomic, strong) HyBidOMIDAdSessionWrapper *adSession;

@property (nonatomic, strong) NSTimer *loadTimer;
@property (nonatomic, strong) id playbackObserverToken;
// Fullscreen
@property (nonatomic, strong) UIView *viewContainer;
// Player
@property (nonatomic, strong) AVPlayer *player;
@property (nonatomic, strong) AVPlayerItem *playerItem;
@property (nonatomic, strong) AVPlayerLayer *layer;

// Player buttons
@property (nonatomic, strong) UIButton *btnMute;

// IBOutlets
@property (weak, nonatomic) IBOutlet UIButton *btnOpenOffer;
@property (weak, nonatomic) IBOutlet UIActivityIndicatorView *loadingSpin;
@property (weak, nonatomic) IBOutlet UIView *contentInfoViewContainer;
@property (weak, nonatomic) IBOutlet UIProgressView *viewProgress;
@property (weak, nonatomic) IBOutlet NSLayoutConstraint *contentInfoViewWidthConstraint;
@property (weak, nonatomic) IBOutlet NSLayoutConstraint *btnOpenOfferBottomConstraint;
@property (weak, nonatomic) IBOutlet NSLayoutConstraint *btnOpenOfferLeadingConstraint;
@property (weak, nonatomic) IBOutlet NSLayoutConstraint *viewSkipTopConstraint;
@property (weak, nonatomic) IBOutlet NSLayoutConstraint *viewSkipTrailingConstraint;
@property (weak, nonatomic) IBOutlet NSLayoutConstraint *contentInfoViewContainerTopConstraint;
@property (weak, nonatomic) IBOutlet NSLayoutConstraint *contentInfoViewContainerLeadingConstraint;
@property (weak, nonatomic) IBOutlet NSLayoutConstraint *viewProgressLeadingConstraint;
@property (weak, nonatomic) IBOutlet NSLayoutConstraint *viewProgressBottomConstraint;
@property (weak, nonatomic) IBOutlet NSLayoutConstraint *viewProgressTrailingConstraint;
@property (nonatomic, strong) UIView *progressFillView;
@property (nonatomic, strong) NSLayoutConstraint *progressFillWidthConstraint;

@property (nonatomic, strong) NSMutableArray<HyBidEndCard *> *endCards;
@property (nonatomic, strong) HyBidEndCardManager *endCardManager;
@property (nonatomic, strong) HyBidEndCardView *endCardView;
@property (nonatomic, strong) NSMutableArray<NSString *> *vastCompanionsClicksThrough;
@property (nonatomic) HyBidInterstitialActionBehaviour fullscreenClickabilityBehaviour;
@property (nonatomic, assign) HyBidCountdownStyle countdownStyle;
@property (nonatomic, strong) HyBidSkipOverlay *skipOverlay;
@property (nonatomic, strong) NSString *iconPositionX;
@property (nonatomic, strong) NSString *iconPositionY;
@property (nonatomic, assign) BOOL skipOverlayConstraintsAdded;
@property (nonatomic, assign) BOOL sdkAutoStorekitEnabled;
@property (nonatomic, assign) BOOL hasTrackedVideoClick;
@property (nonatomic, assign) BOOL hasTrackedClickEvent;
@property (nonatomic, assign) BOOL hasTrackedCompanionClick;
@property (nonatomic, assign) BOOL hasTrackedCompanionClickEvent;
@property (nonatomic, strong) NSMutableSet<HyBidEndCard *> *trackedEndCards;
@property (nonatomic, assign) BOOL isCustomCTAValid;
@property (nonatomic, assign) BOOL hasFiredStartEvent;
@property (nonatomic, strong) HyBidVASTCTAButton *ctaButton;
@property (nonatomic, strong) NSArray *vastArray;
@property (nonatomic, strong) NSArray *vastCachedArray;
@property (nonatomic, strong) NSMutableArray<NSString *> *vastCompanionsClicksTracking;
@property (nonatomic, strong) NSMutableArray<NSString *> *vastVideoClicksTracking;
@property (nonatomic, strong) NSMutableArray<NSString *> *vastImpressions;
@property (nonatomic, assign) BOOL hideUserInterfaceElementsForBrandExperience;
@property (nonatomic, assign) BOOL isAutoStoreKit;
@property (nonatomic, assign) BOOL vastPlayerHasElementOnTop;
@property (nonatomic, assign) BOOL resumesOnNextAppearance;
@property (nonatomic, strong) HyBidAdAttributionCustomClickAdsWrapper* aakCustomClickAd;
@property (nonatomic, strong) HyBidEndCard* currentEndCard;
@property (nonatomic, assign) BOOL adHasBeenReplayed;
@property (nonatomic, assign) BOOL interruptionHandlerActivated;
@property (nonatomic, strong) UIView *watermarkView;
@property (nonatomic, assign) BOOL isCoveredByAppScreen;
@property (nonatomic, strong) NSTimer *appScreenWatchTimer;
@property (nonatomic, assign) BOOL hasClosedOnScreen;
@property (nonatomic, weak) UIViewController *coveringAppScreen;

@end

@implementation PNLiteVASTPlayerViewController

// MARK: - Close Button Position

typedef enum {
    TOP_LEFT,
    TOP_RIGHT
} HyBidVASTButtonPosition;

#pragma mark NSObject

- (instancetype)initPlayerWithAdModel:(HyBidAd *)adModel withAdFormat:(HyBidAdFormatForVASTPlayer)adFormat {
    self.adFormat = adFormat;
    self.ad = adModel;
    self.skAdModel = adModel.isUsingOpenRTB ? [adModel getOpenRTBSkAdNetworkModel] : [adModel getSkAdNetworkModel];
    self = [self init];
    return self;
}

- (instancetype)init {
    if (self.adFormat == HyBidAdFormatInterstitial || self.adFormat == HyBidAdFormatRewarded) {
        self = [super initWithNibName:@"PNLiteVASTPlayerFullScreenViewController" bundle:[self getBundle]];
    } else {
        self = [super initWithNibName:@"PNLiteVASTPlayerViewController" bundle:[self getBundle]];
    }
    if (self) {
        [HyBidVASTTracker cleanTriggeredTrackersList];
        [self prepareValuesForPlayback];
    }
    return self;
}

- (void)prepareValuesForPlayback {
    
    self.isCustomCTAValid = [HyBidCustomCTAView isCustomCTAValidWithAd:self.ad];
    [self setHiddenBtnOpenOffer: self.adFormat == HyBidAdFormatBanner ? NO : self.isCustomCTAValid];
    if (!self.adHasBeenReplayed) { self.state = PNLiteVASTPlayerState_IDLE; }
    [self determineFullscreenClickabilityBehaviourForAd:self.ad];
    if (self.adFormat == HyBidAdFormatRewarded) {
        [self determineRewardedSkipOffsetForAd:self.ad];
    }
    self.playback = PNLiteVASTPlaybackState_FirstQuartile;
    if (self.adFormat == HyBidAdFormatBanner) {
        self.muted = YES;
    } else {
        if (self.ad.audioState) {
            self.muted = [self isAdAudioMuted:[self audioStatusFromString:self.ad.audioState]];
        } else {
            self.muted = [self isAdAudioMuted:HyBidConstants.audioStatus];
        }
    }
    self.sdkAutoStorekitEnabled = [HyBidSKAdNetworkViewController isAutoStorekitEnabledForAd:self.ad];
    [self setAdAudioMuted:self.muted];
    self.canResize = YES;
    self.endCardManager = [[HyBidEndCardManager alloc] init];
    self.events = [[NSDictionary alloc] init];
    self.progressTrackingEvents = [NSMutableDictionary new];
    self.customCTADelegate = self;
    self.skOverlayDelegate = self;
    self.endCards = [[NSMutableArray alloc] init];
    self.vastCompanionsClicksThrough = [[NSMutableArray alloc] init];
    self.vastCompanionsClicksTracking = [[NSMutableArray alloc] init];
    self.vastVideoClicksTracking = [[NSMutableArray alloc] init];
    self.vastImpressions = [[NSMutableArray alloc] init];
    self.hideUserInterfaceElementsForBrandExperience = YES;
    buttonSize = [HyBidCloseButton buttonDefaultSize];
    self.aakCustomClickAd = [[HyBidAdAttributionCustomClickAdsWrapper alloc] initWithAd:self.ad
                                                                               adFormat:self.adFormat == HyBidAdFormatBanner
                                                                                       ? HyBidReportingAdFormat.BANNER
                                                                                       : self.adFormat == HyBidAdFormatInterstitial
                                                                                            ? HyBidReportingAdFormat.FULLSCREEN
                                                                                            : HyBidReportingAdFormat.REWARDED];
}

- (void)dealloc {
    [self close];
}

#pragma mark UIViewController

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    
    if (!self.watermarkView) {
        [self addMediationWatermarkView];
    }
    
    if (self.layer && self.player.currentItem.presentationSize.width > 0 && self.player.currentItem.presentationSize.height > 0) {
        CGSize videoSize = self.player.currentItem.presentationSize;
        CGFloat aspectRatio = videoSize.width / videoSize.height;
        CGRect layerFrame = CGRectZero;
        CGRect safeArea = self.view.safeAreaLayoutGuide.layoutFrame;
        layerFrame.size.width = MIN(CGRectGetWidth(safeArea), CGRectGetHeight(safeArea) * aspectRatio);
        layerFrame.size.height = layerFrame.size.width / aspectRatio;
        layerFrame.origin.x = CGRectGetMidX(safeArea) - (CGRectGetWidth(layerFrame) / 2.0);
        layerFrame.origin.y = CGRectGetMidY(safeArea) - (CGRectGetHeight(layerFrame) / 2.0);
        self.layer.frame = layerFrame;
    }
    
    UIRectCorner corners = [self.ad ctaData].location == HyBidCTALocationBottom_down
                         ? UIRectCornerAllCorners
                         : UIRectCornerTopLeft|UIRectCornerBottomLeft;
    [self setRoundedCornersOf:self.btnOpenOffer corners:corners radius:CGSizeMake([self.ad ctaData].cornerRadius, [self.ad ctaData].cornerRadius)];
    [self settingCTAPosition];
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
    
    __weak typeof(self) weakSelf = self;
    [coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext>  _Nonnull context) {
        [weakSelf pn_updateOverlayPositionsForCurrentLayout];
    } completion:^(id<UIViewControllerTransitionCoordinatorContext>  _Nonnull context) {
        [weakSelf pn_updateOverlayPositionsForCurrentLayout];
    }];
}

- (void)setCloseButtonPosition:(HyBidVASTButtonPosition)position withLayerFrame:(CGRect)frame
{
    CGFloat skipOverlayX;
    
    switch (position) {
        case TOP_LEFT:
            skipOverlayX = CGRectGetMinX(frame);
            break;
        case TOP_RIGHT:
            skipOverlayX = CGRectGetMaxX(frame) - buttonSize.width;
            break;
    }
    
    self.skipOverlay.frame = CGRectMake(skipOverlayX, frame.origin.y, buttonSize.width, buttonSize.height);
    if (!self.skipOverlayConstraintsAdded) {
        [self updateSkipOverlayConstraintsWithLayerFrame:frame];
        self.skipOverlayConstraintsAdded = YES;
    }
}

- (void)setMuteButtonPosition:(HyBidVASTButtonPosition)position withLayerFrame:(CGRect)frame
{
    switch (position) {
        case TOP_LEFT:
            self.btnMute.frame = CGRectMake(CGRectGetMinX(frame), frame.origin.y, kAudioMuteSize, kAudioMuteSize);
            break;
        case TOP_RIGHT:
            self.btnMute.frame = CGRectMake(CGRectGetMaxX(frame) - kAudioMuteSize, frame.origin.y, kAudioMuteSize, kAudioMuteSize);
            break;
    }
}

- (void)updateSkipOverlayConstraintsWithLayerFrame:(CGRect)layerFrame {
    CGFloat skipOverlayY = CGRectGetMinY(layerFrame);
    if (self.skipOverlay.superview != self.view) {
        return;
    }
    if ([self pn_shouldApplyIPadOS26ControlInsets]) {
        skipOverlayY = MAX(skipOverlayY, kIPadOS26ControlTopPadding);
    }
    NSLayoutConstraint *trailingConstraint = [NSLayoutConstraint constraintWithItem:self.skipOverlay attribute:NSLayoutAttributeTrailing relatedBy:NSLayoutRelationEqual toItem:self.view attribute:NSLayoutAttributeTrailing multiplier:1.0 constant:0];
    NSLayoutConstraint *topConstraint = [NSLayoutConstraint constraintWithItem:self.skipOverlay attribute:NSLayoutAttributeTop relatedBy:NSLayoutRelationEqual toItem:self.view attribute:NSLayoutAttributeTop multiplier:1.0 constant:skipOverlayY];
    
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSLayoutConstraint activateConstraints:@[trailingConstraint, topConstraint]];
    });
}

- (void)viewDidLoad {
    self.btnMute = [[UIButton alloc]initWithFrame:CGRectMake(0, 0, 30, 30)];
    [self.btnMute addTarget:self action:@selector(btnMutePush:) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview: self.btnMute];
    [self setAdAudioMuted:self.muted];
    if (self.fullscreenClickabilityBehaviour == HB_ACTION_BUTTON) {
        [self.btnOpenOffer setImage:[self bundledImageNamed:PNLiteVASTPlayerOpenImageName] forState:UIControlStateNormal];
    } else {
        [self setHiddenBtnOpenOffer: self.adFormat == HyBidAdFormatBanner ? YES: self.isCustomCTAValid];
    }

    [self setViewPositionConstraints:self.btnMute position:TOP_RIGHT];

    NSString *vast = self.ad.isUsingOpenRTB ? self.ad.openRtbVast: self.ad.vast ;
    
    // A cached ad keeps its documents, wrapper included, in vastCachedArray; vastArray is filled only on the string path.
    NSArray *iconVastArray = self.vastCachedArray.count > 0 ? self.vastCachedArray : self.vastArray;
    [[[HyBidVASTIconUtils alloc] init] getVASTIconFrom:iconVastArray vastString:vast completion:^(NSArray<HyBidVASTIcon *> *icons, NSError *error) {
        HyBidVASTIcon *icon = [self getIconFromArray:icons];
        if (icon != nil) {
            [self setupContentInfoView:icon];
        } else {
            [self setupContentInfoView];
        }
    }];
    
    self.vastString = vast;
    self.contentInfoView.delegate = self;
    self.endCardShown = NO;
    self.isCountdownTimerStarted = NO;
    [self hideUserInterfaceVideoElementsWith:self.ad hideByDefault:NO isOnClick:NO];
    [self setupProgressFillView];
}

- (void)setupProgressFillView {
    if (self.progressFillView) {
        [self.progressFillWidthConstraint setActive:NO];
        [self.progressFillView removeFromSuperview];
        self.progressFillView = nil;
        self.progressFillWidthConstraint = nil;
    }
    
    [self.viewProgress setTintColor:[UIColor clearColor]];
    [self.viewProgress setTrackTintColor:[UIColor clearColor]];
    self.viewProgress.backgroundColor = [UIColor darkGrayColor];

    self.progressFillView = [[UIView alloc] init];
    self.progressFillView.backgroundColor = [UIColor colorWithWhite:0.8 alpha:1.0];
    self.progressFillView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.viewProgress addSubview:self.progressFillView];

    self.progressFillWidthConstraint = [self.progressFillView.widthAnchor constraintEqualToConstant:0];
    [NSLayoutConstraint activateConstraints:@[
        [self.progressFillView.leadingAnchor constraintEqualToAnchor:self.viewProgress.leadingAnchor],
        [self.progressFillView.topAnchor constraintEqualToAnchor:self.viewProgress.topAnchor],
        [self.progressFillView.bottomAnchor constraintEqualToAnchor:self.viewProgress.bottomAnchor],
        self.progressFillWidthConstraint
    ]];
}

- (HyBidVASTIcon *)getIconFromArray:(NSArray<HyBidVASTIcon *> *)icons
{
    for(HyBidVASTIcon *icon in icons) {
        if(icon != nil &&
           [icon.staticResources count] > 0 &&
           ![icon.staticResources.firstObject.content isEqualToString:@""]) {
            return icon;
        } else {
            continue;
        }
    }
    return nil;
}

- (HyBidContentInfoView *)getContentInfoView:(HyBidAd *)ad fromContentInfoView:(HyBidContentInfoView *)contentInfoView
{
    return contentInfoView == nil ? [ad getContentInfoView] : [ad getContentInfoViewFrom:contentInfoView];
}

- (void)setupContentInfoView
{
    [self setupContentInfoView:nil];
}

- (void)setupContentInfoView:(HyBidVASTIcon *)icon {
    if (self.ad != nil && self.contentInfoViewContainer != nil) {
        
        for (UIView *subview in self.contentInfoViewContainer.subviews) {
            [subview removeFromSuperview];
        }
        HyBidVASTIconUtils *utils = [[HyBidVASTIconUtils alloc] init];
        HyBidContentInfoView *contentInfoViewFromIcon = [utils parseContentInfo:icon display:[self.ad determineContentInfoDisplay] clickAction: [self.ad determineContentInfoIconClickAction]];
        HyBidContentInfoView *contentInfoView = [self getContentInfoView:self.ad fromContentInfoView:contentInfoViewFromIcon];

        if (contentInfoView != nil) {
            [contentInfoView setIconSize: CGSizeMake([icon.width doubleValue], [icon.height doubleValue])];
            [self addContentInfoInContainer:self.contentInfoViewContainer withIcon:icon withSize: contentInfoView.frame.size];
            self.contentInfoViewContainer.tag = kContentInfoContainerTag;
            contentInfoView.delegate = self;
            [self.contentInfoViewContainer setIsAccessibilityElement:NO];
            [self.contentInfoViewContainer addSubview:contentInfoView];

            if (contentInfoViewFromIcon != nil && contentInfoViewFromIcon.viewTrackers != nil && [contentInfoViewFromIcon.viewTrackers count] > 0) {
                NSMutableArray *stringViewTrackers = [NSMutableArray new];
                for (HyBidVASTIconViewTracking *viewTracking in contentInfoViewFromIcon.viewTrackers) {
                    [stringViewTrackers addObject:[viewTracking content]];
                }
                [[[HyBidVASTEventProcessor alloc] init] sendVASTUrls:stringViewTrackers withType:HyBidVASTImpressionURL];
            }
            
            if (contentInfoViewFromIcon != nil && contentInfoViewFromIcon.clickTrackers != nil && [contentInfoViewFromIcon.clickTrackers count] > 0) {
                NSMutableArray *stringViewTrackers = [NSMutableArray new];
                for (HyBidVASTIconViewTracking *clickTracking in contentInfoViewFromIcon.clickTrackers) {
                    [stringViewTrackers addObject:[clickTracking content]];
                }
                [[[HyBidVASTEventProcessor alloc] init] sendVASTUrls:stringViewTrackers withType:HyBidVASTIconClickTrackingURL];
            }
        }
    }
}

- (void)addContentInfoInContainer:(UIView*) containerView withIcon:(HyBidVASTIcon *) icon withSize:(CGSize) iconSize {

    containerView.translatesAutoresizingMaskIntoConstraints = false;

    [[containerView.widthAnchor constraintGreaterThanOrEqualToConstant: iconSize.width] setActive: YES];
    [[containerView.heightAnchor constraintEqualToConstant: iconSize.height] setActive: YES];

    [self addingConstrainstForDynamicPosition:containerView icon:icon];
    
}

- (void)addingConstrainstForDynamicPosition:(UIView *) contentInfoViewContainer icon:(HyBidVASTIcon *) icon {
    
    contentInfoViewContainer.translatesAutoresizingMaskIntoConstraints = false;
    NSString *xPosition;
    xPosition = @"left";
    // ContentInfo: Hardcoding xPosition to left and yPosition to bottom
//    if (icon.xPosition){
//        xPosition = icon.xPosition;
//    } else {
//        xPosition = @"left";
//    }

    NSString *yPosition;
    yPosition = @"bottom";
//    if (icon.yPosition){
//        yPosition = icon.yPosition;
//    } else {
//        yPosition = @"bottom";
//    }

    if([xPosition isEqualToString: @"right"]){
        if (@available(iOS 11.0, *)) {
            [[contentInfoViewContainer.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor] setActive: YES];
        } else {
            [[contentInfoViewContainer.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor] setActive: YES];
        }
    } else {
        if (@available(iOS 11.0, *)) {
            [[contentInfoViewContainer.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor] setActive: YES];
        } else {
            [[contentInfoViewContainer.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor] setActive: YES];
        }
    }

    if([yPosition isEqualToString: @"bottom"]){
        [[contentInfoViewContainer.bottomAnchor constraintEqualToAnchor:self.viewProgress.topAnchor] setActive: YES];
    } else {
        if (@available(iOS 11.0, *)) {
            [[contentInfoViewContainer.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor] setActive: YES];
        } else {
            [[contentInfoViewContainer.topAnchor constraintEqualToAnchor:self.view.topAnchor] setActive: YES];
        }
    }
    
    self.iconPositionX = xPosition;
    self.iconPositionY = yPosition;
}

- (void)addingConstrainsForEndcard {
    if (self.endCardView == nil) {return;}
    [self.endCardView setTranslatesAutoresizingMaskIntoConstraints:NO];
    [[self.endCardView.topAnchor constraintEqualToAnchor:self.view.topAnchor] setActive:YES];
    [[self.endCardView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor] setActive:YES];
    [[self.endCardView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor] setActive:YES];
    [[self.endCardView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor] setActive:YES];
}


- (void)viewDidAppear:(BOOL)animated {
    if (self.isMoviePlaybackFinished) {return;}
    if (self.adFormat != HyBidAdFormatBanner) {
        if (self.resumesOnNextAppearance) {
            [self resumeAd];
        }
        if (self.hasStyledFullScreenCTA) {return;}
        self.hasStyledFullScreenCTA = YES;
        [self settingCTAStyle];
        return;
    }
    if(self.wantsToPlay) {
        self.shown = YES;
        [self setState:PNLiteVASTPlayerState_PLAY];
    }
    [self settingCTAStyle];
}

- (void)viewDidDisappear:(BOOL)animated {
    if (self.adFormat != HyBidAdFormatBanner) {return;}
    [self stop];
    self.shown = NO;
}

#pragma mark - PUBLIC -

- (void)loadWithVastUrl:(NSURL*)url {
    @synchronized (self) {
        self.vastUrl = url;
        [self setState:PNLiteVASTPlayerState_LOAD];
    }
}

- (void)loadWithVastString:(NSString *)vast {
    @synchronized (self) {
        self.vastString = vast;
        
        NSData *vastData = [self.vastString dataUsingEncoding:NSUTF8StringEncoding];
        self.vastDocumentArray = [[NSArray alloc] initWithObjects:vastData, nil];
        
        [self setState:PNLiteVASTPlayerState_LOAD];
    }
}

- (HyBidVideoAdCacheItem *)loadAdModel {
    HyBidVideoAdCacheItem *videoAdCacheItem = self.ad.videoAdCacheItem;
    if (!videoAdCacheItem && self.ad.zoneID.length > 0) {
        videoAdCacheItem = [[HyBidVideoAdCache sharedInstance] retrieveVideoAdCacheItemFromCacheWithZoneID:self.ad.zoneID];
    }
    if (videoAdCacheItem) {
        [self loadWithVideoAdCacheItem:videoAdCacheItem];
    } else {
        [self loadWithVastString:self.ad.isUsingOpenRTB ? self.ad.openRtbVast : self.ad.vast];
    }
    return videoAdCacheItem;
}

- (void)loadWithVideoAdCacheItem:(HyBidVideoAdCacheItem *)videoAdCacheItem {
    @synchronized (self) {
        self.videoAdCacheItem = videoAdCacheItem;
        
        if (self.videoAdCacheItem.vastModel && self.vastString == nil) {
            self.vastString = [self.videoAdCacheItem.vastModel vastString];
        }
        
        NSData *vastData = [self.vastString dataUsingEncoding:NSUTF8StringEncoding];
        self.vastDocumentArray = [[NSArray alloc] initWithObjects:vastData, nil];
        
        [self setState:PNLiteVASTPlayerState_LOAD];
    }
}

- (void)play {
    @synchronized (self) {
        if (!self.isMoviePlaybackFinished) {
            self.shown = YES;
            [self startAdSession];
            [self setState:PNLiteVASTPlayerState_PLAY];
        }
    }
}

- (void)pause {
    @synchronized (self) {
        [self setState:PNLiteVASTPlayerState_PAUSE];
    }
}

#pragma mark App screens over the fullscreen ad (VMI-1946)

// The SDK's own screens (App Store page, in-ad browser, feedback page) are interruptions of their own. Any other
// screen the SDK presents on the fullscreen ad must be added here, or it pauses the ad as an app screen as well.
// test_sdkScreens_areNotAppScreens fails if the in-ad browser loses the Objective-C name looked up here
+ (BOOL)isSDKScreen:(UIViewController *)viewController {
    static Class internalBrowserClass;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        internalBrowserClass = NSClassFromString(@"HyBidInternalWebBrowserNavigationController");
    });
    return [viewController isKindOfClass:[SKStoreProductViewController class]]
        || [viewController isKindOfClass:[PNLiteMRAIDModalViewController class]]
        || (internalBrowserClass && [viewController isKindOfClass:internalBrowserClass]);
}

- (void (^)(void))hostViewController:(UIViewController *)hostViewController willPresentViewController:(UIViewController *)viewController completion:(void (^)(void))completion {
    // The SKOverlay must be gone before the screen comes up, or it stays over the app's screen, so cover first when UIKit will take
    // the present. It won't while the host is in a transition (that present is deferred) or has no window or already presents
    BOOL presentsNow = hostViewController.viewIfLoaded.window && !hostViewController.presentedViewController
        && !hostViewController.isBeingPresented && !hostViewController.isBeingDismissed;
    if (presentsNow) {
        [self coverByAppScreen:viewController onHostViewController:hostViewController];
    }
    __weak typeof(self) weakSelf = self;
    __weak UIViewController *weakHost = hostViewController;
    return ^{
        // UIKit defers a present asked for while another transition runs (e.g. the ad's own present), so it is on the host only now
        [weakSelf hostViewController:weakHost didAskToPresentViewController:viewController];
        if (completion) { completion(); }
    };
}

- (void)hostViewController:(UIViewController *)hostViewController didAskToPresentViewController:(UIViewController *)viewController {
    if (!hostViewController) { return; }
    if (hostViewController.presentedViewController == viewController) {
        [self coverByAppScreen:viewController onHostViewController:hostViewController];
    } else if (self.isCoveredByAppScreen && self.coveringAppScreen == viewController) {
        // UIKit refused the present after all, or the screen is already gone: nothing is over the ad
        [self endAppScreenCoverGivingFocusBack:YES];
    }
}

- (void)coverByAppScreen:(UIViewController *)screen onHostViewController:(UIViewController *)hostViewController {
    if ([PNLiteVASTPlayerViewController isSDKScreen:screen]) { return; }
    // A fullscreen screen removes the host's view, so the host appears again when it goes away; other styles tell the host nothing
    BOOL hostAppearsAgain = screen.modalPresentationStyle == UIModalPresentationFullScreen
        || screen.modalPresentationStyle == UIModalPresentationCurrentContext;
    [self coverByAppScreenOnHostViewController:hostViewController watchingForItToGo:!hostAppearsAgain];
    if (self.isCoveredByAppScreen && !self.coveringAppScreen) {
        self.coveringAppScreen = screen;
    }
}

- (void)hostViewControllerDidAppear:(UIViewController *)hostViewController {
    if (self.isCoveredByAppScreen) {
        // A cover comes only after the first appearance: UIKit defers a screen asked for during the ad's own present until that is done
        [self uncoverIfAppScreenGoneFromHostViewController:hostViewController];
        return;
    }
    [self play];
}

- (void)hostViewControllerDidDisappear:(UIViewController *)hostViewController {
    // A fullscreen screen over the host makes it disappear without being dismissed, while the ad is still the one shown
    UIViewController *presented = hostViewController.presentedViewController;
    if (hostViewController.isBeingDismissed) {
        // The ad leaves with the screen over it, so nothing comes back to give the focus to. stop only pauses while
        // an end card is on top, so the cover must end here, or its watch would bring the SKOverlay back over the app
        if (self.isCoveredByAppScreen) {
            [self endAppScreenCoverGivingFocusBack:NO];
        }
        // The host already reported this dismiss, so a close held for the SKOverlay, by the video or the end card,
        // must not report a second one
        self.isCloseHeldForSKOverlayPresentation = NO;
        [self.endCardView dropCloseHeldForSKOverlayPresentation];
        [self stop];
        return;
    }
    if (presented && ![PNLiteVASTPlayerViewController isSDKScreen:presented]) {
        // The host only disappears under a screen that removes its view, so it appears again when the screen goes away
        [self coverByAppScreenOnHostViewController:hostViewController watchingForItToGo:NO];
        return;
    }
    [self stop];
}

- (void)coverByAppScreenOnHostViewController:(UIViewController *)hostViewController watchingForItToGo:(BOOL)watchesForScreenGone {
    // A present that finishes after the ad closed must not leave a cover in the shared handler
    if (self.isCoveredByAppScreen || self.hasClosedOnScreen) { return; }
    self.isCoveredByAppScreen = YES;
    [HyBidInterruptionHandler.shared appScreenDidCoverAd];
    if (!watchesForScreenGone) { return; }
    // UIKit tells the host nothing when a sheet, an alert or an over-fullscreen screen dismisses itself, so look for it while the ad is covered
    __weak typeof(self) weakSelf = self;
    __weak UIViewController *weakHost = hostViewController;
    self.appScreenWatchTimer = [NSTimer scheduledTimerWithTimeInterval:kAppScreenWatchInterval repeats:YES block:^(NSTimer *timer) {
        [weakSelf uncoverIfAppScreenGoneFromHostViewController:weakHost];
    }];
}

- (void)uncoverIfAppScreenGoneFromHostViewController:(UIViewController *)hostViewController {
    if (!self.isCoveredByAppScreen || hostViewController.presentedViewController) { return; }
    // Gives the focus back unless something else still interrupts the ad, and the ad resumes from adHasFocus
    [self endAppScreenCoverGivingFocusBack:YES];
}

- (void)endAppScreenCoverGivingFocusBack:(BOOL)givesFocusBack {
    [self.appScreenWatchTimer invalidate];
    self.appScreenWatchTimer = nil;
    self.isCoveredByAppScreen = NO;
    self.coveringAppScreen = nil;
    if (givesFocusBack) {
        [HyBidInterruptionHandler.shared appScreenDidUncoverAd];
    } else {
        [HyBidInterruptionHandler.shared adDidCloseWhileCoveredByAppScreen];
    }
}

- (void)stop {
    @synchronized (self) {
        if (self.vastPlayerHasElementOnTop) {
            if (!self.isMoviePlaybackFinished) {
                [self setState:PNLiteVASTPlayerState_PAUSE];
                if(self.adFormat == HyBidAdFormatBanner) {
                    self.shown = NO;
                }
            }
        } else {
            [self stopAdSession];
            [self setState:PNLiteVASTPlayerState_IDLE];
        }
    }
}

#pragma mark - PRIVATE -

- (void)determineFullscreenClickabilityBehaviourForAd:(HyBidAd *)ad {
    if (self.adFormat != HyBidAdFormatBanner && (self.isCustomCTAValid ||
                                                (![HyBidSKOverlay isValidToCreateSKOverlayWithModel:self.skAdModel] && self.isCustomCTAValid))) {
        return;
    }
    
    if (ad.fullscreenClickability) {
        if ([ad.fullscreenClickability boolValue]) {
            if ([HyBidAdExperienceManager isBrandAd:ad]) {
                self.fullscreenClickabilityBehaviour = HB_ACTION_BUTTON;
            } else {
                self.fullscreenClickabilityBehaviour = HB_CREATIVE;
            }
        } else {
            self.fullscreenClickabilityBehaviour = HB_ACTION_BUTTON;
        }
    } else {
        if ([HyBidAdExperienceManager isBrandAd:ad]) {
            self.fullscreenClickabilityBehaviour = HB_ACTION_BUTTON;
        } else {
            self.fullscreenClickabilityBehaviour = HyBidConstants.interstitialActionBehaviour;
        }
    }
}

- (void)hideUserInterfaceVideoElementsWith:(HyBidAd *)ad hideByDefault:(BOOL)hideByDefault isOnClick:(BOOL)onClick {
    
    if (![HyBidAdExperienceManager isBrandAd:self.ad] ||
        !self.ad.hideControls) {
        if (self.skipOverlay) { [self.skipOverlay setHidden:hideByDefault]; }
        if (self.btnMute) { [self.btnMute setHidden:hideByDefault]; }
        if (self.viewProgress) { [self.viewProgress setHidden:hideByDefault]; }
        return;
    }
    
    if (onClick) {
        self.hideUserInterfaceElementsForBrandExperience = !self.hideUserInterfaceElementsForBrandExperience;
        if (self.skipOverlay) { [self.skipOverlay setHidden:self.hideUserInterfaceElementsForBrandExperience]; }
        if (self.btnMute) { [self.btnMute setHidden:self.hideUserInterfaceElementsForBrandExperience]; }
        if (self.viewProgress) { [self.viewProgress setHidden:self.hideUserInterfaceElementsForBrandExperience]; }
    } else if (self.hideUserInterfaceElementsForBrandExperience) {
        if (self.skipOverlay) { [self.skipOverlay setHidden:YES]; }
        if (self.btnMute) { [self.btnMute setHidden:YES]; }
        if (self.viewProgress) { [self.viewProgress setHidden:YES]; }
    }
}

- (IBAction)videoTapped:(UITapGestureRecognizer *)sender {
    if (self.fullscreenClickabilityBehaviour == HB_CREATIVE && !self.endCardShown) {
        [self btnOpenOfferPush:nil];
    }
    if (self.isMoviePlaybackFinished && ![self isHideEnabled]) {
        [self hideUserInterfaceVideoElementsWith:self.ad hideByDefault:YES isOnClick:NO];
    } else {
        [self hideUserInterfaceVideoElementsWith:self.ad hideByDefault:NO isOnClick:YES];
    }
}

- (void)startAdSession {
    if (!self.isAdSessionCreated) {
        NSMutableArray *scriptResources = [[NSMutableArray alloc] init];
        HyBidVASTAd *playedAd = [self.hyBidVastModel playedAd];

        if (playedAd) {
            NSArray<HyBidVASTVerification *> *adVerifications = [[playedAd inLine] adVerifications];

            if (adVerifications) {
                for (HyBidVASTVerification *verification in adVerifications) {
                    if (verification) {
                        for (HyBidVASTJavaScriptResource *res in [verification javaScriptResource]) {
                            NSString *urlString = [res url];
                            NSString *vendor = [verification vendor];
                            NSString *params = [[verification verificationParameters] content];

                            if (urlString.length != 0 && vendor.length != 0 && params.length != 0) {
                                HyBidOMIDVerificationScriptResourceWrapper *scriptResource =
                                    [[HyBidOMIDVerificationScriptResourceWrapper alloc] initWithURL:[NSURL URLWithString:urlString]
                                                                                     vendorKey:vendor
                                                                                    parameters:params];

                                if (scriptResource.verificationScriptResource) {
                                    [scriptResources addObject:scriptResource.verificationScriptResource];
                                }
                            }
                        }
                    }
                }
            }
        }

        self.adSession = [[HyBidViewabilityNativeVideoAdSession sharedInstance] createOMIDAdSessionforNativeVideo:self.view withScript:scriptResources];
 
        if (self.contentInfoView) {
            [[HyBidViewabilityNativeVideoAdSession sharedInstance] addFriendlyObstruction:self.contentInfoView toOMIDAdSession:self.adSession withReason:@"This view is related to Content Info" isInterstitial:(self.adFormat == HyBidAdFormatInterstitial || self.adFormat == HyBidAdFormatRewarded)];
            [[HyBidViewabilityNativeVideoAdSession sharedInstance] addFriendlyObstruction:self.contentInfoViewContainer toOMIDAdSession:self.adSession withReason:@"This view is related to Content Info" isInterstitial:(self.adFormat == HyBidAdFormatInterstitial || self.adFormat == HyBidAdFormatRewarded)];
        }
        if (self.adFormat == HyBidAdFormatInterstitial || self.adFormat == HyBidAdFormatRewarded) {
            [[HyBidViewabilityNativeVideoAdSession sharedInstance] addFriendlyObstruction:self.skipOverlay toOMIDAdSession:self.adSession withReason:@"" isInterstitial:(self.adFormat == HyBidAdFormatInterstitial || self.adFormat == HyBidAdFormatRewarded)];
        }
        if (self.watermarkView) {
            [[HyBidViewabilityNativeVideoAdSession sharedInstance] addFriendlyObstruction:self.watermarkView
                                                                 toOMIDAdSession:self.adSession
                                                                      withReason:@"This view is a non-interactive watermark overlay"
                                                                   isInterstitial:(self.adFormat == HyBidAdFormatInterstitial || self.adFormat == HyBidAdFormatRewarded)];
        }
        [[HyBidViewabilityNativeVideoAdSession sharedInstance] addFriendlyObstruction:self.btnMute toOMIDAdSession:self.adSession withReason:@"This view is related to mute button" isInterstitial:(self.adFormat == HyBidAdFormatInterstitial || self.adFormat == HyBidAdFormatRewarded)];
        [[HyBidViewabilityNativeVideoAdSession sharedInstance] addFriendlyObstruction:self.btnOpenOffer toOMIDAdSession:self.adSession withReason:@"This view is related to open offer" isInterstitial:(self.adFormat == HyBidAdFormatInterstitial || self.adFormat == HyBidAdFormatRewarded)];

        [[HyBidViewabilityNativeVideoAdSession sharedInstance] startOMIDAdSession:self.adSession];

        self.isAdSessionCreated = YES;

        [[HyBidViewabilityNativeVideoAdSession sharedInstance] fireOMIDAdLoadEventWithSkipOffset:[self omidSkipOffset]];
    }
}

// Skip offset for the OM Loaded event, -1 means non-skippable.
// OM gets the second the Skip/Close button appears (VAST skipoffset, remote config or SDK close timer),
// and -1 when the player shows no button before the video ends.
- (CGFloat)omidSkipOffset {
    BOOL isFullscreen = self.adFormat == HyBidAdFormatInterstitial || self.adFormat == HyBidAdFormatRewarded;
    // startAdSession runs from play, after ReadyToPlay, so the AVPlayerItem duration is known here; a NaN duration reports -1.
    if (!isFullscreen || !self.skipOffset.offset || ![self isValidToShowCustomCountdown]) {
        return -1.0;
    }
    return [self.skipOffset.offset floatValue];
}


- (BOOL)isValidToShowCustomCountdown {
    Float64 duration = ([self duration] - (int) [self duration]) > 0.5 ? ((int) [self duration] + 1) : (int) [self duration];

    // A skip offset at or above the creative duration means "no skip control";
    // the close path stays reachable through the regular end-of-playback flow.
    if (duration <= [self.skipOffset.offset integerValue]) {
        return NO;
    }

    return YES;
}

- (void)setCustomCountdown {
    
    if (![self isValidToShowCustomCountdown]) {
        return;
    }
    
    self.skipOverlay = [[HyBidSkipOverlay alloc] initWithSkipOffset:[self.skipOffset.offset integerValue] withCountdownStyle:HyBidCountdownSimple withContentInfoPositionTopLeft:[self isContentInfoInTopLeftPosition] withShouldShowSkipButton:(self.ad.hasEndCard || self.ad.hasCustomEndCard) && !self.closeOnFinish ad:self.ad];
    [self.skipOverlay addSkipOverlayViewIn:self.view delegate:self];
    // The countdown turns into the X, so during an SKOverlay presentation it is not drawn and does nothing
    self.skipOverlay.inert = self.isSKOverlayPresentationInFlight;
    [self hideUserInterfaceVideoElementsWith: self.ad hideByDefault:NO isOnClick:NO];
}

#pragma mark - SkipOverlay Delegate helpers

- (void)skipButtonTapped
{
    if ((self.ad.hasEndCard || self.ad.hasCustomEndCard) && !self.closeOnFinish) { // Skipped to end card
        [self.vastEventProcessor trackEventWithType:HyBidVASTAdTrackingEventType_skip];
        [self removePeriodicTimeObserver];
        [self showEndCard];
    } else if (!self.isMoviePlaybackFinished) {
        [self.vastEventProcessor trackEventWithType:HyBidVASTAdTrackingEventType_skip];
        [self invokeDidClose];
    } else {
        [self invokeDidClose];
    }
}

- (void)skipTimerCompleted {
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        buttonSize = [HyBidCloseButton buttonSizeBasedOn:weakSelf.ad];
        if(weakSelf.countdownStyle == HyBidCountdownSimple && weakSelf.skipOverlay.isCloseButtonShown){
            [weakSelf setCloseButtonPositionConstraints: weakSelf.skipOverlay];
        }
        [weakSelf.view layoutIfNeeded];
    });
}

- (void)setViewPositionConstraints:(UIView *)view position:(HyBidVASTButtonPosition)position {
    
    BOOL isViewShown = [self.view.subviews containsObject:view];
    
    if (!isViewShown) { return; }
    
    view.translatesAutoresizingMaskIntoConstraints = NO;
    
    [view.superview.constraints enumerateObjectsUsingBlock:^(id obj, NSUInteger idx, BOOL *stop) {
        NSLayoutConstraint *constraint = (NSLayoutConstraint *)obj;
        if (constraint.firstItem == view || constraint.secondItem == view) {
            [view.superview removeConstraint:constraint];
        }
    }];
    
    [view removeConstraints:view.constraints];
    
    NSMutableArray<NSLayoutConstraint *> *constraints = [NSMutableArray arrayWithObjects:
                                                         [NSLayoutConstraint constraintWithItem:view attribute:NSLayoutAttributeWidth relatedBy:NSLayoutRelationEqual toItem:nil attribute:NSLayoutAttributeNotAnAttribute multiplier:1.f constant:buttonSize.width],
                                                         [NSLayoutConstraint constraintWithItem:view attribute:NSLayoutAttributeHeight relatedBy:NSLayoutRelationEqual toItem:nil attribute:NSLayoutAttributeNotAnAttribute multiplier:1.f constant:buttonSize.height], nil];
    
    BOOL shouldApplyIPadOS26InsetsForMute = [self pn_shouldApplyIPadOS26ControlInsets];
    CGFloat muteTopPadding = shouldApplyIPadOS26InsetsForMute ? kIPadOS26ControlTopPadding : 0.f;

    switch (position) {
        case TOP_RIGHT:
            if (@available(iOS 11.0, *)) {
                [constraints addObjectsFromArray: @[
                    [NSLayoutConstraint constraintWithItem:view attribute:NSLayoutAttributeTop relatedBy:NSLayoutRelationEqual toItem:self.view.safeAreaLayoutGuide attribute:NSLayoutAttributeTop multiplier:1.f constant:2.f + muteTopPadding],
                    [NSLayoutConstraint constraintWithItem:view attribute:NSLayoutAttributeTrailing relatedBy:NSLayoutRelationEqual toItem:self.view.safeAreaLayoutGuide attribute:NSLayoutAttributeTrailing multiplier:1.f constant:-2.f]
                ]];
            } else {
                [constraints addObjectsFromArray: @[
                    [NSLayoutConstraint constraintWithItem:view attribute:NSLayoutAttributeTop relatedBy:NSLayoutRelationEqual toItem:self.view attribute:NSLayoutAttributeTop multiplier:1.f constant:muteTopPadding],
                    [NSLayoutConstraint constraintWithItem:view attribute:NSLayoutAttributeTrailing relatedBy:NSLayoutRelationEqual toItem:self.view attribute:NSLayoutAttributeTrailing multiplier:1.f constant:0.f]
                ]];
            }
            break;
            
        case TOP_LEFT:
        default:
            if (@available(iOS 11.0, *)) {
                [constraints addObjectsFromArray: @[
                    [NSLayoutConstraint constraintWithItem:view attribute:NSLayoutAttributeTop relatedBy:NSLayoutRelationEqual toItem:self.view.safeAreaLayoutGuide attribute:NSLayoutAttributeTop multiplier:1.f constant:0.f],
                    [NSLayoutConstraint constraintWithItem:view attribute:NSLayoutAttributeLeading relatedBy:NSLayoutRelationEqual toItem:self.view.safeAreaLayoutGuide attribute:NSLayoutAttributeLeading multiplier:1.f constant:0.f]
                ]];
            } else {
                [constraints addObjectsFromArray: @[
                    [NSLayoutConstraint constraintWithItem:view attribute:NSLayoutAttributeTop relatedBy:NSLayoutRelationEqual toItem:self.view attribute:NSLayoutAttributeTop multiplier:1.f constant:0.f],
                    [NSLayoutConstraint constraintWithItem:view attribute:NSLayoutAttributeLeading relatedBy:NSLayoutRelationEqual toItem:self.view attribute:NSLayoutAttributeLeading multiplier:1.f constant:0.f]
                ]];
            }
            break;
    }
    
    [NSLayoutConstraint activateConstraints:constraints];
}

- (void)setCloseButtonPositionConstraints:(UIView *) closeButtonView {
    
    BOOL isCloseViewShown = [self.view.subviews containsObject:closeButtonView];
    
    if(!isCloseViewShown){ return; }
    
    closeButtonView.translatesAutoresizingMaskIntoConstraints = NO;
    
    [closeButtonView.superview.constraints enumerateObjectsUsingBlock:^(id obj, NSUInteger idx, BOOL *stop) {
        NSLayoutConstraint *constraint = (NSLayoutConstraint *)obj;
        if (constraint.firstItem == closeButtonView || constraint.secondItem == closeButtonView) {
            [closeButtonView.superview removeConstraint:constraint];
        }
    }];
    
    [closeButtonView removeConstraints:closeButtonView.constraints];
    
    NSMutableArray<NSLayoutConstraint *> *constraints = [NSMutableArray arrayWithObjects:
                                                         [NSLayoutConstraint constraintWithItem:closeButtonView attribute:NSLayoutAttributeWidth relatedBy:NSLayoutRelationEqual toItem:nil attribute:NSLayoutAttributeNotAnAttribute multiplier:1.f constant:buttonSize.width],
                                                         [NSLayoutConstraint constraintWithItem:closeButtonView attribute:NSLayoutAttributeHeight relatedBy:NSLayoutRelationEqual toItem:nil attribute:NSLayoutAttributeNotAnAttribute multiplier:1.f constant:buttonSize.height], nil];
    BOOL shouldApplyIPadOS26Insets = [self pn_shouldApplyIPadOS26ControlInsets];
    CGFloat topPadding = shouldApplyIPadOS26Insets ? kIPadOS26ControlTopPadding : 0.f;
    CGFloat sidePadding = shouldApplyIPadOS26Insets ? kIPadOS26ControlSidePadding : 0.f;
    
    // Place close button on the opposite side if content info is in the top-left,
    // to avoid overlap with the content info UI.
    BOOL contentInfoInTopLeft = self.isContentInfoInTopLeftPosition;
    NSLayoutAttribute horizontalAttribute = contentInfoInTopLeft ? NSLayoutAttributeTrailing : NSLayoutAttributeLeading;
    CGFloat horizontalConstant = contentInfoInTopLeft ? -sidePadding : sidePadding;
    
    if (@available(iOS 11.0, *)) {
        [constraints addObjectsFromArray: @[
            [NSLayoutConstraint constraintWithItem:closeButtonView attribute:NSLayoutAttributeTop relatedBy:NSLayoutRelationEqual toItem:self.view.safeAreaLayoutGuide attribute:NSLayoutAttributeTop multiplier:1.f constant:topPadding],
            [NSLayoutConstraint constraintWithItem:closeButtonView attribute:horizontalAttribute relatedBy:NSLayoutRelationEqual toItem:self.view.safeAreaLayoutGuide attribute:horizontalAttribute multiplier:1.f constant:horizontalConstant]
        ]];
    } else {
        [constraints addObjectsFromArray: @[
            [NSLayoutConstraint constraintWithItem:closeButtonView attribute:NSLayoutAttributeTop relatedBy:NSLayoutRelationEqual toItem:self.view attribute:NSLayoutAttributeTop multiplier:1.f constant:topPadding],
            [NSLayoutConstraint constraintWithItem:closeButtonView attribute:horizontalAttribute relatedBy:NSLayoutRelationEqual toItem:self.view attribute:horizontalAttribute multiplier:1.f constant:horizontalConstant]
        ]];
    }
    [NSLayoutConstraint activateConstraints: constraints];
}

- (void)stopAdSession {
    if (self.isAdSessionCreated) {
        [[HyBidViewabilityNativeVideoAdSession sharedInstance] stopOMIDAdSession:self.adSession];
        self.isAdSessionCreated = NO;
    }
}

- (void)embedInParentViewController:(UIViewController *)parentViewController containerView:(UIView *)containerView {
    [parentViewController addChildViewController:self];
    self.view.frame = containerView.bounds;
    [containerView addSubview:self.view];
    [self didMoveToParentViewController:parentViewController];
}

- (void)close {
    @synchronized (self) {
        // Not every close ends a shown ad: the player also runs one while it gets ready (setIdleState)
        if (self.shown || self.isCoveredByAppScreen) {
            self.hasClosedOnScreen = YES;
        }
        if (self.isCoveredByAppScreen) {
            // e.g. the app dismissed its screen and the ad together: the cover must not outlive the ad in the shared handler
            [self endAppScreenCoverGivingFocusBack:NO];
        }
        [self removeObservers];
        [self stopLoadTimeoutTimer];
        // stop only pauses while an end card is on top, so finish the OM session here
        [self stopAdSession];
        // the end card holds this player as its root view controller until it leaves its superview
        [self.endCardView invalidateStorekitDelayTimer];
        [self.endCardView removeFromSuperview];
        self.endCardView = nil;
        if(self.shown) {
            self.vastEventProcessor = [self createVASTEventProcessor];
            [self.vastEventProcessor trackEventWithType:HyBidVASTAdTrackingEventType_close];
            [self.vastEventProcessor trackEventWithType:HyBidVASTAdTrackingEventType_closeLinear];
            self.shown = NO;
        }
        [self.player pause];
        [self.layer removeFromSuperlayer];

        self.layer = nil;
        self.playerItem = nil;
        self.player = nil;
        self.vastUrl = nil;
        self.vastString = nil;
        self.hyBidVastModel = nil;
        self.vastParser = nil;
        self.vastEventProcessor = nil;
        self.viewContainer = nil;
        self.contentInfoView = nil;
        self.videoAdCacheItem = nil;
        self.skipOverlay = nil;
        self.isCountdownTimerStarted = nil;
        self.endCards = nil;
        self.ctaButton = nil;
        self.vastArray = nil;
        self.vastCachedArray = nil;
        self.events = nil;
        closeButton = nil;
        self.vastCompanionsClicksThrough = nil;
        self.vastCompanionsClicksTracking = nil;
        self.vastVideoClicksTracking = nil;
        self.vastImpressions = nil;
        self.progressTrackingEvents = nil;
        self.skOverlayDelegate = nil;
        self.sdkAutoStorekitEnabled = nil;
        self.hasFiredStartEvent = NO;
        self.interruptionHandlerActivated = NO;
        self.aakCustomClickAd = nil;
        self.watermarkView = nil;
        [HyBidVASTTracker cleanTriggeredTrackersList];
        [HyBidSKAdNetworkViewController.shared cancelStoreKitRequestForAd:self.ad];
        HyBidSKAdNetworkViewController.shared.avoidAutoStoreKitPresentationAfterReplay = NO;
    }
}

- (UIImage*)bundledImageNamed:(NSString*)name {
    NSBundle *bundle = [self getBundle];
    // Try getting the regular PNG
    NSString *imagePath = [bundle pathForResource:name ofType:@"png"];
    // If nil, let's try to get the combined TIFF, JIC it's enabled
    if(!imagePath) {
        imagePath = [bundle pathForResource:name ofType:@"tiff"];
    }
    return [UIImage imageWithContentsOfFile:imagePath];
}

- (NSBundle*)getBundle {
    return [NSBundle bundleForClass:[self class]];
}

- (void)createVideoPlayerWithVideoUrl:(NSURL*)url {
    [self addObservers];
    // Create asset to be played
    AVAsset *asset = [AVAsset assetWithURL:url];
    NSArray *assetKeys = @[@"playable"];
    
    // Create a new AVPlayerItem with the asset and an
    // array of asset keys to be automatically loaded
    self.playerItem = [AVPlayerItem playerItemWithAsset:asset automaticallyLoadedAssetKeys:assetKeys];
    
    // Register as an observer of the player item's status property
    [self.playerItem addObserver:self
                      forKeyPath:PNLiteVASTPlayerStatusKeyPath
                         options:NSKeyValueObservingOptionOld | NSKeyValueObservingOptionNew
                         context:&_playerItem];
    
    self.player = [AVPlayer playerWithPlayerItem:self.playerItem];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(moviePlayBackDidFinish:)
                                                 name:AVPlayerItemDidPlayToEndTimeNotification
                                               object:[self.player currentItem]];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(moviePlayBackDidFailToPlayToEnd:)
                                                 name:AVPlayerItemFailedToPlayToEndTimeNotification
                                               object:[self.player currentItem]];
    
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(handleAudioSessionInterruption:)
                                                 name:AVAudioSessionInterruptionNotification
                                               object:nil];
    
    self.isMoviePlaybackFinished = NO;
    self.hasPlaybackFailed = NO;
    self.player.volume = 0;
    self.player.actionAtItemEnd = AVPlayerActionAtItemEndNone;
    [self addingObserverForPlaybackProgress];
}

- (void)addingObserverForPlaybackProgress {
    __weak typeof(self) weakSelf = self;
    CMTime interval = CMTimeMakeWithSeconds(PNLiteVASTPlayerDefaultPlaybackInterval, NSEC_PER_SEC);
    self.playbackObserverToken = [self.player addPeriodicTimeObserverForInterval:interval
                                                                           queue:dispatch_get_main_queue()
                                                                      usingBlock:^(CMTime time) {
        [weakSelf onPlaybackProgressTick];
    }];
}

- (void)removePeriodicTimeObserver {
    if (self.playbackObserverToken) {
        [self.player removeTimeObserver:self.playbackObserverToken];
        self.playbackObserverToken = nil;
    }
}

- (void)observeValueForKeyPath:(NSString *)keyPath
                      ofObject:(id)object
                        change:(NSDictionary<NSString *,id> *)change
                       context:(void *)context {
    // Only handle observations for the PlayerItemContext
    
    if (context != &_playerItem) {
        [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
    } else if ([keyPath isEqualToString:PNLiteVASTPlayerStatusKeyPath]
               && (self.currentState == PNLiteVASTPlayerState_PLAY || self.currentState == PNLiteVASTPlayerState_PAUSE)
               && [change[NSKeyValueChangeNewKey] integerValue] == AVPlayerItemStatusFailed) {
        [self handlePlaybackFailureWithError:self.playerItem.error];
    } else if ([keyPath isEqualToString:PNLiteVASTPlayerStatusKeyPath]
               && self.currentState == PNLiteVASTPlayerState_LOAD) {
        
        AVPlayerItemStatus status = AVPlayerItemStatusUnknown;
        // Get the status change from the change dictionary
        NSNumber *statusNumber = change[NSKeyValueChangeNewKey];
        if ([statusNumber isKindOfClass:[NSNumber class]]) {
            status = statusNumber.integerValue;
        }
        // Switch over the status
        switch (status) {
            case AVPlayerItemStatusReadyToPlay:
                // Ready to Play
                [self setState:PNLiteVASTPlayerState_READY];
                [self invokeDidFinishLoading];
                [self.aakCustomClickAd startImpressionWithAdView:self.view];
                break;
            case AVPlayerItemStatusFailed:
                if (self.playerItem.error) {
                    [self invokeDidFailLoadingWithError:self.playerItem.error
                                              errorType:HyBidVASTInLineLevelError
                                              errorCode:[self vastErrorCodeForMediaError:self.playerItem.error]];
                } else {
                    [self invokeDidFailLoadingWithError:[NSError errorWithDomain:@"Something went wrong with the AVPlayerItem." code:0 userInfo:nil]
                                              errorType:HyBidVASTInLineLevelError
                                              errorCode:HyBidVASTErrorCodeMediaFileDisplayProblem];
                }
                
                [self setState:PNLiteVASTPlayerState_IDLE];
                break;
            case AVPlayerItemStatusUnknown:
                // Not ready
                break;
        }
    }
}

- (void)onPlaybackProgressTick {
    Float64 currentDuration = [self duration];
    if (isnan(currentDuration) || isinf(currentDuration) || currentDuration <= 0.0) { return; }
    Float64 currentPlaybackTime = [self currentPlaybackTime];
    Float64 currentPlayedPercent = currentPlaybackTime / currentDuration;
    
    if(self.progressTrackingEvents != nil && self.progressTrackingEvents.count != 0){
        for (NSString *key in self.progressTrackingEvents) {
            float progressOffset = (float) [key intValue];
            if ([self duration] > progressOffset){
                float tolerance = 0.1;
                if (fabs(currentPlaybackTime - progressOffset) < tolerance) {
                    [self.vastEventProcessor trackProgressEvent:key];
                }
            }
        }
    }
    [self startBottomProgressBarAnimationWithProgress:currentPlayedPercent];
    
    switch (self.playback) {
        case PNLiteVASTPlaybackState_FirstQuartile:
        {
            if (currentPlayedPercent>0.25f) {
                [self.vastEventProcessor trackEventWithType:HyBidVASTAdTrackingEventType_firstQuartile];
                self.playback = PNLiteVASTPlaybackState_SecondQuartile;
            }
        }
            break;
        case PNLiteVASTPlaybackState_SecondQuartile:
        {
            if (currentPlayedPercent>0.50f) {
                [self.vastEventProcessor trackEventWithType:HyBidVASTAdTrackingEventType_midpoint];
                self.playback = PNLiteVASTPlaybackState_ThirdQuartile;
            }
        }
            break;
        case PNLiteVASTPlaybackState_ThirdQuartile:
        {
            if (currentPlayedPercent>0.75f) {
                [self.vastEventProcessor trackEventWithType:HyBidVASTAdTrackingEventType_thirdQuartile];
                self.playback = PNLiteVASTPlaybackState_FourthQuartile;
            }
        }
            break;
        default: break;
    }
    
    if(self.adFormat == HyBidAdFormatInterstitial && !self.skipOverlay){
        [self setCustomCountdown];
    }
   
    if(self.adFormat == HyBidAdFormatRewarded && !self.skipOverlay) {
        [self skipRewardedAfterSelectedTime:self.skipOffset];
    }
}

- (void)determineRewardedSkipOffsetForAd:(HyBidAd *)ad {
    if (self.ad.rewardedVideoSkipOffset) {
        if ([self.ad.rewardedVideoSkipOffset integerValue] < 0) {
            self.skipOffset = [[HyBidSkipOffset alloc] initWithOffset:[NSNumber numberWithLong:HyBidSkipOffset.DEFAULT_REWARDED_VIDEO_SKIP_OFFSET] isCustom:NO];
        } else {
            self.skipOffset = [[HyBidSkipOffset alloc] initWithOffset:self.ad.rewardedVideoSkipOffset isCustom:YES];
        }
    } else {
        self.skipOffset = HyBidConstants.rewardedVideoSkipOffset;
    }
}

- (void)skipRewardedAfterSelectedTime:(HyBidSkipOffset *)skipOffset {
    
    if (![self isValidToShowCustomCountdown]) {
        return;
    }
    
    if (!self.isCountdownTimerStarted) {
        self.skipOffset = skipOffset;
        [self.skipOverlay updateTimerStateWithRemainingSeconds:[self.skipOffset.offset integerValue] withTimerState:HyBidTimerState_Start];
        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *playbackTime = @([self currentPlaybackTime]).stringValue;
            NSString *currentPlaybackTime = [[playbackTime componentsSeparatedByString:@"."] objectAtIndex:0];
            [self setCustomCountdown];
            if (currentPlaybackTime.intValue == [skipOffset.offset integerValue] && [self.skipOffset.offset integerValue] != 0) {
                if (self.ad.hasEndCard || self.ad.hasCustomEndCard){
                    [self showEndCard];
                } else {
                    [self addCloseButton];
                }
            }
        });
        self.isCountdownTimerStarted = YES;
    }
}

- (void)startBottomProgressBarAnimationWithProgress:(Float64)progress
{
    if (isnan(progress) || isinf(progress)) { return; }
    CGFloat clamped = MAX(0.0, MIN(1.0, progress));
    CGFloat totalWidth = self.viewProgress.bounds.size.width;
    self.progressFillWidthConstraint.constant = totalWidth * clamped;
    [UIView animateWithDuration:PNLiteVASTPlayerDefaultPlaybackInterval + PNLiteVASTPlayerProgressBarAnimationOverlap
                         delay:0.0
                       options:UIViewAnimationOptionCurveLinear | UIViewAnimationOptionBeginFromCurrentState
                    animations:^{
        [self.viewProgress layoutIfNeeded];
    }
                    completion:nil];
}

- (Float64)duration {
    AVPlayerItem *currentItem = self.player.currentItem;
    return CMTimeGetSeconds([currentItem duration]);
}

- (Float64)currentPlaybackTime {
    AVPlayerItem *currentItem = self.player.currentItem;
    return CMTimeGetSeconds([currentItem currentTime]);
}

- (HyBidVASTErrorCode)vastErrorCodeForMediaError:(NSError *)error {
    NSError *current = error;
    while ([current isKindOfClass:[NSError class]]) {
        if ([current.domain isEqualToString:NSURLErrorDomain]) {
            return current.code == NSURLErrorTimedOut ? HyBidVASTErrorCodeMediaFileTimeout : HyBidVASTErrorCodeMediaFileNotFound;
        }
        if ([current.domain isEqualToString:@"CoreMediaErrorDomain"] || [current.domain isEqualToString:NSOSStatusErrorDomain]) {
            if (current.code == -12938) { return HyBidVASTErrorCodeMediaFileNotFound; }
            if (current.code == -12792) { return HyBidVASTErrorCodeMediaFileTimeout; }
        }
        current = current.userInfo[NSUnderlyingErrorKey];
    }
    return HyBidVASTErrorCodeMediaFileDisplayProblem;
}

- (void)trackErrorWithType:(HyBidVASTLevelErrorType)errorType errorCode:(HyBidVASTErrorCode)errorCode {
    [HyBidLogger errorLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Sending Error requests."];
    
    NSArray *vastArray = [self vastArrayForErrorTracking];
    if (vastArray.count == 0) { return; }
    
    NSMutableArray<NSString *> *allVastErrorsToSend = [[NSMutableArray alloc] init];
    for (NSData *vast in vastArray) {
        HyBidVASTAd *ad = [HyBidVASTAd playedAdFromVASTDocument:vast];
        if (ad) {
            [allVastErrorsToSend addObjectsFromArray:[self errorURLsForAd:ad errorType:errorType]];
        }
    }
    
    if (!self.vastEventProcessor) {
        self.events = [self setTrackingEvents: self.vastCachedArray];
        self.vastEventProcessor = [self createVASTEventProcessor];
    }
    
    [self.vastEventProcessor sendVASTErrorUrls:allVastErrorsToSend withType:HyBidVASTErrorURL errorCode:errorCode];
}

// The Ads passed over for the played Ad tell their servers why, once per response even when it's loaded again from the cache.
- (void)trackSkippedAdErrorsOfVASTModel:(HyBidVASTModel *)vastModel {
    if (vastModel.didSendSkippedAdErrors) { return; }
    vastModel.didSendSkippedAdErrors = YES;
    NSDictionary<NSNumber *, HyBidVASTErrorTagURLs> *failedWrapperErrorURLs = [vastModel failedWrapperErrorURLsByErrorCode];
    for (NSNumber *errorCode in [failedWrapperErrorURLs.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        [self.vastEventProcessor sendVASTErrorUrls:failedWrapperErrorURLs[errorCode] withType:HyBidVASTErrorURL errorCode:errorCode.integerValue];
    }
    NSDictionary<NSNumber *, HyBidVASTErrorTagURLs> *skippedAdErrorURLs = [vastModel skippedAdErrorURLsByErrorCode];
    for (NSNumber *errorCode in [skippedAdErrorURLs.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        [self.vastEventProcessor sendVASTErrorUrls:skippedAdErrorURLs[errorCode] withType:HyBidVASTErrorURL errorCode:errorCode.integerValue];
    }
}

- (NSArray *)vastArrayForErrorTracking {
    if (self.videoAdCacheItem.vastModel) {
        NSOrderedSet *vastSet = [[NSOrderedSet alloc] initWithArray:self.videoAdCacheItem.vastModel.vastArray];
        self.vastCachedArray = [[NSMutableArray alloc] initWithArray:[vastSet array]];
        return self.vastCachedArray;
    }
    if (self.vastUrl || self.vastString) {
        return self.vastArray;
    }
    return nil;
}

- (NSArray<NSString *> *)errorURLsForAd:(HyBidVASTAd *)ad errorType:(HyBidVASTLevelErrorType)errorType {
    switch (errorType) {
        case HyBidVASTInLineLevelError:
            return [[self contentOfVASTErrors:ad.inLine.errors] arrayByAddingObjectsFromArray:[self contentOfVASTErrors:ad.wrapper.errors]];
        case HyBidVASTWrapperLevelError:
            return [self contentOfVASTErrors:ad.wrapper.errors];
        case HyBidVASTAdLevelError:
            return self.hyBidVastModel.errors ?: @[];
    }
    return @[];
}

- (NSArray<NSString *> *)contentOfVASTErrors:(NSArray<HyBidVASTError *> *)errors {
    NSMutableArray<NSString *> *urls = [[NSMutableArray alloc] init];
    for (HyBidVASTError *error in errors) {
        if (error.content) {
            [urls addObject:error.content];
        }
    }
    return urls;
}

- (HyBidVASTEventProcessor *)createVASTEventProcessor {
    return [[HyBidVASTEventProcessor alloc] initWithEventsDictionary:self.events progressEventsDictionary:self.progressTrackingEvents delegate:self];
}

- (HyBidAudioStatus)audioStatusFromString:(NSString *)audioState {
    if ([audioState isEqualToString:@"muted"]) {
        return HyBidAudioStatusMuted;
    } else if ([audioState isEqualToString:@"on"]) {
        return HyBidAudioStatusON;
    } else {
        return HyBidAudioStatusDefault;
    }
}

- (void)configureAudioSessionForAdPlayback {
    [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryAmbient
                                     withOptions:AVAudioSessionCategoryOptionMixWithOthers
                                           error:nil];
    
    [[AVAudioSession sharedInstance] setActive:YES error:nil];
}

- (void)setAdAudioMuted:(BOOL)muted {
    [self configureAudioSessionForAdPlayback];

    NSString *newImageName = muted ? PNLiteVASTPlayerMuteImageName : PNLiteVASTPlayerUnMuteImageName;
    UIImage *newImage = [self bundledImageNamed:newImageName];
    [self.btnMute setImage:newImage forState:UIControlStateNormal];
    CGFloat newVolume = muted ? 0.0f : 1.0f;
    self.player.volume = newVolume;
    [[HyBidViewabilityNativeVideoAdSession sharedInstance] fireOMIDVolumeChangeEventWithVolume:newVolume];
}

- (BOOL)isAdAudioMuted:(HyBidAudioStatus)status {
    switch (status) {
        case HyBidAudioStatusDefault:
        case HyBidAudioStatusMuted:
            return YES;
        case HyBidAudioStatusON:
            return NO;
        default:
            return [[HyBidSettings sharedInstance].deviceSound isEqual: @"0"];
    }
}

#pragma mark IBActions

- (IBAction)btnMutePush:(id)sender {
    self.muted = !self.muted;
    [self setAdAudioMuted:self.muted];
    if (self.muted) {
        [self.vastEventProcessor trackEventWithType:HyBidVASTAdTrackingEventType_mute];
        [[HyBidViewabilityManager sharedInstance]reportEvent:HyBidReportingEventType.VIDEO_MUTE];
    } else {
        [self.vastEventProcessor trackEventWithType:HyBidVASTAdTrackingEventType_unmute];
        [[HyBidViewabilityManager sharedInstance]reportEvent:HyBidReportingEventType.VIDEO_UNMUTE];
    }
}

- (IBAction)btnClosePush:(id)sender {
    if ((self.ad.hasEndCard || self.ad.hasCustomEndCard) && !self.closeOnFinish) { // Skipped to end card
        [self.vastEventProcessor trackEventWithType:HyBidVASTAdTrackingEventType_skip];
        [self removePeriodicTimeObserver];
        [self showEndCard];
    } else if (!self.isMoviePlaybackFinished) {
        [self.vastEventProcessor trackEventWithType:HyBidVASTAdTrackingEventType_skip];
        [self invokeDidClose];
    } else {
        [self invokeDidClose];
    }
}

- (IBAction)btnOpenOfferPush:(id)sender {
    Float64 duration = floor([self duration] * 4) / 4;
    if ([self currentPlaybackTime] != duration) {
        if (self.player.rate != 0 && self.player.error == nil) { // isPlaying
            [self.viewProgress setProgress:[self currentPlaybackTime] / [self duration]];
            for (CALayer *layer in self.viewProgress.layer.sublayers) {
                if (layer == self.progressFillView.layer) { continue; } // don't cancel the bar's own fill animation
                [layer removeAllAnimations];
            }
        }
    }
    [self trackClickWithAAKCustomClickAd:self.aakCustomClickAd];
}

- (void)trackClickWithAAKCustomClickAd:(HyBidAdAttributionCustomClickAdsWrapper *)aakCustomClickAd {
    if ([self isCreativeClickIgnoredWhileCloseIsHeld]) { return; }
    NSDictionary *trackersDictionary = [self gettingTrackingAndThroughClickURL];
    if (!trackersDictionary) {
        return;
    }
    
    if(![aakCustomClickAd adHasCustomMarketPlace]){
        [self triggerClickFlowWith:trackersDictionary];
    } else {
        [aakCustomClickAd handlingCustomMarketPlaceWithCompletion:^(BOOL successful) {
            if (!successful) { [self triggerClickFlowWith:trackersDictionary]; }
        }];
    }
}

- (void)triggerClickFlowWith:(NSDictionary *)trackersDictionary {
    if ([self isCreativeClickIgnoredWhileCloseIsHeld]) { return; }
    HyBidDeeplinkHandler *deeplinkHandler = [[HyBidDeeplinkHandler alloc] initWithLink:self.ad.link];
    NSMutableArray<NSString *> *trackingClickURLs = [trackersDictionary objectForKey: @"trackingClickURLs"];
    NSString *throughClickURL = [trackersDictionary objectForKey: @"throughClickURL"];
    HyBidClickThrough *clickThrough = [trackersDictionary objectForKey: @"clickThrough"];
    
    if ([trackingClickURLs count] > 0) {
        [self.vastEventProcessor sendVASTUrls:trackingClickURLs withType:HyBidVASTClickTrackingURL];
    }
    
    [self invokeDidClickOffer];
    [self.vastEventProcessor trackEventWithType:HyBidVASTAdTrackingEventType_click];
    
    NSString *customUrl = [HyBidCustomClickUtil extractPNClickUrl:throughClickURL];
    if (customUrl != nil) {
        [self openUrlInBrowser:customUrl navigationType:HyBidWebBrowserNavigationExternalValue clickThrough:nil];
    } else if (self.skAdModel) {
        NSMutableDictionary* productParams = [[self.skAdModel getStoreKitParameters] mutableCopy];
        
        [HyBidStoreKitUtils insertFidelitiesIntoDictionaryIfNeeded:productParams];
        
        if ([productParams count] > 0) {
            if (deeplinkHandler.isCapable && deeplinkHandler.fallbackURL) {
                [[HyBidURLDriller alloc] startDrillWithURLString:deeplinkHandler.fallbackURL.absoluteString delegate:self];
            }
            if (throughClickURL != nil) {
                [[HyBidURLDriller alloc] startClickThroughDrillWithURLString:throughClickURL clickThrough:clickThrough delegate:self];
            }
            self.isAutoStoreKit = NO;
            NSDictionary *cleanedParams = [HyBidStoreKitUtils cleanUpProductParams:productParams];
            NSLog(@"HyBid SKAN params dictionary: %@", cleanedParams);
            [HyBidSKAdNetworkViewController.shared presentStoreKitViewWithProductParameters:cleanedParams adFormat:self.adFormat == HyBidAdFormatBanner
                                                            ? HyBidReportingAdFormat.BANNER
                                                            : self.adFormat == HyBidAdFormatInterstitial
                                                                ? HyBidReportingAdFormat.FULLSCREEN
                                                                : HyBidReportingAdFormat.REWARDED
                                          isAutoStoreKitView:self.isAutoStoreKit
                                                          ad:self.ad];
        } else if (deeplinkHandler.isCapable) {
            [deeplinkHandler openWithNavigationType:self.ad.navigationMode clickthroughURL:throughClickURL clickThrough:clickThrough];
        } else {
            if (throughClickURL != nil) {
                [self openUrlInBrowser:throughClickURL navigationType:self.ad.navigationMode clickThrough:clickThrough];
            }
        }
    } else {
        if (throughClickURL != nil) {
            [self openUrlInBrowser:throughClickURL navigationType:self.ad.navigationMode clickThrough:clickThrough];
        }
    }
}

- (void)trackClickForSKOverlayWithClickType:(HyBidSKOverlayAutomaticCLickType)clickType isFirstPresentation:(BOOL)isFirstPresentation {
    if ([HyBidAutomaticClickTrackingUtil isAutoClickSuppressedForAd:self.ad]) { return; }

    NSDictionary *trackersDictionary = [self gettingTrackingAndThroughClickURL];
    if (!trackersDictionary) { return; }
    
    NSMutableArray<NSString *> *trackingClickURLs = [trackersDictionary objectForKey: @"trackingClickURLs"];
    NSString *throughClickURL = [trackersDictionary objectForKey: @"throughClickURL"];
    HyBidClickThrough *clickThrough = [trackersDictionary objectForKey: @"clickThrough"];
    if ([HyBidAutomaticClickTrackingUtil sendClickTrackingURLs:trackingClickURLs
                                                  withProcessor:self.vastEventProcessor
                                                    alreadySent:self.hasTrackedVideoClick]) {
        self.hasTrackedVideoClick = YES;
    }

    [self invokeDidClickForSKOverlayWithClickType:clickType];
    if ([HyBidAutomaticClickTrackingUtil trackClickEventWithProcessor:self.vastEventProcessor
                                                        alreadyTracked:self.hasTrackedClickEvent]) {
        self.hasTrackedClickEvent = YES;
    }
    
    NSString *customUrl = [HyBidCustomClickUtil extractPNClickUrl:throughClickURL];
    if (!customUrl && self.skAdModel) {
        NSMutableDictionary* productParams = [[self.skAdModel getStoreKitParameters] mutableCopy];
        [HyBidStoreKitUtils insertFidelitiesIntoDictionaryIfNeeded:productParams];
        if (throughClickURL && [productParams count] > 0) {
            [[HyBidURLDriller alloc] startClickThroughDrillWithURLString:throughClickURL clickThrough:clickThrough delegate:self];
        }
    }
}

- (void)trackClickForAutoStorekit:(HyBidStorekitAutomaticClickType)clickType {
    if ([HyBidAutomaticClickTrackingUtil isAutoClickSuppressedForAd:self.ad]) { return; }

    HyBidSkAdNetworkModel* skAdNetworkModel = [self.ad getSkAdNetworkModel];
    if ([skAdNetworkModel.productParameters objectForKey:HyBidSKAdNetworkParameter.click] != [NSNull null]
        && [[skAdNetworkModel.productParameters objectForKey:HyBidSKAdNetworkParameter.click] boolValue]) {
        
        NSDictionary *trackersDictionary = [self gettingTrackingAndThroughClickURL];
        if (!trackersDictionary) { return; }
        
        NSMutableArray<NSString *> *trackingClickURLs = [trackersDictionary objectForKey: @"trackingClickURLs"];
        NSString *throughClickURL = [trackersDictionary objectForKey: @"throughClickURL"];
        HyBidClickThrough *clickThrough = [trackersDictionary objectForKey: @"clickThrough"];
        if ([HyBidAutomaticClickTrackingUtil sendClickTrackingURLs:trackingClickURLs
                                                    withProcessor:self.vastEventProcessor
                                                      alreadySent:self.hasTrackedVideoClick]) {
            self.hasTrackedVideoClick = YES;
        }

        [self invokeDidClickForAutoStorekit:clickType];
        if ([HyBidAutomaticClickTrackingUtil trackClickEventWithProcessor:self.vastEventProcessor
                                                          alreadyTracked:self.hasTrackedClickEvent]) {
            self.hasTrackedClickEvent = YES;
        }
        
        NSString *customUrl = [HyBidCustomClickUtil extractPNClickUrl:throughClickURL];
        if (!customUrl && self.skAdModel) {
            NSMutableDictionary* productParams = [[self.skAdModel getStoreKitParameters] mutableCopy];
            [HyBidStoreKitUtils insertFidelitiesIntoDictionaryIfNeeded:productParams];
            if (throughClickURL && [productParams count] > 0) {
                [[HyBidURLDriller alloc] startClickThroughDrillWithURLString:throughClickURL clickThrough:clickThrough delegate:self];
            }
        }
    }
}

- (NSDictionary*)gettingTrackingAndThroughClickURL {
    NSArray* vastArray = [[NSArray alloc] init];
    NSMutableArray<NSString *> *trackingClickURLs = [[NSMutableArray alloc] init];
    NSString *throughClickURL;
    NSString *declaredThroughClickURL;
    NSMutableArray<HyBidVASTVideoClicks *> *videoClicks = [NSMutableArray new];
    if (self.vastCachedArray != nil && self.vastCachedArray != 0){
        vastArray = self.vastCachedArray;
    } else if (self.vastArray != nil && self.vastArray.count != 0) {
        vastArray = self.vastArray;
    }
    if(vastArray.count != 0){
        for (NSData *vast in vastArray){
            HyBidVASTAd *ad = [HyBidVASTAd playedAdFromVASTDocument:vast];
            if ([ad wrapper] != nil) {
                NSArray<HyBidVASTCreative *> *creatives = [[ad wrapper] creatives];
                for (HyBidVASTCreative *creative in creatives) {
                    if ([creative linear] != nil && [[creative linear] videoClicks] != nil) {
                        HyBidVASTLinear* linear = [creative linear];
                        HyBidVASTVideoClicks* videoClicksObject = [linear videoClicks];
                        [videoClicks addObject:videoClicksObject];
                        
                        for (HyBidVASTClickTracking *tracking in [videoClicksObject clickTrackings]) {
                            if([tracking content] != nil) {
                                [trackingClickURLs addObject:[tracking content]];
                            }
                        }
                        if([[videoClicksObject clickThrough] content] != nil) {
                            NSString *rawURL = [[videoClicksObject clickThrough] content];
                            if (rawURL.length > 0) {
                                NSString *decoded = [rawURL stringByRemovingPercentEncoding];
                                throughClickURL = decoded != nil ? decoded : rawURL;
                                declaredThroughClickURL = rawURL;
                            }
                        }
                    }
                }
            }
            if ([ad inLine]!=nil) {
                NSArray<HyBidVASTCreative *> *creatives = [[ad inLine] creatives];
                for (HyBidVASTCreative *creative in creatives) {
                    if ([creative linear] != nil && [[creative linear] videoClicks] != nil) {
                        HyBidVASTLinear* linear = [creative linear];
                        HyBidVASTVideoClicks* videoClicksObject = [linear videoClicks];
                        
                        for (HyBidVASTClickTracking *tracking in [videoClicksObject clickTrackings]) {
                            if([tracking content] != nil) {
                                [trackingClickURLs addObject:[tracking content]];
                            }
                        }
                        if([[videoClicksObject clickThrough] content] != nil) {
                            NSString *rawURL = [[videoClicksObject clickThrough] content];
                            if (rawURL.length > 0) {
                                NSString *decoded = [rawURL stringByRemovingPercentEncoding];
                                throughClickURL = decoded != nil ? decoded : rawURL;
                                declaredThroughClickURL = rawURL;
                            }
                        }
                        [videoClicks addObject:[[creative linear] videoClicks]];
                    }
                }
            }
        }
    } else {
        HyBidVASTAd *ad = [self getVastAd];

        if (ad == nil) {
            return nil;
        }
        NSArray<HyBidVASTCreative *> *creatives = [[ad inLine] creatives];

        for (HyBidVASTCreative *creative in creatives) {
            if ([creative linear] != nil && [[creative linear] videoClicks] != nil) {
                [videoClicks addObject:[[creative linear] videoClicks]];
                break;
            }
        }
        
        for (HyBidVASTVideoClicks *videoClick in videoClicks) {
            if (throughClickURL == nil) {
                throughClickURL = [[videoClick clickThrough] content];
                declaredThroughClickURL = throughClickURL;
            }
        }

        for (HyBidVASTVideoClicks *videoClick in videoClicks) {
            for (HyBidVASTClickTracking *tracking in [videoClick clickTrackings]) {
                if([tracking content] != nil) {
                    [trackingClickURLs addObject:[tracking content]];
                }
            }
        }
    }
    
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    if (trackingClickURLs) { values[@"trackingClickURLs"] = trackingClickURLs; }
    if (throughClickURL) { values[@"throughClickURL"] = throughClickURL; }
    if (declaredThroughClickURL) { values[@"clickThrough"] = [HyBidClickThrough clickThroughWithDeclaredURL:declaredThroughClickURL type:HyBidClickThroughTypeVideo]; }
    
    return values;
}

- (void)openUrlInBrowser:(NSString*) url navigationType:(NSString *)navigationType clickThrough:(HyBidClickThrough *)clickThrough {
    
    HyBidWebBrowserNavigation navigation = [HyBidInternalWebBrowser.shared webBrowserNavigationBehaviourFromString: navigationType];
    
    if (navigation == HyBidWebBrowserNavigationInternal) {
        [HyBidInternalWebBrowser.shared navigateToURL:url];
        [clickThrough reportOpened:YES];
    } else {
        NSURL *clickUrl = [NSURL URLWithString:url];
        BOOL canOpenURL = [[UIApplication sharedApplication] canOpenURL:clickUrl];
        if(!canOpenURL){
            url = [url stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet  URLQueryAllowedCharacterSet]];
            clickUrl = [NSURL URLWithString:url];
        }
        [[UIApplication sharedApplication] openURL:clickUrl options:@{} completionHandler:^(BOOL success) {
            [clickThrough reportOpened:success];
            [self togglePlaybackStateOnSuccess: success];
        }];
    }
}

- (void)setConstraintsForPlayerElementsInFullscreen:(BOOL)isFullscreen {
    if (@available(iOS 11.0, *)) {
        if (isFullscreen) {
            UIWindow *window = UIApplication.sharedApplication.keyWindow;
            CGFloat topPadding = window.safeAreaInsets.top;
            CGFloat bottomPadding = window.safeAreaInsets.bottom;
            CGFloat leadingPadding = window.safeAreaInsets.left;
            CGFloat trailingPadding = window.safeAreaInsets.right;
            self.btnOpenOfferBottomConstraint.constant = -bottomPadding;
            self.btnOpenOfferLeadingConstraint.constant = leadingPadding;
            self.contentInfoViewContainerTopConstraint.constant = -topPadding;
            self.contentInfoViewContainerLeadingConstraint.constant = leadingPadding;
            self.viewProgressBottomConstraint.constant = -bottomPadding;
            self.viewProgressLeadingConstraint.constant = leadingPadding;
            self.viewProgressTrailingConstraint.constant = trailingPadding;
        } else {
            self.btnOpenOfferBottomConstraint.constant = 0;
            self.btnOpenOfferLeadingConstraint.constant = 0;
            self.contentInfoViewContainerTopConstraint.constant = 0;
            self.contentInfoViewContainerLeadingConstraint.constant = 0;
            self.viewProgressTrailingConstraint.constant = PNLiteVASTPlayerViewProgressTrailingConstant;
            self.viewProgressLeadingConstraint.constant = PNLiteVASTPlayerViewProgressLeadingConstant;
            self.viewProgressBottomConstraint.constant = PNLiteVASTPlayerViewProgressBottomConstant;
        }
        
        [self.view layoutIfNeeded];
    }
}

#pragma mark - Delegate helpers

- (void)invokeDidClickOffer {
    if ([self.delegate respondsToSelector:@selector(vastPlayerDidOpenOffer:)]) {
        [self.delegate vastPlayerDidOpenOffer:self];
    }
}

- (void)invokeDidClickForSKOverlayWithClickType:(HyBidSKOverlayAutomaticCLickType)clickType {
    if ([self.delegate respondsToSelector:@selector(vastPlayerDidShowSKOverlayWithClickType:)]) {
        [self.delegate vastPlayerDidShowSKOverlayWithClickType:clickType];
    }
}

- (void)invokeDidClickForAutoStorekit:(HyBidStorekitAutomaticClickType)clickType {
    if ([self.delegate respondsToSelector:@selector(vastPlayerDidShowStorekitWithClickType:)]) {
        [self.delegate vastPlayerDidShowStorekitWithClickType:clickType];
    }
}

- (void)invokeDidFinishLoading {
    [self stopLoadTimeoutTimer];
    if([self.delegate respondsToSelector:@selector(vastPlayerDidFinishLoading:)]) {
        [self.delegate vastPlayerDidFinishLoading:self];
    }
}

// The played Ad gave the player no MediaFile, see -[HyBidVASTAd errorCodeWhenUnplayable]. A response without any Ad is
// invalid VAST too (101).
- (HyBidVASTErrorCode)errorCodeForAdWithoutMediaFile:(HyBidVASTAd *)ad {
    return ad ? [ad errorCodeWhenUnplayable] : HyBidVASTErrorCodeSchemaValidation;
}

- (void)invokeDidFailLoadingWithError:(NSError*)error errorType:(HyBidVASTLevelErrorType)errorType errorCode:(HyBidVASTErrorCode)errorCode {
    [HyBidLogger errorLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:error.localizedDescription];
    if([self.delegate respondsToSelector:@selector(vastPlayer:didFailLoadingWithError:)]) {
        [self.delegate vastPlayer:self didFailLoadingWithError:error];
    }
    [self trackErrorWithType:errorType errorCode:errorCode];
    [self close];
}

- (void)invokeDidStartPlaying {
    if([self.delegate respondsToSelector:@selector(vastPlayerDidStartPlaying:)]) {
        [self.delegate vastPlayerDidStartPlaying:self];
    }
}

- (void)invokeDidPause {
    if([self.delegate respondsToSelector:@selector(vastPlayerDidPause:)]) {
        [self.delegate vastPlayerDidPause:self];
    }
}

- (void)invokeDidComplete {
    if([self.delegate respondsToSelector:@selector(vastPlayerDidComplete:)]) {
        [self.delegate vastPlayerDidComplete:self];
    }

    if ((self.ad.hasEndCard || self.ad.hasCustomEndCard) && !self.closeOnFinish) {
        [self showEndCard];
    } else {
        if (self.closeOnFinish) {
            [self invokeDidClose];
        }else if (self.adFormat != HyBidAdFormatBanner){
            [self addCloseButton];
        }
        if (self.sdkAutoStorekitEnabled && (self.adFormat == HyBidAdFormatInterstitial || self.adFormat == HyBidAdFormatRewarded)) {
            [self triggerAutoStorekitPage];
        }
    }
}

- (void)invokeDidClose {
    // StoreKit cannot cancel the overlay it is presenting, so the ad closes once StoreKit answered
    if (self.isSKOverlayPresentationInFlight) {
        self.isCloseHeldForSKOverlayPresentation = YES;
        // A page still loading would open over the app while the close waits
        [HyBidSKAdNetworkViewController.shared cancelStoreKitRequestForAd:self.ad];
        return;
    }
    if ([self.delegate respondsToSelector:@selector(vastPlayerDidClose:)]) {
        [self.delegate vastPlayerDidClose:self];
    }
}

- (void)invokeDidShowCustomCTA {
    if ([self.delegate respondsToSelector:@selector(vastPlayerDidShowCustomCTA)]) {
        [self.delegate vastPlayerDidShowCustomCTA];
    }
}

- (void)invokeDidClickCustomCTAOnEndCard:(BOOL)onEndCard {
    if ([self isCreativeClickIgnoredWhileCloseIsHeld]) { return; }
    if ([self.delegate respondsToSelector:@selector(vastPlayerDidClickCustomCTAOnEndCard:)]) {
        [self.delegate vastPlayerDidClickCustomCTAOnEndCard:onEndCard];
    }
    
    [self btnOpenOfferPush:nil];
}

- (void)invokeDidVASTPlayerReplay {
    if ([self.delegate respondsToSelector:@selector(vastPlayerDidReplay)]) {
        [self.delegate vastPlayerDidReplay];
    }
    
    self.vastEventProcessor = [self createVASTEventProcessor];
    [self.vastEventProcessor trackEventWithType:HyBidVASTAdTrackingEventType_rewind];
}

#pragma mark - AVPlayer notifications

- (void)addObservers {
}

- (void)removeObservers {
    if(self.player != nil) {
        [self.playerItem removeObserver:self forKeyPath:PNLiteVASTPlayerStatusKeyPath];
        [self removePeriodicTimeObserver];
    }
    
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self deactivateInterruptionContext];
}

- (void)deactivateInterruptionContext {
    // the handler drops the last vastPlayer entry whoever pushed it, so only undo our own activation:
    // a replaced player closes again from dealloc while the replacement may already be playing
    if (!self.interruptionHandlerActivated) { return; }
    self.interruptionHandlerActivated = NO;
    [[HyBidInterruptionHandler shared] deactivateContext:HyBidAdContextVastPlayer];
}

- (void)updateVideoFrameToLastInterruption {
    Float64 duration = [self currentPlaybackTime] < [self duration] ? [self currentPlaybackTime] : floor([self duration] * 4) / 4;
    CMTime lastFrameSecond = CMTimeMakeWithSeconds(duration, NSEC_PER_SEC);
    [self.playerItem seekToTime:lastFrameSecond toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero completionHandler:nil];
}

- (void)playCountdownView {
    NSInteger remainingSeconds = [self.skipOffset.offset integerValue] - [self currentPlaybackTime];
    [self.skipOverlay updateTimerStateWithRemainingSeconds: remainingSeconds withTimerState:HyBidTimerState_Start];
}

- (void)pauseCountdownView {
    NSInteger remainingSeconds = [self.skipOffset.offset integerValue] - [self currentPlaybackTime];
    [self.skipOverlay updateTimerStateWithRemainingSeconds:(remainingSeconds) withTimerState:HyBidTimerState_Pause];
}

- (void)moviePlayBackDidFinish:(NSNotification*)notification {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self moviePlayBackDidFinish:notification]; });
        return;
    }
    // when endcard is presented the play already will seek to end to complete the video. Then this callback will be called. so intercept here
    [self hideUserInterfaceVideoElementsWith:self.ad hideByDefault:YES isOnClick:NO];
    if (self.endCardShown || self.isMoviePlaybackFinished) {return;}
    // AVPlayer runs the timeline to the end of a progressive file whose download broke off without
    // reporting a failure or a stall, so a video that never loaded up to its end didn't complete.
    if (![self hasLoadedMediaUpToEnd]) {
        [self handlePlaybackFailureWithError:[NSError errorWithDomain:@"Video reached its end without loading the media up to the end." code:0 userInfo:nil]];
        return;
    }
    [self.vastEventProcessor trackEventWithType:HyBidVASTAdTrackingEventType_complete];
    [self.player pause];
    [self updateVideoFrameToLastInterruption];
    [self setState:PNLiteVASTPlayerState_READY];
    [self invokeDidComplete];
    self.isMoviePlaybackFinished = YES;
}

- (BOOL)hasLoadedMediaUpToEnd {
    AVAsset *asset = self.playerItem.asset;
    if ([asset isKindOfClass:[AVURLAsset class]] && ((AVURLAsset *)asset).URL.isFileURL) { return YES; }
    return [self loadedTimeRanges:self.playerItem.loadedTimeRanges reachEndOfDuration:self.playerItem.duration];
}

- (BOOL)loadedTimeRanges:(NSArray<NSValue *> *)loadedTimeRanges reachEndOfDuration:(CMTime)duration {
    Float64 durationSeconds = CMTimeGetSeconds(duration);
    if (!CMTIME_IS_NUMERIC(duration) || isnan(durationSeconds) || durationSeconds <= 0.0) { return YES; }
    Float64 loadedEnd = 0.0;
    for (NSValue *value in loadedTimeRanges) {
        Float64 rangeEnd = CMTimeGetSeconds(CMTimeRangeGetEnd(value.CMTimeRangeValue));
        if (!isnan(rangeEnd)) { loadedEnd = MAX(loadedEnd, rangeEnd); }
    }
    return loadedEnd >= durationSeconds - PNLiteVASTPlayerLoadedMediaEndTolerance;
}

- (void)moviePlayBackDidFailToPlayToEnd:(NSNotification *)notification {
    [self handlePlaybackFailureWithError:notification.userInfo[AVPlayerItemFailedToPlayToEndTimeErrorKey]];
}

- (void)handlePlaybackFailureWithError:(NSError *)error {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self handlePlaybackFailureWithError:error]; });
        return;
    }
    if (self.hasPlaybackFailed || self.endCardShown || self.isMoviePlaybackFinished) { return; }
    if (self.currentState != PNLiteVASTPlayerState_PLAY && self.currentState != PNLiteVASTPlayerState_PAUSE) { return; }
    self.hasPlaybackFailed = YES;
    self.isMoviePlaybackFinished = YES;
    [HyBidLogger errorLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:error.localizedDescription ?: @"Video playback failed."];
    [self.player pause];
    [self removePeriodicTimeObserver];
    [self trackErrorWithType:HyBidVASTInLineLevelError errorCode:HyBidVASTErrorCodeMediaFileDisplayProblem];
    [self hideUserInterfaceVideoElementsWith:self.ad hideByDefault:YES isOnClick:NO];

    if ((self.ad.hasEndCard || self.ad.hasCustomEndCard) && !self.closeOnFinish) {
        [self showEndCard];
    } else if (self.closeOnFinish) {
        [self invokeDidClose];
    } else if (self.adFormat != HyBidAdFormatBanner) {
        [self addCloseButton];
    }
}

- (void)handleAudioSessionInterruption:(NSNotification *)notification {
    NSDictionary *info = notification.userInfo;
    NSNumber *type = info[AVAudioSessionInterruptionTypeKey];
    
    if (type.unsignedIntegerValue == AVAudioSessionInterruptionTypeBegan) {
        self.resumesOnNextAppearance = NO;
        if(self.currentState == PNLiteVASTPlayerState_PLAY) {
            [self setState:PNLiteVASTPlayerState_PAUSE];
        }
    } else if (type.unsignedIntegerValue == AVAudioSessionInterruptionTypeEnded
               && self.currentState == PNLiteVASTPlayerState_PAUSE) {
        [self resumeAfterAudioInterruption];
    }
}

- (void)resumeAfterAudioInterruption {
    if (self.adFormat != HyBidAdFormatBanner) {
        if ([HyBidInterruptionHandler.shared hasAdScreenOnTop]) { return; }
        if (!self.viewIfLoaded.window) {
            self.resumesOnNextAppearance = YES;
            return;
        }
    }
    [self setState:PNLiteVASTPlayerState_PLAY];
}

- (void)activateAudioSession:(BOOL)activate {
    NSError *categoryError = nil;
    AVAudioSession *session = [AVAudioSession sharedInstance];
    [session setCategory:(AVAudioSessionCategoryAmbient) error:&categoryError];
    
    if (categoryError) {
        [HyBidLogger errorLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Error setting the audio session category."];
    }
    
    NSError *activeError = nil;
    [session setActive:activate error:&activeError];
    
    if (activeError) {
        [HyBidLogger errorLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Error changing the audio session state."];
    }
}

- (BOOL)isContentInfoInTopLeftPosition {
    BOOL isLeftPosition = [self.iconPositionX isEqualToString: @"left"] ? YES : NO;
    BOOL isTopPosition = [self.iconPositionY isEqualToString:@"top"] ? YES : NO;
    
    return isLeftPosition && isTopPosition ? YES : NO;
}

- (BOOL)pn_shouldApplyIPadOS26ControlInsets {
    if (UI_USER_INTERFACE_IDIOM() != UIUserInterfaceIdiomPad) {
        return NO;
    }
    NSOperatingSystemVersion version = [[NSProcessInfo processInfo] operatingSystemVersion];
    return version.majorVersion >= 26;
}

- (void)pn_updateOverlayPositionsForCurrentLayout {
    if (![self pn_shouldApplyIPadOS26ControlInsets]) {
        return;
    }
    if (closeButton) {
        [self setCloseButtonPositionConstraints:closeButton];
    }
    if (self.countdownStyle == HyBidCountdownSimple && self.skipOverlay.isCloseButtonShown) {
        [self setCloseButtonPositionConstraints:self.skipOverlay];
    }
}

- (void)addCloseButton {
    [self.skipOverlay removeFromSuperview];
    if (closeButton) {
        return;
    }
    closeButton = [[HyBidCloseButton alloc] initWithRootView:self.view action:@selector(invokeDidClose) target:self ad:self.ad];
    self.ownCloseButton = closeButton;
    closeButton.inert = self.isSKOverlayPresentationInFlight;
    [self pn_updateOverlayPositionsForCurrentLayout];
}

#pragma mark - State Machine

- (BOOL)canGoToState:(PNLiteVASTPlayerState)state {
    // A failed item can't play again, so keep interruptions and resume from restarting it.
    if (self.hasPlaybackFailed && (state == PNLiteVASTPlayerState_PLAY || state == PNLiteVASTPlayerState_PAUSE)) { return NO; }
    // A covered ad stays shown, so nothing else stops a play under the app's screen (e.g. an audio interruption that ends).
    // The cover is dropped before the ad gets the focus back, so the real resume still goes through (VMI-1946)
    if (state == PNLiteVASTPlayerState_PLAY && self.isCoveredByAppScreen) { return NO; }
    BOOL result = NO;
    
    switch (state) {
        case PNLiteVASTPlayerState_IDLE:    result = YES; break;
        case PNLiteVASTPlayerState_LOAD:    result = self.currentState & PNLiteVASTPlayerState_IDLE; break;
        case PNLiteVASTPlayerState_READY:   result = self.currentState & (PNLiteVASTPlayerState_PLAY|PNLiteVASTPlayerState_LOAD); break;
        case PNLiteVASTPlayerState_PLAY:
        {
            if ((self.currentState & PNLiteVASTPlayerState_READY) && !self.shown) {
                self.wantsToPlay = YES;
                [HyBidLogger warningLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"You're trying to play when the view is not add to the screen, it will be played as soon as the view is add to the screen."];
            }
            BOOL hostDismissed = [self isHostDismissedOrBeingDismissed];
            if (hostDismissed) {
                [HyBidLogger warningLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Not playing because the full-screen host is dismissed or being dismissed."];
            }
            result = (self.currentState & (PNLiteVASTPlayerState_READY|PNLiteVASTPlayerState_PAUSE)) && self.shown && !hostDismissed;
        }
            break;
        case PNLiteVASTPlayerState_PAUSE:   result = (self.currentState & PNLiteVASTPlayerState_PLAY) && self.shown; break;
        default: break;
    }
    
    return result;
}

- (void)setState:(PNLiteVASTPlayerState)state {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self setState:state]; });
        return;
    }
    if ([self canGoToState:state]) {
        self.currentState = state;
        switch (self.currentState) {
            case PNLiteVASTPlayerState_IDLE:    [self setIdleState];    break;
            case PNLiteVASTPlayerState_LOAD:    [self setLoadState];    break;
            case PNLiteVASTPlayerState_READY:   [self setReadyState];   break;
            case PNLiteVASTPlayerState_PLAY:    [self setPlayState];    break;
            case PNLiteVASTPlayerState_PAUSE:   [self setPauseState];   break;
        }
    } else {
        [HyBidLogger warningLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat:@"Cannot go to state %lu, invalid previous state.", (unsigned long)state]];
    }
}

- (void)setIdleState {
    self.loadingSpin.hidden = YES;
    self.btnMute.hidden = YES;
    [self setHiddenBtnOpenOffer: YES];
    self.viewProgress.hidden = YES;
    [self hideUserInterfaceVideoElementsWith:self.ad hideByDefault:self.viewProgress.hidden isOnClick:NO];
    self.wantsToPlay = NO;
    [self.loadingSpin stopAnimating];
    
    [self close];
}

- (void)applySkipOffsetFromVastArray:(NSArray *)vastArray {
    HyBidSkipOffsetResolution *resolution = [self resolveSkipOffsetFromVastArray:vastArray];
    if (resolution.skipOffset != nil) {
        self.skipOffset = resolution.skipOffset;
    }
    if ((self.adFormat == HyBidAdFormatInterstitial || self.adFormat == HyBidAdFormatRewarded) && resolution.hasInvalidVASTSkipOffset) {
        [self trackErrorWithType:HyBidVASTInLineLevelError errorCode:HyBidVASTErrorCodeSchemaValidation];
    }
}

- (HyBidSkipOffsetResolution *)resolveSkipOffsetFromVastArray:(NSArray *)vastArray {
    NSMutableArray<NSString *> *skipOffsetChain = [NSMutableArray new];
    NSString *inlineDuration = nil;
    BOOL hasReachedInline = NO;

    for (NSData *vast in vastArray) {
        HyBidVASTAd *ad = [HyBidVASTAd playedAdFromVASTDocument:vast];
        NSArray<HyBidVASTCreative *> *creatives = [ad wrapper] != nil ? [[ad wrapper] creatives] : [[ad inLine] creatives];
        if (creatives == nil) {
            continue;
        }
        HyBidVASTLinear *linear = [HyBidVASTAd firstLinearInCreatives:creatives];
        if ([linear skipOffset] != nil) {
            [skipOffsetChain addObject:[linear skipOffset]];
        }
        if ([ad wrapper] == nil) {
            inlineDuration = [linear duration];
            hasReachedInline = YES;
        }
        if (hasReachedInline) {
            break;
        }
    }

    NSNumber *remoteConfigOffset = nil;
    NSString *remoteConfigPercentage = nil;
    if (self.adFormat == HyBidAdFormatRewarded) {
        remoteConfigOffset = self.ad.rewardedVideoSkipOffset;
        remoteConfigPercentage = self.ad.rewardedVideoSkipOffsetPercentage;
    } else if (self.adFormat == HyBidAdFormatInterstitial) {
        remoteConfigOffset = self.ad.videoSkipOffset;
        remoteConfigPercentage = self.ad.videoSkipOffsetPercentage;
    }

    return [HyBidSkipOffsetResolver resolveWithSkipOffsetChain:skipOffsetChain
                                                durationString:inlineDuration
                                            remoteConfigOffset:remoteConfigOffset
                                        remoteConfigPercentage:remoteConfigPercentage
                                              sdkDefaultOffset:[self defaultVideoSkipOffset]];
}

- (NSNumber *)defaultVideoSkipOffset {
    if (self.adFormat == HyBidAdFormatRewarded) {
        return @(HyBidSkipOffset.DEFAULT_REWARDED_VIDEO_SKIP_OFFSET);
    } else if (self.adFormat == HyBidAdFormatInterstitial) {
        if ((self.ad.hasEndCard || self.ad.hasCustomEndCard) && HyBidConstants.showEndCard) {
            return @(HyBidSkipOffset.DEFAULT_VIDEO_SKIP_OFFSET);
        }
        return @(HyBidSkipOffset.DEFAULT_SKIP_OFFSET_WITHOUT_ENDCARD);
    }
    return nil;
}

- (void)setLoadState {
    self.loadingSpin.hidden = NO;
    self.btnMute.hidden = YES;
    [self setHiddenBtnOpenOffer: YES];
    self.viewProgress.hidden = YES;
    [self hideUserInterfaceVideoElementsWith:self.ad hideByDefault:self.viewProgress.hidden isOnClick:NO];
    self.wantsToPlay = NO;
    [self.loadingSpin startAnimating];
    
    if (self.videoAdCacheItem.vastModel) {
        [self startLoadTimeoutTimer];
        self.hyBidVastModel = self.videoAdCacheItem.vastModel;
        [self fetchEndCards];

        if ([[self.hyBidVastModel ads] count] > 0) {
            HyBidVASTLinear *cachedLinear = [[self.hyBidVastModel playedAd] inLineLinear];
            NSOrderedSet *vastSet = [[NSOrderedSet alloc] initWithArray:self.videoAdCacheItem.vastModel.vastArray];
            self.vastCachedArray = [[NSMutableArray alloc] initWithArray:[vastSet array]];

            self.events = [self setTrackingEvents: self.vastCachedArray];
            self.vastEventProcessor = [self createVASTEventProcessor];
            [self trackSkippedAdErrorsOfVASTModel:self.hyBidVastModel];
            [self applySkipOffsetFromVastArray:self.vastCachedArray];

            HyBidVASTMediaFiles *cachedMediaFiles = [cachedLinear mediaFiles];
            NSString *mediaUrl = [HyBidVASTMediaFilePicker pick:[cachedMediaFiles mediaFiles]].url;
            
            if(!mediaUrl) {
                [HyBidLogger errorLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Did not find a compatible media file."];
                NSError *mediaNotFoundError = [NSError errorWithDomain:@"Not found compatible media with this device." code:HyBidErrorCodeInternal userInfo:nil];
                [self invokeDidFailLoadingWithError:mediaNotFoundError errorType:HyBidVASTInLineLevelError errorCode:[self errorCodeForAdWithoutMediaFile:[self.hyBidVastModel playedAd]]];
            } else {
                if (mediaUrl != nil && ![mediaUrl isEqualToString:@""]) {
                    NSString *decodedMediaUrl = [mediaUrl stringByRemovingPercentEncoding];
                    if ([mediaUrl isEqualToString:decodedMediaUrl]) {
                        mediaUrl = [mediaUrl stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
                    }
                    [self createVideoPlayerWithVideoUrl:[[NSURL alloc] initWithString: mediaUrl]];
                }
            }
        } else {
            [HyBidLogger errorLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"VAST does not contain any ads."];
            NSError *noAdFoundError = [NSError errorWithDomain:@"VAST does not contain any ads." code:HyBidErrorCodeNullAd userInfo:nil];
            [self invokeDidFailLoadingWithError:noAdFoundError errorType:HyBidVASTWrapperLevelError errorCode:HyBidVASTErrorCodeNoAdsAfterWrapper];
        }
    } else if (self.vastUrl || self.vastString) {
        // A parser per load: a load started before this one can't share its state, and its late result is told
        // apart below. close (e.g. after the load timeout) drops the parser too.
        HyBidVASTParser *parser = [[HyBidVASTParser alloc] init];
        self.vastParser = parser;
        [self startLoadTimeoutTimer];
        // The parse ends before the load timer fires, so a Wrapper chain that runs out of time still gets its 301.
        parser.loadTimeout = MAX(self.loadTimeout - PNLiteVASTPlayerParseTimeoutMargin, self.loadTimeout / 2);
        __weak PNLiteVASTPlayerViewController *weakSelf = self;
        // Made now, not in the block: by the time a slow chain fails the player can be closed and released, and the
        // Error URLs must still go out. Its delegate is weak, so it doesn't keep the player.
        HyBidVASTEventProcessor *lateFailureProcessor = [self createVASTEventProcessor];
        HyBidVastParserCompletionBlock completion = ^(HyBidVASTModel *model, HyBidVASTParserError *error) {
            // Weak in the block: a strong capture kept a closed player alive until a slow Wrapper chain ended.
            __strong PNLiteVASTPlayerViewController *strongSelf = weakSelf;
            if (strongSelf.vastParser != parser) {
                // The load is over (close after a timeout or failure, or the player is gone), but a Wrapper chain
                // that fails late still reports its Error URLs. The delegate is not told again.
                if (!model && error.errorTagURLs.count > 0) {
                    [lateFailureProcessor sendVASTErrorUrls:error.errorTagURLs
                                                   withType:HyBidVASTParserErrorURL
                                                  errorCode:error.vastErrorCode];
                }
                return;
            }
            if (!model) {
                // The parser error already has the publisher code (6 no-fill, 2 broken XML, 32 fetch failure, ...),
                // the same the ad request path reports, so mediation sees one code per creative with auto-cache on or off.
                NSInteger code = error ? error.code : HyBidErrorCodeInternal;
                NSError *parseError = [NSError errorWithDomain:[NSString stringWithFormat:@"%ld", (long)error.parserErrorType]
                                                          code:code
                                                      userInfo:nil];
                // No model, so the error pixels come with the parser error, as on the ad request paths.
                if (!weakSelf.vastEventProcessor) {
                    weakSelf.vastEventProcessor = [weakSelf createVASTEventProcessor];
                }
                [weakSelf.vastEventProcessor sendVASTErrorUrls:error.errorTagURLs withType:HyBidVASTParserErrorURL errorCode:error.vastErrorCode];
                [weakSelf invokeDidFailLoadingWithError:parseError errorType:HyBidVASTAdLevelError errorCode:error.vastErrorCode];
            } else {
                // Set before the Ad check, the error pixels of a VAST without an Ad are read from it too.
                NSOrderedSet *vastSet = [[NSOrderedSet alloc] initWithArray:model.vastArray];
                weakSelf.vastArray = [[NSMutableArray alloc] initWithArray:[vastSet array]];

                if ([[model ads] count] > 0) {
                    HyBidVASTAd *playedAd = [model playedAd];
                    HyBidVASTLinear *linear = [playedAd inLineLinear];
                    HyBidVASTMediaFiles *mediaFiles = [linear mediaFiles];

                    NSString *mediaUrl = [HyBidVASTMediaFilePicker pick:[mediaFiles mediaFiles]].url;
                    weakSelf.hyBidVastModel = model;

                    strongSelf.events = [strongSelf setTrackingEvents:strongSelf.vastArray];
                    weakSelf.vastEventProcessor = [strongSelf createVASTEventProcessor];
                    [strongSelf trackSkippedAdErrorsOfVASTModel:model];
                    
                    [strongSelf applySkipOffsetFromVastArray:strongSelf.vastArray];
                    
                    if ([playedAd wrapper]) {
                        [HyBidLogger errorLogFromClass:NSStringFromClass([strongSelf class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Did not find an InLine ad."];
                    }
                    
                    [strongSelf fetchEndCards];
                        
                    if(!mediaUrl) {
                        [HyBidLogger errorLogFromClass:NSStringFromClass([strongSelf class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Did not find a compatible media file."];
                        NSError *mediaNotFoundError = [NSError errorWithDomain:@"Not found compatible media with this device." code:HyBidErrorCodeInternal userInfo:nil];
                        [weakSelf invokeDidFailLoadingWithError:mediaNotFoundError errorType:HyBidVASTInLineLevelError errorCode:[weakSelf errorCodeForAdWithoutMediaFile:playedAd]];
                    } else {
                        if (mediaUrl != nil && ![mediaUrl isEqualToString:@""]) {
                            NSString *decodedMediaUrl = [mediaUrl stringByRemovingPercentEncoding];
                            if ([mediaUrl isEqualToString:decodedMediaUrl]) {
                                mediaUrl = [mediaUrl stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
                            }
                            [weakSelf createVideoPlayerWithVideoUrl:[[NSURL alloc] initWithString: mediaUrl]];
                        }
                    }
                } else {
                    [HyBidLogger errorLogFromClass:NSStringFromClass([strongSelf class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"VAST does not contain any ads."];
                    NSError *noAdFoundError = [NSError errorWithDomain:@"VAST does not contain any ads." code:HyBidErrorCodeNullAd userInfo:nil];
                    [weakSelf invokeDidFailLoadingWithError:noAdFoundError errorType:HyBidVASTWrapperLevelError errorCode:HyBidVASTErrorCodeNoAdsAfterWrapper];
                }
            }
        };
        
        if (self.vastUrl != nil) {
            [self.vastParser parseWithUrl:self.vastUrl
                               completion:completion];
        } else if (self.vastString != nil) {
            [self.vastParser parseWithData:[self.vastString dataUsingEncoding:NSUTF8StringEncoding] completion:completion];
        } else {
            NSError *unexpectedError = [NSError errorWithDomain:@"Unexpected Error." code:HyBidErrorCodeInternal userInfo:nil];
            [self invokeDidFailLoadingWithError:unexpectedError errorType:HyBidVASTAdLevelError errorCode:HyBidVASTErrorCodeUndefined];
        }
    } else {
        [HyBidLogger warningLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"VAST is nil and required."];
        [self setState:PNLiteVASTPlayerState_IDLE];
    }
}

- (void)setReadyState {
    self.loadingSpin.hidden = YES;
    self.btnMute.hidden = YES;
    self.viewProgress.hidden = YES;
    [self hideUserInterfaceVideoElementsWith:self.ad hideByDefault:self.viewProgress.hidden isOnClick:NO];
    self.loadingSpin.hidden = YES;
    
    if(!self.layer) {
        self.layer = [AVPlayerLayer playerLayerWithPlayer:self.player];
        self.layer.videoGravity = AVLayerVideoGravityResizeAspect;
        self.layer.frame = self.view.bounds;
        [self.view.layer insertSublayer:self.layer atIndex:0];
    }
}

- (void)setPlayState {
    if (!self.interruptionHandlerActivated) {
        [[HyBidInterruptionHandler shared] activateContext:HyBidAdContextVastPlayer with:self];
        self.interruptionHandlerActivated = YES;
    }
    [self activateAudioSession:YES];
    self.loadingSpin.hidden = YES;
    self.btnMute.hidden = NO;
    
    self.btnMute.backgroundColor = UIColor.clearColor;
    [self.btnMute setClipsToBounds: YES];
    self.btnMute.layer.cornerRadius = self.btnMute.layer.frame.size.width / 2;
    [self.view bringSubviewToFront: self.btnMute];
    [self.view bringSubviewToFront: self.contentInfoViewContainer];
    
    [self setHiddenBtnOpenOffer: NO];
    self.viewProgress.hidden = NO;
    [self hideUserInterfaceVideoElementsWith:self.ad hideByDefault:self.viewProgress.hidden isOnClick:NO];
    self.wantsToPlay = NO;
    [self.loadingSpin stopAnimating];
    
    // Start playback
    [self.player play];
    if(self.skipOverlay){
        [self playCountdownView];
    }
    
    if (!self.hasFiredStartEvent) {
        [self.vastEventProcessor trackEventWithType:HyBidVASTAdTrackingEventType_start];
        self.hasFiredStartEvent = YES;
        if ([self.hyBidVastModel.ads count] > 0) {
            if (self.hyBidVastModel.ads.count > 0 && self.vastImpressions.count > 0) {
                for (NSString *impression in [[self.vastImpressions reverseObjectEnumerator] allObjects])
                    [self.vastEventProcessor trackImpressionWith: impression];
            }
        }
        
        [self.vastEventProcessor trackEventWithType:HyBidVASTAdTrackingEventType_creativeView];
        [[HyBidViewabilityNativeVideoAdSession sharedInstance] fireOMIDStartEventWithDuration:[self duration] withVolume:self.player.volume];
        [[HyBidViewabilityNativeVideoAdSession sharedInstance] fireOMIDImpressionOccuredEvent:self.adSession];
    } else if ([self currentPlaybackTime] > 0) {
        [self.vastEventProcessor trackEventWithType:HyBidVASTAdTrackingEventType_resume];
    }
    if (self.adFormat == HyBidAdFormatInterstitial || self.adFormat == HyBidAdFormatRewarded) {
        [[HyBidViewabilityNativeVideoAdSession sharedInstance] fireOMIDPlayerStateEventWithFullscreenInfo:YES];
    }

    [self invokeDidStartPlaying];
}

- (void)setPauseState {
    [self activateAudioSession:NO];
    self.loadingSpin.hidden = YES;
    self.btnMute.hidden = NO;
    
    [self setHiddenBtnOpenOffer: NO];
    
    self.viewProgress.hidden = NO;
    [self hideUserInterfaceVideoElementsWith:self.ad hideByDefault:self.viewProgress.hidden isOnClick:NO];
    if(self.adFormat == HyBidAdFormatBanner){
        self.wantsToPlay = YES;
    }
    [self.loadingSpin stopAnimating];
    
    [self.player pause];
    [self updateVideoFrameToLastInterruption];
    if(self.skipOverlay){
        [self pauseCountdownView];
    }
    if([self currentPlaybackTime] > 0) {
        [self.vastEventProcessor trackEventWithType:HyBidVASTAdTrackingEventType_pause];
    }
    [self invokeDidPause];
}

- (void)togglePlaybackStateOnSuccess:(BOOL)success
{
    if(!success){
        if(self.currentState == PNLiteVASTPlayerState_PAUSE){
            [self setState:PNLiteVASTPlayerState_PLAY];
        }
    } else {
        if(self.currentState == PNLiteVASTPlayerState_PLAY){
            [self setState:PNLiteVASTPlayerState_PAUSE];
        }
    }
}

- (HyBidVASTAd *)getVastAd
{
    if (self.videoAdCacheItem.vastModel) {
        return self.vastAd = [self.videoAdCacheItem.vastModel playedAd];
    } else if ([[self.hyBidVastModel ads] count] > 0) {
        return self.vastAd = [self.hyBidVastModel playedAd];
    } else {
        return nil;
    }
}


- (NSDictionary<NSString *, NSMutableArray<NSString *> *> *)setTrackingEvents:(NSArray *)vastArray {
    NSMutableDictionary<NSString *, NSMutableArray<NSString *> *> *eventsDictionary = [NSMutableDictionary new];

    if (vastArray != nil && vastArray.count != 0) {
        for (NSData *vast in vastArray) {
            HyBidVASTAd *ad = [HyBidVASTAd playedAdFromVASTDocument:vast];

            if ([ad wrapper] != nil) {
                [self processCreatives:[[ad wrapper] creatives] intoDictionary:eventsDictionary];
                if (ad.wrapper.impressions && ad.wrapper.impressions.count != 0) {
                    for (HyBidVASTImpression *impression in ad.wrapper.impressions) {
                        NSString *url = impression.url;
                        if (url && url.length != 0) {
                            [self.vastImpressions addObject: url];
                        }
                    }
                }
            } else if ([ad inLine] != nil) {
                [self processCreatives:[[ad inLine] creatives] intoDictionary:eventsDictionary];
                if (ad.inLine.impressions && ad.inLine.impressions.count != 0) {
                    for (HyBidVASTImpression *impression in ad.inLine.impressions) {
                        NSString *url = impression.url;
                        if (url && url.length != 0) {
                            [self.vastImpressions addObject: url];
                        }
                    }
                }
            }
        }
    }
    
    return eventsDictionary;
}

- (void)processCreatives:(NSArray<HyBidVASTCreative *> *)creatives intoDictionary:(NSMutableDictionary<NSString *, NSMutableArray<NSString *> *> *)eventsDictionary {
    HyBidVASTCompanionAds *companionAds;
    for (HyBidVASTCreative *creative in creatives) {
        HyBidVASTLinear *linear = [creative linear];
        HyBidVASTTrackingEvents *trackingObject = [linear trackingEvents];
        HyBidVASTVideoClicks *videoClicksObject = [linear videoClicks];
        
        for (HyBidVASTTracking *tracking in [trackingObject events]) {
            NSString *event = [tracking event];
            NSString *url = [tracking url];
            
            if (event != nil && url != nil) {
                NSMutableArray<NSString *> *urls = eventsDictionary[event];
                if (!urls) {
                    urls = [NSMutableArray arrayWithObject:url];
                    eventsDictionary[event] = urls;
                } else {
                    [urls addObject:url];
                }
                if ([event isEqual: HyBidVASTAdTrackingEventType_progress]) {
                    NSArray *components = [[tracking offset] componentsSeparatedByString:@":"];
                    if (components.count > 0) {
                        NSInteger lastIndex = components.count - 1;
                        NSInteger progressOffset = [components[lastIndex] integerValue];
                        self.progressTrackingEvents[@(progressOffset).stringValue] = [tracking url];
                    }
                }
            }
        }
        if ([creative companionAds] != nil) {
            companionAds = [creative companionAds];
            if ([self.ad.endcardEnabled boolValue] || (self.ad.endcardEnabled == nil && HyBidConstants.showEndCard)) {
                for (HyBidVASTCompanion *companion in [companionAds companions]) {
                    for (HyBidVASTCompanionClickTracking *clickTracking in [companion companionClickTracking]) {
                        NSString *clickTrackingContent = [clickTracking content];
                        if (clickTrackingContent && clickTrackingContent.length != 0) {
                            [self.vastCompanionsClicksTracking addObject: clickTrackingContent];
                        }
                    }
                }
            }
        }
        
        for (HyBidVASTClickTracking *clickTracking in [videoClicksObject clickTrackings]) {
            NSString *content = [clickTracking content];
            if (content && content.length != 0) {
                [self.vastVideoClicksTracking addObject: content];
            }
        }
    }
}

- (void)parseCompanionsFromArray:(NSArray *)vastArray completion:(void(^)(void))completion {
    HyBidVASTCompanionAds *companionAds;
    HyBidVASTCompanion *companion;
    dispatch_group_t group = dispatch_group_create();

    for (NSData *vast in vastArray){
        HyBidVASTAd *ad = [HyBidVASTAd playedAdFromVASTDocument:vast];
        if ([ad wrapper] != nil) {
            NSArray<HyBidVASTCreative *> *creatives = [[ad wrapper] creatives];
            self.ctaButton = [[ad wrapper] ctaButton];
            for (HyBidVASTCreative *creative in creatives) {
                if ([creative companionAds] != nil) {
                    companionAds = [creative companionAds];
                    companion = [self.endCardManager pickBestCompanionFromCompanionAds:companionAds];
                    dispatch_group_enter(group);
                    [self.endCardManager addCompanion:companion completion:^{
                        dispatch_group_leave(group);
                    }];
                    for (HyBidVASTCompanion *companion in [companionAds companions]) {
                        NSString *companionClickThrougContent = [[companion companionClickThrough] content];
                        if (companionClickThrougContent) {
                            [self.vastCompanionsClicksThrough addObject: companionClickThrougContent];
                        }
                    }
                }
            }
        }
        if ([ad inLine] != nil) {
            self.ctaButton = [[ad inLine] ctaButton];
            NSArray<HyBidVASTCreative *> *creatives = [[ad inLine] creatives];
            for (HyBidVASTCreative *creative in creatives) {
                if ([creative companionAds] != nil) {
                    companionAds = [creative companionAds];
                    companion = [self.endCardManager pickBestCompanionFromCompanionAds:companionAds];
                    dispatch_group_enter(group);
                    [self.endCardManager addCompanion:companion completion:^{
                        dispatch_group_leave(group);
                    }];
                    for (HyBidVASTCompanion *companion in [companionAds companions]) {
                        NSString *companionClickThrougContent = [[companion companionClickThrough] content];
                        if (companionClickThrougContent) {
                            [self.vastCompanionsClicksThrough addObject: companionClickThrougContent];
                        }
                    }
                }
            }
        }
    }

    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        if ([self.endCardManager endCards].lastObject != nil && ([self.ad.endcardEnabled boolValue] || (self.ad.endcardEnabled == nil && HyBidConstants.showEndCard))) {
            [self.endCards addObject:[self.endCardManager endCards].lastObject];
        }
        if (completion) {
            completion();
        }
    });
}

- (void)fetchEndCards
{
    if (self.ad.hasCustomEndCard || (self.ad.customEndcardEnabled == nil && HyBidConstants.showCustomEndCard)) {
        HyBidEndCard *customEndCard = [[HyBidEndCard alloc] init];
        [customEndCard setType:HyBidEndCardType_HTML];
        
        [customEndCard setContent:self.ad.customEndCardData];
                        
        [customEndCard setIsCustomEndCard:YES];
        self.ad.customEndCard = customEndCard;
        [self.endCards addObject:customEndCard];
    }

    void (^parseCompletion)(void) = ^{ };

    if (self.vastArray != nil && self.vastArray.count != 0) {
        [self parseCompanionsFromArray:self.vastArray completion:parseCompletion];
    } else {
        HyBidVASTAd *ad = [self getVastAd];
        if (ad == nil) {
            return;
        }
        NSArray *vastArray = self.videoAdCacheItem.vastModel.vastArray;
        if (vastArray != nil && vastArray.count != 0) {
            [self parseCompanionsFromArray:vastArray completion:parseCompletion];
        }
    }
}

- (void)showEndCard
{
    HyBidSKAdNetworkViewController.shared.avoidAutoStoreKitPresentationAfterReplay = NO;
    HyBidEndCard *endCard;
    NSUInteger endCardCount;
    [self deactivateInterruptionContext];
    [self.endCards sortUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"isCustomEndCard" ascending:YES]]];
    if (self.ad.hasCustomEndCard) {
        endCard = [self.endCards firstObject];
        endCardCount = PNLiteVASTPlayerCustomEndCardValue;
    } else {
        endCard = [self.endCards lastObject];
        endCardCount = PNLiteVASTPlayerWrapperMaximumValue;
    }
    self.endCardView = [[HyBidEndCardView alloc] initWithDelegate:self
                                                                    withViewController:self
                                                                                withAd:self.ad
                                                                            withVASTAd:[self getVastAd]
                                                                        isInterstitial:(self.adFormat == HyBidAdFormatInterstitial || self.adFormat == HyBidAdFormatRewarded)
                                                                         iconXposition:self.iconPositionX
                                                                         iconYposition:self.iconPositionY
                                                                        withSkipButton:self.endCards.count == endCardCount
                                                           vastCompanionsClicksThrough:[self.vastCompanionsClicksThrough copy]
                                                          vastCompanionsClicksTracking:[self.vastCompanionsClicksTracking copy]
                                              vastVideoClicksTracking:[self.vastVideoClicksTracking copy]
                                               hasTrackedEndCardClick:(endCard != nil && [self.trackedEndCards containsObject:endCard])
                                                 hasTrackedVideoClick:self.hasTrackedVideoClick
                                                 hasTrackedCompanionClickEvent:self.hasTrackedCompanionClickEvent
                                             hasTrackedCompanionClick:self.hasTrackedCompanionClick];
    
    if (self.delegate && [self.delegate respondsToSelector:@selector(vastPlayerWillShowEndCard:isCustomEndCard:skOverlayDelegate:customCTADelegate:)]) {
        [self.delegate vastPlayerWillShowEndCard:self
                                 isCustomEndCard:endCard.isCustomEndCard
                               skOverlayDelegate:self.endCardView
                               customCTADelegate:self.endCardView];
    }

    if(self.skipOverlay){
        [self.skipOverlay removeFromSuperview];
    }
    
    [self.player pause];
    [self.btnMute removeFromSuperview];
    [self.btnOpenOffer setHidden:YES];
    [self.viewProgress setHidden:YES];
    self.endCardShown = YES;
    self.isMoviePlaybackFinished = YES;
    if (self.ad.hasCustomEndCard) {
        [self updateVideoFrameToLastInterruption];
    } else {
        [self.player seekToTime:self.player.currentItem.duration
                toleranceBefore:kCMTimeZero
                 toleranceAfter:kCMTimePositiveInfinity];
    }
    [self setState:PNLiteVASTPlayerState_READY];

    [self.endCardView displayEndCard:endCard withCTAButton:self.ctaButton withViewController:self];
    self.ad.shouldReportCustomEndcardImpression = endCard.isCustomEndCard;
    if (endCard.isCustomEndCard) {
        [self.contentInfoViewContainer setHidden: YES];
    }
    [self.view addSubview:self.endCardView];
    self.endCardView.frame = self.view.frame;
    [self addingConstrainsForEndcard];
    if ([self.delegate respondsToSelector:@selector(vastPlayerDidShowEndCard:endcard:)]) {
        [self.delegate vastPlayerDidShowEndCard:self endcard:endCard];
    }
    
    self.currentEndCard = endCard;
    
    if (!endCard.isCustomEndCard) {
        [[HyBidViewabilityManager sharedInstance]reportEvent:HyBidReportingEventType.COMPANION_VIEW];
    }
    if ([self.endCards containsObject:endCard]) {
        [self.endCards removeObject:endCard];
    }
}

- (BOOL)isHideEnabled {
    return [HyBidAdExperienceManager isBrandAd:self.ad] && self.ad.hideControls == YES;
}

- (void)triggerAutoStorekitPage {
    // The ad is closing once StoreKit answers (VMI-1930), so the SDK's own App Store page must not open over the app
    if (self.isCloseHeldForSKOverlayPresentation) {
        [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Not opening the App Store page: the ad's close waits for the SKOverlay presentation."];
        return;
    }
    HyBidSkAdNetworkModel *skAdNetworkModel = self.ad.isUsingOpenRTB ? [self.ad getOpenRTBSkAdNetworkModel] : [self.ad getSkAdNetworkModel];
    NSMutableDictionary* productParams = [[skAdNetworkModel getStoreKitParameters] mutableCopy];
   
    if (productParams.count != 0) {
        [HyBidStoreKitUtils insertFidelitiesIntoDictionaryIfNeeded:productParams];
        
        if ([productParams count] > 0 && [skAdNetworkModel isSKAdNetworkIDVisible:productParams]) {
            self.isAutoStoreKit = YES;
            NSDictionary *cleanedParams = [HyBidStoreKitUtils cleanUpProductParams:productParams];
            NSLog(@"HyBid SKAN params dictionary: %@", cleanedParams);
            [HyBidSKAdNetworkViewController.shared
             presentStoreKitViewWithProductParameters:cleanedParams
             adFormat:self.adFormat == HyBidAdFormatBanner
             ? HyBidReportingAdFormat.BANNER
             : self.adFormat == HyBidAdFormatInterstitial
                ? HyBidReportingAdFormat.FULLSCREEN
                : HyBidReportingAdFormat.REWARDED
             isAutoStoreKitView:self.isAutoStoreKit
             ad:self.ad];
        }
    }
}

- (void)setHiddenBtnOpenOffer:(BOOL)hidden {
    if (hidden) {
        [self hiddeBtnOpenOfferInMainThread:hidden];
    } else {
        if (self.fullscreenClickabilityBehaviour == HB_ACTION_BUTTON) {
            if (self.adFormat == HyBidAdFormatBanner) {
                [self hiddeBtnOpenOfferInMainThread:hidden];
            } else if (!self.isCustomCTAValid) {
                [self hiddeBtnOpenOfferInMainThread:hidden];
            }
        }
    }
}

- (void)settingCTAStyle {
    
    CGSize ctaSize = [self.ad ctaData].sizeValue;
    
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!weakSelf) { return; }
        weakSelf.btnOpenOffer.translatesAutoresizingMaskIntoConstraints = false;
        
        [[weakSelf.btnOpenOffer.widthAnchor constraintEqualToConstant: ctaSize.width] setActive: YES];
        [[weakSelf.btnOpenOffer.heightAnchor constraintEqualToConstant: ctaSize.height] setActive: YES];
        
        [weakSelf settingCTAPosition];
    });
    
    self.btnOpenOffer.titleLabel.font = [UIFont systemFontOfSize:[self.ad ctaData].fontSize];
    self.btnOpenOffer.accessibilityIdentifier = [self.ad ctaData].accessibilityIdentifierString;
    
    if ([self.ad ctaData].size == HyBidCTASizeMedium || [self.ad ctaData].size == HyBidCTASizeLarge) {
        self.btnOpenOffer.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
        [self.btnOpenOffer setTitleColor:UIColor.blackColor forState:UIControlStateNormal];
        
        NSString *path = [[NSBundle bundleForClass:[self class]]pathForResource:@"HyBidExternalLink" ofType:@"png"];
        UIImage* image = [[UIImage alloc] initWithContentsOfFile: path];
        
        if (image) {
            image = [[self.ad ctaData] ctaImageWithFixedSizeWithImage:image];
            [self.btnOpenOffer setImage:image forState:UIControlStateNormal];
        }

        [self setCTABackgroundColor];
    } else if (self.adFormat != HyBidAdFormatBanner) {
        [self.btnOpenOffer setBackgroundColor: [UIColor.clearColor colorWithAlphaComponent:0.5]];
    }
}

- (void)settingCTAPosition {
    self.btnOpenOfferBottomConstraint.constant = [self.ad ctaData].locationBottomConstraint;
    self.btnOpenOfferLeadingConstraint.constant = [self.ad ctaData].locationLeadingConstraint;
}

- (void)setCTABackgroundColor {
    CAGradientLayer *gradientLayer = [CAGradientLayer layer];
    gradientLayer.frame = self.btnOpenOffer.bounds;
    gradientLayer.colors = @[ (__bridge id)[UIColor colorWithRed: 1.00 green: 0.99 blue: 0.93 alpha: 1.00].CGColor,
                              (__bridge id)[UIColor colorWithRed: 0.86 green: 0.85 blue: 1.00 alpha: 1.00].CGColor];
    gradientLayer.startPoint = CGPointMake(0.0, 0.5);
    gradientLayer.endPoint = CGPointMake(1.0, 0.5);
    
    UIGraphicsBeginImageContext(gradientLayer.bounds.size);
    [gradientLayer renderInContext:UIGraphicsGetCurrentContext()];
    UIImage *gradientImage = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    
    [self.btnOpenOffer setBackgroundImage:gradientImage forState:UIControlStateNormal];
}

- (void)setRoundedCornersOf:(UIView *)view corners:(UIRectCorner)corners radius:(CGSize)size {
    UIBezierPath* maskPath = [UIBezierPath bezierPathWithRoundedRect:view.bounds byRoundingCorners:corners cornerRadii:size];
    
    CAShapeLayer* maskLayer = [[CAShapeLayer alloc] init];
    maskLayer.frame = view.bounds;
    maskLayer.path = maskPath.CGPath;
    
    view.layer.mask = maskLayer;
}

- (void)hiddeBtnOpenOfferInMainThread:(BOOL)hidden {
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        [weakSelf.btnOpenOffer setHidden:hidden];
    });
}

// MARK: - HyBidEndCardViewDelegate

- (void)endCardViewCloseButtonTapped {
    self.vastPlayerHasElementOnTop = NO;
    [self invokeDidClose];
}

- (void)endCardViewSkipButtonTapped {
    [self showEndCard];
}

- (void)endCardViewClicked:(BOOL)triggerAdClick aakCustomClickAd:(HyBidAdAttributionCustomClickAdsWrapper *)aakCustomClickAd {
    if(triggerAdClick){
        [self trackClickWithAAKCustomClickAd:aakCustomClickAd];
    } else {
        [self invokeDidClickOffer];
    }
}

- (void)endCardViewCustomCTAClicked {
    [self invokeDidClickCustomCTAOnEndCard:YES];
}

- (void)endCardViewCustomCTAPresented {
    [self invokeDidShowCustomCTA];
}

- (void)syncAutomaticClickTrackingStateFromEndCardView {
    if ([self.endCardView hasTrackedEndCardClick]) {
        if (!self.trackedEndCards) {
            self.trackedEndCards = [NSMutableSet set];
        }
        HyBidEndCard *endCard = [self.endCardView endCard];
        if (endCard) {
            [self.trackedEndCards addObject:endCard];
        }
    }
    if ([self.endCardView hasTrackedCompanionClick]) {
        self.hasTrackedCompanionClick = YES;
    }
    if ([self.endCardView hasTrackedVideoClick]) {
        self.hasTrackedVideoClick = YES;
    }
    if ([self.endCardView hasTrackedCompanionClickEvent]) {
        self.hasTrackedCompanionClickEvent = YES;
    }
}

- (void)endCardViewSKOverlayClicked:(BOOL)triggerAdClick clickType:(HyBidSKOverlayAutomaticCLickType)clickType isFirstPresentation:(BOOL)isFirstPresentation {
    [self syncAutomaticClickTrackingStateFromEndCardView];
    if(triggerAdClick){
        [self trackClickForSKOverlayWithClickType:clickType isFirstPresentation:isFirstPresentation];
    } else {
        [self invokeDidClickForSKOverlayWithClickType:clickType];
    }
}

- (void)endCardViewAutoStorekitClicked:(BOOL)triggerAdClick clickType:(HyBidStorekitAutomaticClickType)clickType {
    [self syncAutomaticClickTrackingStateFromEndCardView];
    if(triggerAdClick){
        [self trackClickForAutoStorekit:clickType];
    } else {
        [self invokeDidClickForAutoStorekit:clickType];
    }
}

- (void)endCardViewRedirectedWithSuccess:(BOOL)success {
    [self togglePlaybackStateOnSuccess:success];
}

- (void)endCardViewFailedToLoad {
    [self.contentInfoViewContainer setHidden:NO];
    if (self.endCards.count > 0) {
        [self endCardViewSkipButtonTapped];
    } else {
        if(self.endCardView != nil) {
            [self.endCardView removeFromSuperview];
        }
        [self updateVideoFrameToLastInterruption];
        [self addCloseButton];
    }
}

- (void)endCardViewDidDisplay {
    self.vastPlayerHasElementOnTop = YES;
}

- (void)endCardViewReplayButtonClicked {
    if (self.hasPlaybackFailed) {
        [HyBidLogger warningLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Replay ignored: the video failed to play."];
        return;
    }
    self.interruptionHandlerActivated = NO;
    self.adHasBeenReplayed = YES;
    [self invokeDidVASTPlayerReplay];
    [self removeElementsForReplay];
    [self prepareValuesForPlayback];
    [self resetElementsForReplay];
    // viewDidLoad isn't calling a super method, hence it is safe to call it here
    [self viewDidLoad];
    [self setState:PNLiteVASTPlayerState_PLAY];
    [self settingCTAStyle];
}

- (void)resetElementsForReplay {
    //Reset flags to allow re-play
    self.shown = YES;
    self.isMoviePlaybackFinished = NO;
    self.endCardShown = NO;
    self.hasTrackedVideoClick = NO;
    self.hasTrackedClickEvent = NO;
    self.hasTrackedCompanionClick = NO;
    self.hasTrackedCompanionClickEvent = NO;
    [self.trackedEndCards removeAllObjects];
    if (self.currentEndCard.isCustomEndCard) {
        self.ad.hasCustomEndCard = YES;
    }
    HyBidSKAdNetworkViewController.shared.avoidAutoStoreKitPresentationAfterReplay = YES;
    
    [self addObservers];
    [self addingObserverForPlaybackProgress];
    [self.player seekToTime:kCMTimeZero];
    [self onPlaybackProgressTick];
    // Adding last endcard (replay endcard) due to removal after its first presentation
    [self.endCards addObject:self.currentEndCard];
    
    [self.contentInfoViewContainer setHidden:NO];
    [self.view addSubview:self.contentInfoViewContainer];
    
    NSArray *replayVastArray = self.vastCachedArray != nil ? self.vastCachedArray : self.vastArray;
    self.events = [self setTrackingEvents: replayVastArray];
    self.vastEventProcessor = [self createVASTEventProcessor];
    self.ad.shouldReportCustomEndcardImpression = NO;
}

- (void)removeElementsForReplay {
    
    if (self.skipOverlay){
        [self.skipOverlay removeFromSuperview];
        self.skipOverlay = nil;
    }
    
    [self.endCardView invalidateStorekitDelayTimer];
    
    for (id subview in [self.view.subviews copy]) {
        if ([subview isMemberOfClass:[HyBidEndCardView class]]) {
            [subview removeFromSuperview];
        }

        if ([subview isMemberOfClass:[HyBidCloseButton class]]) {
            [subview removeFromSuperview];
        }
    }
    self.endCardView = nil;
    closeButton = nil;

    [self.contentInfoViewContainer removeFromSuperview];
}

#pragma mark - TIMERS -
#pragma mark Load timer

- (void)startLoadTimeoutTimer {
    @synchronized (self) {
        [self stopLoadTimeoutTimer];
        if(self.loadTimeout == 0) {
            self.loadTimeout = PNLiteVASTPlayerDefaultLoadTimeout;
        }
        
        self.loadTimer = [NSTimer scheduledTimerWithTimeInterval:self.loadTimeout
                                                          target:self
                                                        selector:@selector(loadTimeoutFired)
                                                        userInfo:nil
                                                         repeats:NO];
    }
}

- (void)stopLoadTimeoutTimer {
    [self.loadTimer invalidate];
    self.loadTimer = nil;
}

- (void)loadTimeoutFired {
    NSError *error = [NSError errorWithDomain:@"Video load timeout." code:HyBidErrorCodeInternal userInfo:nil];
    [self invokeDidFailLoadingWithError:error errorType:HyBidVASTInLineLevelError errorCode:HyBidVASTErrorCodeMediaFileTimeout];
}

#pragma mark - CALLBACKS -
#pragma mark HyBidVASTEventProcessorDelegate

- (void)eventProcessorDidTrackEventType:(HyBidVASTAdTrackingEventType)event {
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat:@"Event tracked: %ld", (long)event]];
}

#pragma mark - HyBidContentInfoViewDelegate

- (void)contentInfoViewWidthNeedsUpdate:(NSNumber *)width {
    self.contentInfoViewWidthConstraint.constant = [width floatValue];
    [self setConstraintsForPlayerElementsInFullscreen:self.fullScreen];
    [self.view layoutIfNeeded];
}

#pragma mark HyBidInterruptionDelegate

- (void)adHasFocus {
    [self resumeAd];
    self.vastPlayerHasElementOnTop = NO;
}

- (void)adHasNoFocus {
    if(self.currentState == PNLiteVASTPlayerState_PLAY) {
        [self setState:PNLiteVASTPlayerState_PAUSE];
    }
}

- (BOOL)isHostDismissedOrBeingDismissed {
    if (!self.parentViewController) { return NO; }
    UIViewController *root = self;
    for (UIViewController *vc = self; vc; vc = vc.parentViewController) {
        if (vc.isBeingDismissed) { return YES; }
        root = vc;
    }
    return !root.presentingViewController && !root.viewIfLoaded.window;
}

- (void)resumeAd {
    self.resumesOnNextAppearance = NO;
    if (self.currentState == PNLiteVASTPlayerState_PAUSE) {
        [self setState:PNLiteVASTPlayerState_PLAY];
    } else if (self.currentState == PNLiteVASTPlayerState_PLAY && self.player.rate <= 0.0f && self.shown && !self.hasPlaybackFailed && ![self isHostDismissedOrBeingDismissed]) {
        [self.player play];
    }
}

- (void)willEnterForeground {
    if(self.ad.hasCustomEndCard && self.endCardShown && self.currentState == PNLiteVASTPlayerState_READY) {
        [self updateVideoFrameToLastInterruption];
    }
}

- (void)feedbackViewDidDismiss {
    if(self.ad.hasCustomEndCard && self.endCardShown && self.currentState == PNLiteVASTPlayerState_READY) {
        [self updateVideoFrameToLastInterruption];
    }
}

- (void)productViewControllerDidFinish {
    [self.delegate vastPlayerDidCloseOffer:self];
}

- (void)productViewControllerDidShow {
    
    if (self.isAutoStoreKit) {
        HyBidSkAdNetworkModel *skAdNetworkModel = self.ad.isUsingOpenRTB
        ? [self.ad getOpenRTBSkAdNetworkModel]
        : [self.ad getSkAdNetworkModel];
        NSMutableDictionary* productParams = [[skAdNetworkModel getStoreKitParameters] mutableCopy];
        [HyBidStoreKitUtils insertFidelitiesIntoDictionaryIfNeeded:productParams];
        
        if ([skAdNetworkModel.productParameters objectForKey:HyBidSKAdNetworkParameter.click] != [NSNull null] && [[skAdNetworkModel.productParameters objectForKey:HyBidSKAdNetworkParameter.click] boolValue]) {
            [self trackClickForAutoStorekit:HyBidStorekitAutomaticClickVideo];
        }
        
        [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"StoreKit from SDK is presented"]];
        
        [[HyBidVASTEventBeaconsManager shared] reportVASTEventWithType:HyBidReportingEventType.AUTO_STORE_KIT_IMPRESSION ad:self.ad onTopOf:HyBidOnTopOfTypeDISPLAY];
    }
}

- (void)productViewControllerDidFailWithError:(NSError *)error {
    
    if (self.isAutoStoreKit) {
        [[HyBidVASTEventBeaconsManager shared] reportVASTEventWithType:HyBidReportingEventType.AUTO_STORE_KIT_IMPRESSION_ERROR ad:self.ad onTopOf:HyBidOnTopOfTypeDISPLAY errorCode: error.code];
    }
}

- (void)internalWebBrowserDidShow {
    [self updateVideoFrameToLastInterruption];
    self.vastPlayerHasElementOnTop = YES;
}

- (void)feedbackViewWillShow {
    self.vastPlayerHasElementOnTop = YES;
}

#pragma mark PNLiteOrientationManagerDelegate

- (void)orientationManagerDidChangeOrientation {
    [self.view layoutIfNeeded];
}

#pragma mark - HyBidCustomCTAViewDelegate

- (void)customCTADidLoadWithSuccess:(BOOL)success {
    self.isCustomCTAValid = success;
    [self determineFullscreenClickabilityBehaviourForAd:self.ad];
    [self setHiddenBtnOpenOffer: self.isCustomCTAValid];
}

- (void)customCTADidShow {
    [self invokeDidShowCustomCTA];
}

- (void)customCTADidClick {
    [self invokeDidClickCustomCTAOnEndCard:NO];
}

#pragma mark - HyBidSKOverlayDelegate

- (void)skOverlayDidShowOnCreative:(BOOL)isFirstPresentation {
    HyBidSkAdNetworkModel* skAdNetworkModel = [self.ad getSkAdNetworkModel];
    if ([skAdNetworkModel.productParameters objectForKey:HyBidSKAdNetworkParameter.click] != [NSNull null] && [[skAdNetworkModel.productParameters objectForKey:HyBidSKAdNetworkParameter.click] boolValue]) {
        
        NSNumber *adAssetGroupID = self.ad.assetGroupID;
        if(adAssetGroupID.integerValue == VAST_INTERSTITIAL) {
            
            [self trackClickForSKOverlayWithClickType: HyBidSKOverlayAutomaticCLickVideo isFirstPresentation:isFirstPresentation];
        }
    }
}

// The ad asked to close and the close waits for StoreKit, so nothing the user opens on the ad counts as a click.
// The SKOverlay automatic click still counts: the close waits so the overlay shows first and keeps that click.
- (BOOL)isCreativeClickIgnoredWhileCloseIsHeld {
    if (!self.isCloseHeldForSKOverlayPresentation) { return NO; }
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"Ignoring a click: the close waits for the SKOverlay presentation."];
    return YES;
}

- (void)skOverlayPresentationInFlightDidChange:(BOOL)isInFlight {
    self.isSKOverlayPresentationInFlight = isInFlight;
    // Not drawn and inert rather than hidden: a hidden X lets the tap reach the video, which opens the offer
    self.ownCloseButton.inert = isInFlight;
    self.skipOverlay.inert = isInFlight;
    if (!isInFlight && self.isCloseHeldForSKOverlayPresentation) {
        self.isCloseHeldForSKOverlayPresentation = NO;
        [self invokeDidClose];
    }
}

#pragma mark - Watermark

- (void)addMediationWatermarkView {
    if (self.watermarkView) {
        return;
    }

    NSData *pngData = self.ad.mediationWatermarkData;
    if (!pngData || pngData.length == 0) {
        return;
    }

    UIImage *patternImage = [UIImage imageWithData:pngData scale:[UIScreen mainScreen].scale];
    if (!patternImage) {
        return;
    }

    UIColor *patternColor = [UIColor colorWithPatternImage:patternImage];

    UIView *overlay = [[UIView alloc] init];
    overlay.translatesAutoresizingMaskIntoConstraints = NO;
    overlay.backgroundColor = patternColor;
    overlay.userInteractionEnabled = NO;

    [self.view addSubview:overlay];

    [NSLayoutConstraint activateConstraints:@[
        [overlay.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [overlay.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [overlay.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [overlay.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor]
    ]];
    
    self.watermarkView = overlay;
}

@end
