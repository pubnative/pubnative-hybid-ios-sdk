//
// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//
//

#import <XCTest/XCTest.h>
#import "HyBidVASTParser.h"
#import "HyBidVASTIconUtils.h"

@interface HyBidVASTIconsTests : XCTestCase

@property (nonatomic, strong) HyBidVASTParser *parser;

@end

@implementation HyBidVASTIconsTests

- (void)setUp {
    self.parser = [[HyBidVASTParser alloc] init];
}

- (void)tearDown {
    self.parser = nil;
}

- (void)test_icons_value {
    XCTestExpectation *expectation = [self expectationWithDescription:@"Waiting for request completion."];
    
    NSData *vastData = [[self readFromTxtFileNamed:@"vast_4_20_example"] dataUsingEncoding:NSUTF8StringEncoding];
    
    [self.parser parseWithData:vastData completion:^(HyBidVASTModel *vastModel, HyBidVASTParserError *vastError) {
        XCTAssertNotNil(vastModel);
        
        HyBidVASTAd *firstAd = [vastModel ads][0];
        HyBidVASTAd *secondAd = [vastModel ads][1];
        
        NSArray<HyBidVASTCreative *> *firstAdCreatives = [[firstAd inLine] creatives];
        NSArray<HyBidVASTCreative *> *secondAdCreatives = [[secondAd inLine] creatives];
        
        HyBidVASTCreative *firstAdSecondCreative = firstAdCreatives[1];
        
        HyBidVASTCreative *secondAdFirstCreative = secondAdCreatives[0];
        
        NSArray<HyBidVASTIcon *> *icons = [[firstAdSecondCreative linear] icons];
        HyBidVASTIcon *icon = icons.firstObject;
        
        NSArray<HyBidVASTIcon *> *iconsFromSecondAd = [[secondAdFirstCreative linear] icons];
        HyBidVASTIcon *iconFromSecondAd = iconsFromSecondAd.firstObject;

        XCTAssertNil(iconsFromSecondAd);
        XCTAssertNil(iconFromSecondAd);
    
        XCTAssertNotNil(icons);
        XCTAssertNotNil(icon);
        
        [[[HyBidVASTIconUtils alloc] init] getVASTIconFrom:vastModel.vastArray vastString: nil completion:^(NSArray<HyBidVASTIcon *> *icons, NSError *error) {
            HyBidVASTIcon *icon = [self getIconFromArray:icons];
            XCTAssertNotNil(icon);

            XCTAssertEqualObjects(icon.duration, @"00:00:16");
            XCTAssertEqualObjects(icon.program, @"AdChoices");
            XCTAssertEqualObjects(icon.width, @"20");
            XCTAssertEqualObjects(icon.height, @"16");
            XCTAssertEqualObjects(icon.xPosition, @"left");
            XCTAssertEqualObjects(icon.yPosition, @"top");
            XCTAssertEqualObjects(icon.offset, @"00:00:03");
            XCTAssertEqualObjects(icon.pxRatio, @"1");
            XCTAssertEqualObjects(icon.iconViewTracking[0].content, @"Sample_IconViewTracking_URL");
        }];
        
        XCTAssertEqual(icon.staticResources.count, 1);
        HyBidVASTStaticResource *resource = icon.staticResources.firstObject;
        XCTAssertEqualObjects(resource.creativeType, @"image/png");
        XCTAssertEqualObjects(resource.content, @"https://example.org/images/ad_icon_img.png");
        
        [expectation fulfill];
    }];
    
    [self waitForExpectationsWithTimeout:10.0 handler:^(NSError * _Nullable error) {
        NSLog(@"Error: %@", error.localizedDescription);
    }];

}

- (NSData *)vastDocumentWithAdType:(NSString *)adType iconImage:(NSString *)iconImage {
    NSString *icons = iconImage == nil ? @"" : [NSString stringWithFormat:@"<Icons><Icon program=\"AdChoices\">"
                                                "<StaticResource creativeType=\"image/png\"><![CDATA[https://example.com/%@]]></StaticResource>"
                                                "</Icon></Icons>", iconImage];
    NSString *xml = [NSString stringWithFormat:@"<VAST version=\"3.0\"><Ad id=\"1\"><%@>"
                     "<Creatives><Creative><Linear>%@</Linear></Creative></Creatives>"
                     "</%@></Ad></VAST>", adType, icons, adType];
    return [xml dataUsingEncoding:NSUTF8StringEncoding];
}

- (void)test_getVASTIcon_iconsInWrapperAndInline_completesOnceWithTheWrapperIcons {
    NSArray *vastArray = @[[self vastDocumentWithAdType:@"Wrapper" iconImage:@"wrapper.png"],
                           [self vastDocumentWithAdType:@"InLine" iconImage:@"inline.png"]];
    NSMutableArray<NSString *> *iconImages = [NSMutableArray array];

    [[[HyBidVASTIconUtils alloc] init] getVASTIconFrom:vastArray vastString:nil completion:^(NSArray<HyBidVASTIcon *> *icons, NSError *error) {
        [iconImages addObject:icons.firstObject.staticResources.firstObject.content ?: @"none"];
    }];

    XCTAssertEqualObjects(iconImages, @[@"https://example.com/wrapper.png"]);
}

