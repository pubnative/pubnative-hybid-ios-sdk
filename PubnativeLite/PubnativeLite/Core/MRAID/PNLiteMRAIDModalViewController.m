// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import "PNLiteMRAIDModalViewController.h"
#import "PNLiteMRAIDUtil.h"
#import "PNLiteMRAIDOrientationProperties.h"

#if __has_include(<HyBid/HyBid-Swift.h>)
    #import <HyBid/HyBid-Swift.h>
#else
    #import "HyBid-Swift.h"
#endif

typedef NS_ENUM(NSUInteger, PNLiteMRAIDOrientationRepresent) {
    PNLiteMRAIDOrientationRepresentNone,
    PNLiteMRAIDOrientationRepresentPending,
    PNLiteMRAIDOrientationRepresentInFlight,
    PNLiteMRAIDOrientationRepresentPresenting
};

@interface PNLiteMRAIDModalViewController () {
    BOOL isStatusBarHidden;
    BOOL hasViewAppeared;
    BOOL hasRotated;
    PNLiteMRAIDOrientationRepresent orientationRepresent;

    PNLiteMRAIDOrientationProperties *orientationProperties;
    UIInterfaceOrientation preferredOrientation;
}

- (NSString *)stringfromUIInterfaceOrientation:(UIInterfaceOrientation)interfaceOrientation;

@end

@implementation PNLiteMRAIDModalViewController

- (id)init {
    return [self initWithOrientationProperties:nil];
}

- (id)initWithOrientationProperties:(PNLiteMRAIDOrientationProperties *)orientationProps {
    self = [super init];
    if (self) {
        self.modalPresentationStyle = UIModalPresentationFullScreen;
        self.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
        if (orientationProps) {
            orientationProperties = orientationProps;
        } else {
            orientationProperties = [[PNLiteMRAIDOrientationProperties alloc] init];
        }
        
        UIInterfaceOrientation currentInterfaceOrientation = [[UIApplication sharedApplication] statusBarOrientation];

        // If the orientation is forced, accomodate it.
        // If it's not fored, then match the current orientation.
        if (orientationProperties.forceOrientation == PNLiteMRAIDForceOrientationPortrait) {
            preferredOrientation = UIInterfaceOrientationPortrait;
        } else  if (orientationProperties.forceOrientation == PNLiteMRAIDForceOrientationLandscape) {
            if (UIInterfaceOrientationIsLandscape(currentInterfaceOrientation)) {
                preferredOrientation = currentInterfaceOrientation;
            } else {
                preferredOrientation = UIInterfaceOrientationLandscapeLeft;
            }
        } else {
            // orientationProperties.forceOrientation == PNLiteMRAIDForceOrientationNone
            preferredOrientation = currentInterfaceOrientation;
        }
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
	// Do any additional setup after loading the view.
}

- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
    // Dispose of any resources that can be recreated.
}

#pragma mark - status bar

// This is to hide the status bar on iOS 6 and lower.
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat:@"%@ %@", [self.class description], NSStringFromSelector(_cmd)]];
    isStatusBarHidden = [[UIApplication sharedApplication] isStatusBarHidden];
    self.view.backgroundColor = self.willShowFeedbackScreen ? [UIColor whiteColor] : [UIColor blackColor];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat:@"%@ %@", [self.class description], NSStringFromSelector(_cmd)]];
    hasViewAppeared = YES;
    if (orientationRepresent == PNLiteMRAIDOrientationRepresentPending) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self runOrientationRepresent]; });
        return;
    }
    
    if (hasRotated) {
        [self.delegate mraidModalViewControllerDidRotate:self];
        hasRotated = NO;
    }
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.isBeingDismissed && !self.isRepresentingForOrientation) {
        [self.delegate mraidModalViewControllerDidDismiss:self];
    }
}

// This is to hide the status bar on iOS 7.
- (BOOL)prefersStatusBarHidden {
    return YES;
}

#pragma mark - rotation/orientation

