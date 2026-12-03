// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import <Foundation/Foundation.h>
#import "HyBidVASTModel.h"
#import "HyBidError.h"
#import "HyBidVASTEventProcessor.h"

typedef enum : NSInteger {
    HyBidVASTParserError_None,
    HyBidVASTParserError_XMLParse,
    HyBidVASTParserError_SchemaValidation,
    HyBidVASTParserError_TooManyWrappers,
    HyBidVASTParserError_NoCompatibleMediaFile,
    HyBidVASTParserError_NoInternetConnection,
    HyBidVASTParserError_MovieTooShort,
    HyBidVASTParserError_BothAdAndErrorPresentInRootResponse,
    HyBidVASTParserError_NoAdResponse,
    HyBidVASTParserError_WrapperRequestFailed,
    HyBidVASTParserError_WrapperTimeout
} HyBidVASTParserErrorType;

@interface HyBidVASTParserError: NSError

@property (nonatomic, strong) HyBidVASTErrorTagURLs errorTagURLs;
@property (nonatomic, assign) HyBidVASTParserErrorType parserErrorType;
@property (nonatomic, readonly) HyBidVASTErrorCode vastErrorCode;

+ (instancetype)initWithError:(NSError *)error errorTagURLs:(HyBidVASTErrorTagURLs)errorTagURLs;
+ (instancetype)initWithParserErrorType:(HyBidVASTParserErrorType)parserErrorType;
+ (instancetype)initWithParserErrorType:(HyBidVASTParserErrorType)parserErrorType
                         errorTagURLs:(HyBidVASTErrorTagURLs)errorTagURLs;
@end
