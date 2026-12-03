// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import <Foundation/Foundation.h>
#import "HyBidVASTModel.h"
#import "HyBidVASTParserError.h"

@class HyBidVASTAd;
typedef void (^HyBidVastParserCompletionBlock)(HyBidVASTModel*, HyBidVASTParserError*);

/**
 The load failed because a failed Wrapper left a Pod in the chain without an Ad to play. It carries the Error URLs of
 every failed Wrapper in the chain, each with its own code already in place.
 */
@interface HyBidVASTPodWithoutAdError : HyBidVASTParserError
@end

@interface HyBidVASTParser : NSObject

@property (nonatomic, strong) NSMutableArray *vastArray;
// All the requests of one parse together, counted from the parse call. A player sets it below its own load timeout.
@property (nonatomic, assign) NSTimeInterval loadTimeout;
// One request, never more than what is left of loadTimeout.
@property (nonatomic, assign) NSTimeInterval fetchTimeout;

// VAST documents load through the SDK's own NSURLSession, so a hanging target never holds a connection that the app's
// NSURLSession.sharedSession needs. Setting the configuration replaces that session.
@property (class, nonatomic, copy) NSURLSessionConfiguration *sessionConfiguration;

- (void)parseWithUrl:(NSURL *)url completion:(HyBidVastParserCompletionBlock)block;

- (void)parseWithData:(NSData *)vastData completion:(HyBidVastParserCompletionBlock)block;

+ (NSData *)removingVastFirstLineParamsFrom:(NSString *)vastDataString;

@end