- (BOOL)shouldAutorotate {
    NSArray *supportedOrientationsInPlist = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"UISupportedInterfaceOrientations"];
    
    BOOL isPortraitSupported = [supportedOrientationsInPlist containsObject:@"UIInterfaceOrientationPortrait"];
    BOOL isPortraitUpsideDownSupported = [supportedOrientationsInPlist containsObject:@"UIInterfaceOrientationPortraitUpsideDown"];
    BOOL isLandscapeLeftSupported = [supportedOrientationsInPlist containsObject:@"UIInterfaceOrientationLandscapeLeft"];
    BOOL isLandscapeRightSupported = [supportedOrientationsInPlist containsObject:@"UIInterfaceOrientationLandscapeRight"];
    
    UIInterfaceOrientation currentInterfaceOrientation = [[UIApplication sharedApplication] statusBarOrientation];

    BOOL retval = NO;

    if (orientationProperties.forceOrientation == PNLiteMRAIDForceOrientationPortrait) {
        retval = (isPortraitSupported && isPortraitUpsideDownSupported);
    } else if (orientationProperties.forceOrientation == PNLiteMRAIDForceOrientationLandscape) {
        retval = (isLandscapeLeftSupported && isLandscapeRightSupported);
    } else {
        // orientationProperties.forceOrientation == PNLiteMRAIDForceOrientationNone
        if (orientationProperties.allowOrientationChange) {
            retval = YES;
        } else {
            if (UIInterfaceOrientationIsPortrait(currentInterfaceOrientation)) {
                retval = (isPortraitSupported && isPortraitUpsideDownSupported);
            } else {
                // currentInterfaceOrientation is landscape
                return (isLandscapeLeftSupported && isLandscapeRightSupported);
            }
        }
    }
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"%@ %@ %@", [self.class description], NSStringFromSelector(_cmd), (retval ? @"YES" : @"NO")]];
    return retval;
}

- (UIInterfaceOrientation)preferredInterfaceOrientationForPresentation {
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"%@ %@ %@",
                                                                                                                 [self.class description],
                                                                                                                 NSStringFromSelector(_cmd),
                                                                                                                 [self stringfromUIInterfaceOrientation:preferredOrientation]
                                                                                                                 ]];
    return preferredOrientation;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class])  fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"%@ %@", [self.class description], NSStringFromSelector(_cmd)]];
    if (orientationProperties.forceOrientation == PNLiteMRAIDForceOrientationPortrait) {
        return UIInterfaceOrientationMaskPortrait | UIInterfaceOrientationMaskPortraitUpsideDown;
    }
    
    if (orientationProperties.forceOrientation == PNLiteMRAIDForceOrientationLandscape) {
        return UIInterfaceOrientationMaskLandscape;
    }
    
    // orientationProperties.forceOrientation == PNLiteMRAIDForceOrientationNone
    
    if (!orientationProperties.allowOrientationChange) {
        if (UIInterfaceOrientationIsPortrait(preferredOrientation)) {
            return UIInterfaceOrientationMaskPortrait | UIInterfaceOrientationMaskPortraitUpsideDown;
        } else {
            return UIInterfaceOrientationMaskLandscape;
        }
    }
    
    return UIInterfaceOrientationMaskAll;
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
    
    UIInterfaceOrientation toInterfaceOrientation = [[UIApplication sharedApplication] statusBarOrientation];
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat:@"%@ %@ to %@", [self.class description], NSStringFromSelector(_cmd), [self stringfromUIInterfaceOrientation:toInterfaceOrientation]]];
    
    // willRotateToInterfaceOrientation code goes here
   
    [coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        // willAnimateRotationToInterfaceOrientation code goes here
        [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
        
    } completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        // didRotateFromInterfaceOrientation goes here
        if (self->hasViewAppeared) {
            [self.delegate mraidModalViewControllerDidRotate:self];
            self->hasRotated = NO;
        }
    }];
    
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
}

