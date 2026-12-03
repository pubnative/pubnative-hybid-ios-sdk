// 
// HyBid SDK License
//
// https://github.com/pubnative/pubnative-hybid-ios-sdk/blob/main/LICENSE
//

#import "PNLiteDemoMainViewController.h"
#import "PNLiteDemoSettings.h"
#import "UITextField+KeyboardDismiss.h"
#import <StoreKit/StoreKit.h>

static NSInteger const kPublisherStoreKitItemIdentifier = 1094591345;

@interface PNLiteDemoMainViewController () <UITextFieldDelegate, SKStoreProductViewControllerDelegate>

@property (weak, nonatomic) IBOutlet UITextField *zoneIDTextField;
@property (weak, nonatomic) IBOutlet UIButton *standaloneButton;
@property (weak, nonatomic) IBOutlet UIButton *headerBiddingButton;
@property (weak, nonatomic) IBOutlet UIButton *mediationButton;
@property (weak, nonatomic) IBOutlet UISwitch *publisherModeSwitch;

@end

@implementation PNLiteDemoMainViewController

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.publisherModeSwitch setOn:[[NSUserDefaults standardUserDefaults] boolForKey:kHyBidDemoPublisherModeKey]];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [self.zoneIDTextField addDismissKeyboardButtonWithTitle:@"Done" withTarget:self withSelector:@selector(dismissKeyboard)];
    UIBarButtonItem *publisherStoreKitButton = [[UIBarButtonItem alloc] initWithTitle:@"App Store"
                                                                                style:UIBarButtonItemStylePlain
                                                                               target:self
                                                                               action:@selector(publisherStoreKitButtonTouchUpInside)];
    publisherStoreKitButton.accessibilityIdentifier = @"publisherStoreKitButton";
    self.navigationItem.rightBarButtonItems = [(self.navigationItem.rightBarButtonItems ?: @[]) arrayByAddingObject:publisherStoreKitButton];
}

- (void)publisherStoreKitButtonTouchUpInside {
    SKStoreProductViewController *storeProductViewController = [[SKStoreProductViewController alloc] init];
    storeProductViewController.delegate = self;
    [storeProductViewController loadProductWithParameters:@{SKStoreProductParameterITunesItemIdentifier: @(kPublisherStoreKitItemIdentifier)}
                                          completionBlock:nil];
    [self presentViewController:storeProductViewController animated:YES completion:nil];
}

- (void)dismissKeyboard {
    [self.view endEditing:YES];
}

- (IBAction)chooseAdFormatTouchUpInside:(UIButton *)sender {
    [[NSUserDefaults standardUserDefaults] setObject:self.zoneIDTextField.text forKey:kHyBidDemoZoneIDKey];
}

- (IBAction)handleTap:(UIGestureRecognizer *)recognizer {
    if (!([self.zoneIDTextField.text length] > 0)) {
        self.zoneIDTextField.text = nil;
        [self.zoneIDTextField resignFirstResponder];
    }
}

- (IBAction)publisherModeSwitchValueChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kHyBidDemoPublisherModeKey];
    UIAlertController *publisherModeAlert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"Publisher Mode is: %s", sender.on ? "ON" : "OFF"]
                                                                               message:@""
                                                                        preferredStyle:UIAlertControllerStyleAlert];
    [publisherModeAlert setValue:[[NSAttributedString alloc] initWithString:[PNLiteDemoSettings sharedInstance].publisherModeAlertMessage
                                                                 attributes:[PNLiteDemoSettings sharedInstance].publisherModeAlertAttributes]
                         forKey:@"attributedMessage"];
    UIAlertAction * dismissAction = [UIAlertAction actionWithTitle:@"Dismiss" style:UIAlertActionStyleCancel handler:nil];
    [publisherModeAlert addAction:dismissAction];
    [self presentViewController:publisherModeAlert animated:YES completion:nil];
}

#pragma mark SKStoreProductViewControllerDelegate

- (void)productViewControllerDidFinish:(SKStoreProductViewController *)viewController {
    [viewController dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark UITextFieldDelegate

- (void)textFieldDidEndEditing:(UITextField *)textField {
    [textField resignFirstResponder];
    self.standaloneButton.hidden = !textField.text.length;
    self.headerBiddingButton.hidden = !textField.text.length;
    self.mediationButton.hidden = !textField.text.length;
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField endEditing:YES];
    return YES;
}

@end