- (void)test_getVASTIcon_twoAdsInOneDocument_usesOnlyTheFirstAdsIcons {
    NSString *xml = @"<VAST version=\"3.0\">"
                    "<Ad id=\"P1\"><InLine><Creatives><Creative><Linear></Linear></Creative></Creatives></InLine></Ad>"
                    "<Ad id=\"P2\"><InLine><Creatives><Creative><Linear><Icons><Icon program=\"AdChoices\">"
                    "<StaticResource creativeType=\"image/png\"><![CDATA[https://example.com/P2.png]]></StaticResource>"
                    "</Icon></Icons></Linear></Creative></Creatives></InLine></Ad>"
                    "</VAST>";
    __block NSUInteger completionCount = 0;
    __block NSArray *receivedIcons = @[];

    [[[HyBidVASTIconUtils alloc] init] getVASTIconFrom:@[[xml dataUsingEncoding:NSUTF8StringEncoding]] vastString:nil completion:^(NSArray<HyBidVASTIcon *> *icons, NSError *error) {
        completionCount++;
        receivedIcons = icons;
    }];

    XCTAssertEqual(completionCount, 1);
    XCTAssertNil(receivedIcons);
}

- (void)test_getVASTIcon_adPodListedOutOfSequence_usesTheSequenceOneAdsIcons {
    NSString *(^podAd)(NSString *, NSString *) = ^NSString *(NSString *name, NSString *sequence) {
        return [NSString stringWithFormat:@"<Ad id=\"%@\" sequence=\"%@\"><InLine><Creatives><Creative><Linear>"
                "<MediaFiles><MediaFile type=\"video/mp4\" width=\"640\" height=\"360\"><![CDATA[https://example.com/%@.mp4]]></MediaFile></MediaFiles>"
                "<Icons><Icon program=\"AdChoices\"><StaticResource creativeType=\"image/png\"><![CDATA[https://example.com/%@.png]]></StaticResource></Icon></Icons>"
                "</Linear></Creative></Creatives></InLine></Ad>", name, sequence, name, name];
    };
    NSString *xml = [NSString stringWithFormat:@"<VAST version=\"3.0\">%@%@</VAST>", podAd(@"R2", @"2"), podAd(@"R1", @"1")];
    NSMutableArray<NSString *> *iconImages = [NSMutableArray array];

    [[[HyBidVASTIconUtils alloc] init] getVASTIconFrom:@[[xml dataUsingEncoding:NSUTF8StringEncoding]] vastString:nil completion:^(NSArray<HyBidVASTIcon *> *icons, NSError *error) {
        [iconImages addObject:icons.firstObject.staticResources.firstObject.content ?: @"none"];
    }];

    XCTAssertEqualObjects(iconImages, @[@"https://example.com/R1.png"]);
}

- (void)test_getVASTIcon_noIcons_completesOnceWithoutIcons {
    NSArray *vastArray = @[[self vastDocumentWithAdType:@"Wrapper" iconImage:nil],
                           [self vastDocumentWithAdType:@"InLine" iconImage:nil]];
    __block NSUInteger completionCount = 0;
    __block NSArray *receivedIcons = @[];

    [[[HyBidVASTIconUtils alloc] init] getVASTIconFrom:vastArray vastString:nil completion:^(NSArray<HyBidVASTIcon *> *icons, NSError *error) {
        completionCount++;
        receivedIcons = icons;
    }];

    XCTAssertEqual(completionCount, 1);
    XCTAssertNil(receivedIcons);
}

- (HyBidVASTIcon *)getIconFromArray:(NSArray<HyBidVASTIcon *> *)icons {
    for(HyBidVASTIcon *icon in icons) {
        if(icon != nil &&
           [icon.staticResources count] > 0 &&
           ![icon.staticResources.firstObject.content isEqualToString:@""]) {
            return icon;
        } else {
            continue;
        }
    }
    return nil;
}


// MARK: - Helper Methods

- (NSString *)readFromTxtFileNamed:(NSString *)name
{
    NSBundle *bundle = [NSBundle bundleForClass:[self class]];
    NSString *filepath = [bundle pathForResource:name ofType:@"xml"];
    
    NSError *error;
    NSString *fileContents = [NSString stringWithContentsOfFile:filepath encoding:NSUTF8StringEncoding error:&error];
    
    if (error) {
        XCTFail(@"Error reading file: %@", error.localizedDescription);
        return nil;
    }
    
    return fileContents;
}

@end