- (void)forceToOrientation:(PNLiteMRAIDOrientationProperties *)orientationProps; {
    NSString *orientationString;
    switch (orientationProps.forceOrientation) {
        case PNLiteMRAIDForceOrientationPortrait:
            orientationString = @"portrait";
            break;
        case PNLiteMRAIDForceOrientationLandscape:
            orientationString = @"landscape";
            break;
        case PNLiteMRAIDForceOrientationNone:
            orientationString = @"none";
            break;
        default:
            orientationString = @"wtf!";
            break;
    }
    
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat: @"%@ %@ %@ %@",
                                                                                                                 [self.class description],
                                                                                                                 NSStringFromSelector(_cmd),
                                                                                                                 (orientationProperties.allowOrientationChange ? @"YES" : @"NO"),
                                                                                                                 orientationString]
     ];
    
    orientationProperties = orientationProps;
    UIInterfaceOrientation currentInterfaceOrientation = [[UIApplication sharedApplication] statusBarOrientation];
    
    if (orientationProperties.forceOrientation == PNLiteMRAIDForceOrientationPortrait) {
        if (UIInterfaceOrientationIsPortrait(currentInterfaceOrientation)) {
            // this will accomodate both portrait and portrait upside down
            preferredOrientation = currentInterfaceOrientation;
        } else {
            preferredOrientation = UIInterfaceOrientationPortrait;
        }
    } else if (orientationProperties.forceOrientation == PNLiteMRAIDForceOrientationLandscape) {
        if (UIInterfaceOrientationIsLandscape(currentInterfaceOrientation)) {
            // this will accomodate both landscape left and landscape right
            preferredOrientation = currentInterfaceOrientation;
        } else {
            preferredOrientation = UIInterfaceOrientationLandscapeLeft;
        }
    } else {
        // orientationProperties.forceOrientation == PNLiteMRAIDForceOrientationNone
        if (orientationProperties.allowOrientationChange) {
            UIDeviceOrientation currentDeviceOrientation = [[UIDevice currentDevice] orientation];
            // NB: UIInterfaceOrientationLandscapeLeft = UIDeviceOrientationLandscapeRight
            // and UIInterfaceOrientationLandscapeLeft = UIDeviceOrientationLandscapeLeft !
            if (currentDeviceOrientation == UIDeviceOrientationPortrait) {
                preferredOrientation = UIInterfaceOrientationPortrait;
            } else if (currentDeviceOrientation == UIDeviceOrientationPortraitUpsideDown) {
                preferredOrientation = UIInterfaceOrientationPortraitUpsideDown;
            } else if (currentDeviceOrientation == UIDeviceOrientationLandscapeRight) {
                preferredOrientation = UIInterfaceOrientationLandscapeLeft;
            } else if (currentDeviceOrientation == UIDeviceOrientationLandscapeLeft) {
                preferredOrientation = UIInterfaceOrientationLandscapeRight;
            }
            
            // Make sure that the preferredOrientation is supported by the app. If not, then change it.
            
            NSString *preferredOrientationString;
            if (preferredOrientation == UIInterfaceOrientationPortrait) {
                preferredOrientationString = @"UIInterfaceOrientationPortrait";
            } else if (preferredOrientation == UIInterfaceOrientationPortraitUpsideDown) {
                preferredOrientationString = @"UIInterfaceOrientationPortraitUpsideDown";
            } else if (preferredOrientation == UIInterfaceOrientationLandscapeLeft) {
                preferredOrientationString = @"UIInterfaceOrientationLandscapeLeft";
            } else if (preferredOrientation == UIInterfaceOrientationLandscapeRight) {
                preferredOrientationString = @"UIInterfaceOrientationLandscapeRight";
            }
            NSArray *supportedOrientationsInPlist = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"UISupportedInterfaceOrientations"];
            BOOL isSupported = preferredOrientationString && [supportedOrientationsInPlist containsObject:preferredOrientationString];
            if (!isSupported) {
                // use the first supported orientation in the plist
                preferredOrientationString = supportedOrientationsInPlist[0];
                if ([preferredOrientationString isEqualToString:@"UIInterfaceOrientationPortrait"]) {
                    preferredOrientation = UIInterfaceOrientationPortrait;
                } else if ([preferredOrientationString isEqualToString:@"UIInterfaceOrientationPortraitUpsideDown"]) {
                    preferredOrientation = UIInterfaceOrientationPortraitUpsideDown;
                } else if ([preferredOrientationString isEqualToString:@"UIInterfaceOrientationLandscapeLeft"]) {
                    preferredOrientation = UIInterfaceOrientationLandscapeLeft;
                } else if ([preferredOrientationString isEqualToString:@"UIInterfaceOrientationLandscapeRight"]) {
                    preferredOrientation = UIInterfaceOrientationLandscapeRight;
                }
            }
        } else {
            // orientationProperties.allowOrientationChange == NO
            preferredOrientation = currentInterfaceOrientation;
        }
    }
    
    [HyBidLogger debugLogFromClass:NSStringFromClass([self class])  fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat:@"requesting from %@ to %@",
                                                                                                                  [self stringfromUIInterfaceOrientation:currentInterfaceOrientation],
                                                                                                                  [self stringfromUIInterfaceOrientation:preferredOrientation]]
    ];
    
    if ((orientationProperties.forceOrientation == PNLiteMRAIDForceOrientationPortrait && UIInterfaceOrientationIsPortrait(currentInterfaceOrientation)) ||
        (orientationProperties.forceOrientation == PNLiteMRAIDForceOrientationLandscape && UIInterfaceOrientationIsLandscape(currentInterfaceOrientation)) ||
        (orientationProperties.forceOrientation == PNLiteMRAIDForceOrientationNone && (preferredOrientation == currentInterfaceOrientation)))
    {
        return;
    }
    
    [self requestOrientationRepresent];
    hasRotated = YES;
}

