//
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import "HyBidVASTEventProcessor.h"

// Sent exactly like ClickTracking (same request, same de-duplication); only the Tracker report label differs
@interface HyBidVASTEventProcessor (CompanionClickTracking)

- (void)sendCompanionClickTrackingURLs:(NSArray<NSString *> *)urls;

@end
