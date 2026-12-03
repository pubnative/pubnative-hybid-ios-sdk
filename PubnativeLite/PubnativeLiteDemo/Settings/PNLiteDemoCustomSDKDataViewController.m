// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import "PNLiteDemoCustomSDKDataViewController.h"
#import <HyBid/HyBid.h>

static NSString * const kHyBidDemoMediationAdUnitID = @"demo_mediation_ad_unit_id";

@interface PNLiteDemoCustomSDKDataViewController ()

@end

@implementation PNLiteDemoCustomSDKDataViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = @"Custom SDK Data";
    NSString* customSDKData = [HyBid getCustomRequestSignalData: @"m"];
    NSString* encodedCustomSDKData = [HyBid getEncodedCustomRequestSignalData: @"m"];
    NSString* minimizedCustomSDKData = [HyBid getMinimizedCustomRequestSignalData];
    NSString* encodedMinimizedCustomSDKData = [HyBid getEncodedMinimizedCustomRequestSignalData];
    NSString* customSDKDataWithMediationAdUnitID = [HyBid getCustomRequestSignalData: @"m" mediationAdUnitID: kHyBidDemoMediationAdUnitID];
    NSString* sdkVersionInfo = [HyBid getSDKVersionInfo];

    self.customSDKDataTextView.text = [NSString stringWithFormat:@"SDK Version Info:\n%@\n\nCustom Request Signal Data:\n%@\n\nEncoded Custom Request Signal Data:\n%@\n\nMinimized Custom Request Signal Data:\n%@\n\nEncoded Minimized Custom Request Signal Data:\n%@\n\nCustom Request Signal Data (with Mediation Ad Unit ID):\n%@", sdkVersionInfo, customSDKData, encodedCustomSDKData, minimizedCustomSDKData, encodedMinimizedCustomSDKData, customSDKDataWithMediationAdUnitID];
}

@end
