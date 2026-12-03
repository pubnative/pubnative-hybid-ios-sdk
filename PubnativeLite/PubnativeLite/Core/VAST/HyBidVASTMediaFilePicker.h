// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import <Foundation/Foundation.h>
#import "HyBidVASTMediaFile.h"

@interface HyBidVASTMediaFilePicker : NSObject

+ (HyBidVASTMediaFile *)pick:(NSArray *)mediaFiles;

/**
 Whether any of the media files has a URL and a type this player can play. Unlike pick:, it does not depend on the network.
 */
+ (BOOL)hasCompatibleMediaFile:(NSArray *)mediaFiles;

@end
