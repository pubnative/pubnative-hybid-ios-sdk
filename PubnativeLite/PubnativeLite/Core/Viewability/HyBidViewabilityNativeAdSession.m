// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import "HyBidViewabilityNativeAdSession.h"
#import "HyBid.h"
#import "HyBidViewabilityManager.h"

#if __has_include(<HyBid/HyBid-Swift.h>)
    #import <UIKit/UIKit.h>
    #import <HyBid/HyBid-Swift.h>
#else
    #import <UIKit/UIKit.h>
    #import "HyBid-Swift.h"
#endif

#if __has_include(<OMSDK_Pubnativenet/OMIDImports.h>)
    #import <OMSDK_Pubnativenet/OMIDImports.h>
#endif

#if __has_include(<OMSDK_Smaato/OMIDImports.h>)
    #import <OMSDK_Smaato/OMIDImports.h>
#endif

@implementation HyBidViewabilityNativeAdSession

+ (instancetype)sharedInstance {
    static HyBidViewabilityNativeAdSession *sharedInstance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sharedInstance = [[HyBidViewabilityNativeAdSession alloc] init];
    });
    return sharedInstance;
}

- (HyBidOMIDAdSessionWrapper *)createOMIDAdSessionforNative:(UIView *)view withScript:(NSMutableArray *)scripts {
    if (![HyBidViewabilityManager sharedInstance].isViewabilityMeasurementActivated) return nil;

    if (scripts.count == 0) {
        [HyBidLogger debugLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"No verification scripts, native ad session not created."];
        return nil;
    }

    NSError *contextError;
    id partner = [HyBidViewabilityManager sharedInstance].partner;
    
    if (!partner) {
        [HyBidLogger errorLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:@"OMID Partner is nil, cannot create ad session."];
        return nil;
    }

    id context = nil;

    if ([HyBid getIntegrationType] == SDKIntegrationTypeHyBid) {
        #if __has_include(<OMSDK_Pubnativenet/OMIDImports.h>)
        context = [[OMIDPubnativenetAdSessionContext alloc] initWithPartner:partner
                                                                     script:[[HyBidViewabilityManager sharedInstance] getOMIDJS]
                                                                  resources:scripts
                                                                 contentUrl:nil
                                                  customReferenceIdentifier:nil
                                                                      error:&contextError];
        #endif
    } else if ([HyBid getIntegrationType] == SDKIntegrationTypeSmaato) {
        #if __has_include(<OMSDK_Smaato/OMIDImports.h>)
        context = [[OMIDSmaatoAdSessionContext alloc] initWithPartner:partner
                                                               script:[[HyBidViewabilityManager sharedInstance] getOMIDJS]
                                                            resources:scripts
                                                           contentUrl:nil
                                            customReferenceIdentifier:nil
                                                                error:&contextError];
        #endif
    }

    if (!context) {
        [HyBidLogger errorLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat:@"Failed to create native ad session context: %@", contextError.localizedDescription]];
        return nil;
    }

    id config = [[HyBidViewabilityManager sharedInstance] getNativeDisplayAdSessionConfiguration];
    if (!config) return nil;

    NSError *sessionError;
    id omidAdSession = nil;

    if ([HyBid getIntegrationType] == SDKIntegrationTypeHyBid) {
        #if __has_include(<OMSDK_Pubnativenet/OMIDImports.h>)
        omidAdSession = [[OMIDPubnativenetAdSession alloc] initWithConfiguration:config
                                                               adSessionContext:context
                                                                          error:&sessionError];
        #endif
    } else if ([HyBid getIntegrationType] == SDKIntegrationTypeSmaato) {
        #if __has_include(<OMSDK_Smaato/OMIDImports.h>)
        omidAdSession = [[OMIDSmaatoAdSession alloc] initWithConfiguration:config
                                                           adSessionContext:context
                                                                      error:&sessionError];
        #endif
    }

    if (!omidAdSession) {
        [HyBidLogger errorLogFromClass:NSStringFromClass([self class]) fromMethod:NSStringFromSelector(_cmd) withMessage:[NSString stringWithFormat:@"Failed to create native ad session: %@", sessionError.localizedDescription]];
        return nil;
    }

    [omidAdSession setMainAdView:view];
    [[HyBidViewabilityManager sharedInstance] reportEvent:HyBidReportingEventType.AD_SESSION_INITIALIZED];

    return [[HyBidOMIDAdSessionWrapper alloc] initWithAdSession:omidAdSession];
}

- (void)updateMainAdView:(UIView *)view forOMIDAdSession:(HyBidOMIDAdSessionWrapper *)omidAdSessionWrapper {
    id omidAdSession = omidAdSessionWrapper.adSession;
    if (!omidAdSession || !view || [omidAdSession mainAdView] == view) return;

    [omidAdSession setMainAdView:view];
}

@end
