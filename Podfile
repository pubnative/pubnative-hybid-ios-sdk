source 'https://cdn.cocoapods.org/'
source 'https://github.com/vervegroup/specs-private.git'

workspace 'HyBid.xcworkspace'
project 'PubnativeLite/HyBid.xcodeproj'

# Uncomment the next line to define a global platform for your project
platform :ios, '12.0'

use_frameworks!

target 'HyBidDemo' do
  # GoogleMobileAds 13 requires iOS 13
  platform :ios, '13.0'
  # Pods for HyBidDemo
  pod 'FLEX', :configurations => ['Debug']
  pod 'Firebase/Performance', '8.13.0'
  pod 'Firebase/Crashlytics', '8.13.0'
  pod 'Google-Mobile-Ads-SDK', '~> 13.0'
  pod 'AppLovinSDK', '>= 13.4.0'
  pod 'IronSourceSDK','~> 9.0.0.0'
  pod 'ChartboostSDK'
end

target 'HyBidTests' do
  pod 'OCMockito', '6.0.0'
end
