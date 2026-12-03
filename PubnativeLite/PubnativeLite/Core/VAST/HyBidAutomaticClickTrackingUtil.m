//
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import "HyBidAutomaticClickTrackingUtil.h"
#import "HyBidVASTEventProcessor+Internal.h"
#import "HyBidAd.h"
#import "PNLiteData.h"

#if __has_include(<HyBid/HyBid-Swift.h>)
    #import <HyBid/HyBid-Swift.h>
#else
    #import "HyBid-Swift.h"
#endif

@implementation HyBidClickThrough

+ (instancetype)clickThroughWithDeclaredURL:(NSString *)declaredURL type:(HyBidClickThroughType)type {
    HyBidClickThrough *clickThrough = [[HyBidClickThrough alloc] init];
    clickThrough->_declaredURL = [declaredURL copy];
    clickThrough->_type = type;
    return clickThrough;
}

- (void)reportOpened:(BOOL)opened {
    if (![HyBidSDKConfig sharedConfig].reporting || self.declaredURL.length == 0) { return; }
    NSString *trackerType = self.type == HyBidClickThroughTypeCompanion ? HyBidReportingVASTTrackerType.COMPANION_CLICK_THROUGH : @"ClickThrough";
    NSString *result = [NSString stringWithFormat:@"%@ - %@", trackerType, opened ? @"opened" : @"failed"];
    NSDictionary *properties = @{@"type": result, @"data": @{PNLiteData.url: self.declaredURL}};
    [[HyBid reportingManager] reportVASTTrackerFor:[[HyBidReportingVASTTracker alloc] initWith:trackerType properties:properties]];
}

@end

@implementation HyBidAutomaticClickTrackingUtil

+ (BOOL)isAutoClickSuppressedForAd:(HyBidAd *)ad {
    id suppressAutoClick = ad.suppressAutoClick;
    return [suppressAutoClick respondsToSelector:@selector(boolValue)] && [suppressAutoClick boolValue];
}

+ (BOOL)sendClickTrackingURLs:(NSArray<NSString *> *)urls
                withProcessor:(HyBidVASTEventProcessor *)eventProcessor
                  alreadySent:(BOOL)alreadySent {
    NSArray<NSString *> *validURLs = [self validURLs:urls withProcessor:eventProcessor alreadySent:alreadySent];
    if (!validURLs) {
        return NO;
    }
    [eventProcessor sendVASTUrls:validURLs withType:HyBidVASTClickTrackingURL];
    return YES;
}

+ (BOOL)sendCompanionClickTrackingURLs:(NSArray<NSString *> *)urls
                         withProcessor:(HyBidVASTEventProcessor *)eventProcessor
                           alreadySent:(BOOL)alreadySent {
    NSArray<NSString *> *validURLs = [self validURLs:urls withProcessor:eventProcessor alreadySent:alreadySent];
    if (!validURLs) {
        return NO;
    }
    [eventProcessor sendCompanionClickTrackingURLs:validURLs];
    return YES;
}

// nil when nothing should be sent
+ (NSArray<NSString *> *)validURLs:(NSArray<NSString *> *)urls
                     withProcessor:(HyBidVASTEventProcessor *)eventProcessor
                       alreadySent:(BOOL)alreadySent {
    if (alreadySent || !eventProcessor || ![urls isKindOfClass:[NSArray class]]) {
        return nil;
    }

    NSArray<NSString *> *validURLs = [urls filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id url, NSDictionary *bindings) {
        return [url isKindOfClass:[NSString class]] && [(NSString *)url length] > 0;
    }]];
    return validURLs.count > 0 ? validURLs : nil;
}

+ (BOOL)trackClickEventWithProcessor:(HyBidVASTEventProcessor *)eventProcessor
                      alreadyTracked:(BOOL)alreadyTracked {
    if (alreadyTracked || !eventProcessor) {
        return NO;
    }
    [eventProcessor trackEventWithType:HyBidVASTAdTrackingEventType_click];
    return YES;
}

@end
