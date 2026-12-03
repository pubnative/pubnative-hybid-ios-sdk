//
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import "HyBidRewardedPresenter.h"

@protocol HyBidRewardedPresenterInternalDelegate <HyBidRewardedPresenterDelegate>

- (void)rewardedPresenterDidDismissWithoutReward:(HyBidRewardedPresenter *)rewardedPresenter;

@end