- (BOOL)isRepresentingForOrientation {
    return orientationRepresent == PNLiteMRAIDOrientationRepresentInFlight || orientationRepresent == PNLiteMRAIDOrientationRepresentPresenting;
}

- (BOOL)isPresentingForOrientation {
    return orientationRepresent == PNLiteMRAIDOrientationRepresentPresenting;
}

- (void)requestOrientationRepresent {
    if (orientationRepresent != PNLiteMRAIDOrientationRepresentNone) {
        return;
    }
    orientationRepresent = PNLiteMRAIDOrientationRepresentPending;
    dispatch_async(dispatch_get_main_queue(), ^{ [self runOrientationRepresent]; });
}

- (void)runOrientationRepresent {
    if (orientationRepresent != PNLiteMRAIDOrientationRepresentPending || self.isBeingPresented) {
        return;
    }
    UIViewController *presentingVC = self.presentingViewController;
    if (!presentingVC || !self.delegate || self.presentedViewController || self.isBeingDismissed) {
        orientationRepresent = PNLiteMRAIDOrientationRepresentNone;
        return;
    }
    orientationRepresent = PNLiteMRAIDOrientationRepresentInFlight;
    [self dismissViewControllerAnimated:NO completion:^{
        [self representFromViewController:presentingVC];
    }];
}

- (void)representFromViewController:(UIViewController *)presentingVC {
    if (!self.delegate || self.presentingViewController) {
        [self endOrientationRepresent];
        return;
    }
    if (!presentingVC.viewIfLoaded.window || presentingVC.presentedViewController) {
        [self endOrientationRepresent];
        [self.delegate mraidModalViewControllerDidDismiss:self];
        return;
    }
    orientationRepresent = PNLiteMRAIDOrientationRepresentPresenting;
    [presentingVC presentViewController:self animated:NO completion:^{
        [self endOrientationRepresent];
    }];
    if (!self.presentingViewController) {
        [self endOrientationRepresent];
        [self.delegate mraidModalViewControllerDidDismiss:self];
    }
}

- (void)endOrientationRepresent {
    orientationRepresent = PNLiteMRAIDOrientationRepresentNone;
    void (^after)(void) = self.afterOrientationRepresent;
    self.afterOrientationRepresent = nil;
    if (after) { after(); }
}

- (NSString *)stringfromUIInterfaceOrientation:(UIInterfaceOrientation)interfaceOrientation {
    switch (interfaceOrientation) {
        case UIInterfaceOrientationPortrait:
            return @"portrait";
        case UIInterfaceOrientationPortraitUpsideDown:
            return @"portrait upside down";
        case UIInterfaceOrientationLandscapeLeft:
            return @"landscape left";
        case UIInterfaceOrientationLandscapeRight:
            return @"landscape right";
        default:
            return @"unknown";
    }
}

@end
