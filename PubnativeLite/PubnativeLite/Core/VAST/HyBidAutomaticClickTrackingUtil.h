//
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import <Foundation/Foundation.h>
#import "HyBidVASTEventProcessor.h"

@class HyBidAd;

typedef NS_ENUM(NSInteger, HyBidClickThroughType) {
    HyBidClickThroughTypeVideo,
    HyBidClickThroughTypeCompanion,
};

@interface HyBidClickThrough : NSObject

@property (nonatomic, copy, readonly) NSString *declaredURL;
@property (nonatomic, assign, readonly) HyBidClickThroughType type;

+ (instancetype)clickThroughWithDeclaredURL:(NSString *)declaredURL type:(HyBidClickThroughType)type;
- (void)reportOpened:(BOOL)opened;

@end

@interface HyBidAutomaticClickTrackingUtil : NSObject

+ (BOOL)isAutoClickSuppressedForAd:(HyBidAd *)ad;

+ (BOOL)sendClickTrackingURLs:(NSArray<NSString *> *)urls
                withProcessor:(HyBidVASTEventProcessor *)eventProcessor
                  alreadySent:(BOOL)alreadySent;

+ (BOOL)sendCompanionClickTrackingURLs:(NSArray<NSString *> *)urls
                         withProcessor:(HyBidVASTEventProcessor *)eventProcessor
                           alreadySent:(BOOL)alreadySent;

+ (BOOL)trackClickEventWithProcessor:(HyBidVASTEventProcessor *)eventProcessor
                      alreadyTracked:(BOOL)alreadyTracked;

@end
