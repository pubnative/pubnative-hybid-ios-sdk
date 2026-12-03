// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import "PNLiteDemoBaseViewController.h"
#import "PNLiteRequestInspector.h"
#if DEBUG
#import <FLEX/FLEX.h>
#endif

// Internal HyBid helpers, declared here so the demo builds the StoreKit parameters exactly like an ad click.
@interface HyBidStoreKitUtils : NSObject
+ (NSMutableDictionary *)insertFidelitiesIntoDictionaryIfNeeded:(NSMutableDictionary *)dictionary;
+ (NSDictionary *)cleanUpProductParams:(NSDictionary *)productParams;
@end

@interface PNLiteDemoBaseViewController ()

@property (nonatomic, strong) UIButton *showStoreProductButton;
@property (nonatomic, strong) HyBidAd *storeProductAd;
@property (nonatomic, copy) NSString *storeProductAdFormat;

@end

@implementation PNLiteDemoBaseViewController

- (void)viewDidLoad {
    [super viewDidLoad];

    UIBarButtonItem *flexButton =[[UIBarButtonItem alloc] initWithImage:[UIImage imageNamed:@"gearIcon.png"] style:UIBarButtonItemStylePlain target:self action:@selector(toggleFLEX)];
    [self.navigationItem setRightBarButtonItem:flexButton];
}

- (void)toggleFLEX {
#if DEBUG
    [[FLEXManager sharedManager] toggleExplorer];
#endif
}

- (void)requestAd {
    
}

- (void)clearDebugTools {
    [[HyBid reportingManager] clearAllReports];
    [PNLiteRequestInspector sharedInstance].lastInspectedRequest = nil;
}

- (void)clearTextFrom:(UITextView *)textView {
    textView.text = nil;
}

- (void)showAlertControllerWithMessage:(NSString *)message {
    UIAlertController *alertController = [UIAlertController
                                          alertControllerWithTitle:@"I have a bad feeling about this... 🙄"
                                          message:message
                                          preferredStyle:UIAlertControllerStyleAlert];
    
    UIAlertAction * dismissAction = [UIAlertAction actionWithTitle:@"Dismiss" style:UIAlertActionStyleCancel handler:nil];
    UIAlertAction *retryAction = [UIAlertAction actionWithTitle:@"Retry" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        [self requestAd];
    }];
    [alertController addAction:dismissAction];
    [alertController addAction:retryAction];
    [self presentViewController:alertController animated:YES completion:nil];
}

- (void)reportEvent:(NSString *)eventType adFormat:(NSString *)adFormat properties:(NSDictionary<NSString *,NSString *> *)properties {
    if ([HyBidSDKConfig sharedConfig].reporting) {
        HyBidReportingEvent* reportingEvent = [[HyBidReportingEvent alloc]initWith:eventType adFormat:adFormat properties:properties];
        [[HyBid reportingManager]reportEventFor:reportingEvent];
    }
}

#pragma mark - Show Store Product

- (void)addShowStoreProductButtonBelowView:(UIView *)view {
    UIButton *button = [self makeShowStoreProductButton];
    [button.topAnchor constraintEqualToAnchor:view.bottomAnchor constant:8].active = YES;
    [self pinShowStoreProductButton:button toView:view];
}

- (void)addShowStoreProductButtonAboveView:(UIView *)view {
    UIButton *button = [self makeShowStoreProductButton];
    [button.bottomAnchor constraintEqualToAnchor:view.topAnchor constant:-8].active = YES;
    [self pinShowStoreProductButton:button toView:view];
}

- (UIButton *)makeShowStoreProductButton {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:@"Show Store Product" forState:UIControlStateNormal];
    button.accessibilityIdentifier = @"showStoreProductButton";
    button.translatesAutoresizingMaskIntoConstraints = NO;
    button.enabled = self.storeProductAd != nil;
    [button addTarget:self action:@selector(showStoreProductButtonTouchUpInside) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:button];
    self.showStoreProductButton = button;
    return button;
}

- (void)pinShowStoreProductButton:(UIButton *)button toView:(UIView *)view {
    [button.leadingAnchor constraintEqualToAnchor:view.leadingAnchor].active = YES;
    [button.trailingAnchor constraintEqualToAnchor:view.trailingAnchor].active = YES;
    [button.heightAnchor constraintEqualToConstant:30].active = YES;
}

- (void)setStoreProductAd:(HyBidAd *)ad adFormat:(NSString *)adFormat {
    self.storeProductAd = ad;
    self.storeProductAdFormat = adFormat;
    self.showStoreProductButton.enabled = ad != nil;
}

// Same steps as a VAST ad click: SKAN parameters with fidelities, cleaned up, then HyBid loads the page (via AAK when the ad has a token).
- (void)showStoreProductButtonTouchUpInside {
    HyBidAd *ad = self.storeProductAd;
    HyBidSkAdNetworkModel *skAdNetworkModel = ad.isUsingOpenRTB ? [ad getOpenRTBSkAdNetworkModel] : [ad getSkAdNetworkModel];
    NSMutableDictionary *productParams = [[skAdNetworkModel getStoreKitParameters] mutableCopy];
    [HyBidStoreKitUtils insertFidelitiesIntoDictionaryIfNeeded:productParams];
    if (productParams.count == 0) {
        UIAlertController *alertController = [UIAlertController alertControllerWithTitle:@"No App Store product"
                                                                                 message:@"The loaded ad has no valid SKAdNetwork parameters."
                                                                          preferredStyle:UIAlertControllerStyleAlert];
        [alertController addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:alertController animated:YES completion:nil];
        return;
    }
    [HyBidSKAdNetworkViewController.shared presentStoreKitViewWithProductParameters:[HyBidStoreKitUtils cleanUpProductParams:productParams]
                                                                           adFormat:self.storeProductAdFormat
                                                                 isAutoStoreKitView:NO
                                                                                 ad:ad
                                                                 rootViewController:self];
}

@end
