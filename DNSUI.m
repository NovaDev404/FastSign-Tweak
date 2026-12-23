#import "DNSUI.h"
#import "DNSConfiguration.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static BOOL gDNSPromptVisible = NO;
static BOOL gSetupDismissedForSession = NO;
static __weak UIViewController *gSettingsController = nil;
static UIButton *gSettingsButton = nil;
static BOOL gDNSUIScanning = NO;

static UIViewController *NFDTopViewController(void) {
    UIWindow *keyWindow = nil;

    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            UIWindowScene *windowScene = (UIWindowScene *)scene;
            if (windowScene.activationState != UISceneActivationStateForegroundActive) continue;
            for (UIWindow *window in windowScene.windows) {
                if (window.isKeyWindow) {
                    keyWindow = window;
                    break;
                }
            }
            if (keyWindow) break;
        }
    }

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    if (!keyWindow) keyWindow = UIApplication.sharedApplication.keyWindow;
#pragma clang diagnostic pop

    UIViewController *controller = keyWindow.rootViewController;
    while (controller) {
        if (controller.presentedViewController) {
            controller = controller.presentedViewController;
        } else if ([controller isKindOfClass:UINavigationController.class]) {
            controller = ((UINavigationController *)controller).visibleViewController;
        } else if ([controller isKindOfClass:UITabBarController.class]) {
            controller = ((UITabBarController *)controller).selectedViewController;
        } else {
            break;
        }
    }
    return controller;
}

static BOOL NFDViewContainsSettingsText(UIView *view) {
    if (!view) return NO;

    NSMutableArray<NSString *> *values = [NSMutableArray array];
    if (view.accessibilityLabel.length) [values addObject:view.accessibilityLabel];
    if (view.accessibilityIdentifier.length) [values addObject:view.accessibilityIdentifier];

    if ([view isKindOfClass:UILabel.class]) {
        NSString *text = ((UILabel *)view).text;
        if (text.length) [values addObject:text];
    } else if ([view isKindOfClass:UIButton.class]) {
        NSString *text = ((UIButton *)view).currentTitle;
        if (text.length) [values addObject:text];
    } else if ([view isKindOfClass:UITextField.class]) {
        NSString *text = ((UITextField *)view).placeholder;
        if (text.length) [values addObject:text];
    }

    for (NSString *value in values) {
        if ([value localizedCaseInsensitiveCompare:@"Settings"] == NSOrderedSame ||
            [value localizedCaseInsensitiveCompare:@"Library Settings"] == NSOrderedSame) {
            return YES;
        }
    }

    // SwiftUI content may be exposed through UIKit's accessibility tree rather
    // than as UILabel or UIButton subviews.
    NSArray *accessibleElements = view.accessibilityElements;
    if ([accessibleElements isKindOfClass:NSArray.class]) {
        for (id element in accessibleElements) {
            if (element == view) continue;
            if ([element isKindOfClass:UIView.class] &&
                NFDViewContainsSettingsText((UIView *)element)) {
                return YES;
            }

            if ([element respondsToSelector:@selector(accessibilityLabel)]) {
                NSString *label = [element valueForKey:@"accessibilityLabel"];
                if ([label isKindOfClass:NSString.class] &&
                    ([label localizedCaseInsensitiveCompare:@"Settings"] == NSOrderedSame ||
                     [label localizedCaseInsensitiveCompare:@"Library Settings"] == NSOrderedSame)) {
                    return YES;
                }
            }
        }
    }

    for (UIView *subview in view.subviews) {
        if (NFDViewContainsSettingsText(subview)) return YES;
    }
    return NO;
}

static UIViewController *NFDFindSettingsController(UIViewController *controller) {
    if (!controller) return nil;

    if (controller.isViewLoaded && controller.view.window &&
        NFDViewContainsSettingsText(controller.view)) {
        return controller;
    }

    for (UIViewController *child in controller.childViewControllers) {
        UIViewController *found = NFDFindSettingsController(child);
        if (found) return found;
    }

    if (controller.presentedViewController) {
        UIViewController *found = NFDFindSettingsController(controller.presentedViewController);
        if (found) return found;
    }
    return nil;
}

static void NFDOpenDNSPortal(void) {
    NSURL *url = [NSURL URLWithString:@"https://sideloading.net/dns/"];
    if (url) {
        [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
    }
}

static void NFDPresentUIDPrompt(BOOL isInitialSetup, BOOL enableAfterSave);

@interface NFDSettingsButtonTarget : NSObject
+ (instancetype)shared;
- (void)openSettings:(id)sender;
@end

@implementation NFDSettingsButtonTarget
+ (instancetype)shared {
    static NFDSettingsButtonTarget *target;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        target = [[self alloc] init];
    });
    return target;
}

- (void)openSettings:(id)sender {
    [DNSUI presentSettings];
}
@end

static void NFDShowFirstRunPrompt(void) {
    DNSConfiguration *configuration = DNSConfiguration.shared;
    if (configuration.setupCompleted || gSetupDismissedForSession || gDNSPromptVisible) return;

    UIViewController *controller = NFDTopViewController();
    if (!controller || controller.presentedViewController) return;

    gDNSPromptVisible = YES;
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:@"NexRevokeDNS Dynamic"
        message:@"Would you like to enable NexRevokeDNS Dynamic in FastSign?"
        preferredStyle:UIAlertControllerStyleAlert];

    [alert addAction:[UIAlertAction actionWithTitle:@"Enable"
        style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction *action) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                NFDPresentUIDPrompt(YES, YES);
            });
        }]];

    [alert addAction:[UIAlertAction actionWithTitle:@"No Thanks"
        style:UIAlertActionStyleCancel
        handler:^(__unused UIAlertAction *action) {
            [configuration completeSetupWithEnabled:NO uid:nil];
            gDNSPromptVisible = NO;
            NSLog(@"[NexRevokeDNS] First-run choice saved: disabled.");
        }]];

    [controller presentViewController:alert animated:YES completion:nil];
}

static void NFDPresentUIDPrompt(BOOL isInitialSetup, BOOL enableAfterSave) {
    UIViewController *controller = NFDTopViewController();
    if (!controller || controller.presentedViewController) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            NFDPresentUIDPrompt(isInitialSetup, enableAfterSave);
        });
        return;
    }

    gDNSPromptVisible = YES;
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:@"Dynamic UID"
        message:@"Enter your NexRevokeDNS Dynamic UID. You can find it at sideloading.net/dns/."
        preferredStyle:UIAlertControllerStyleAlert];

    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.placeholder = @"Dynamic UID";
        textField.autocapitalizationType = UITextAutocapitalizationTypeNone;
        textField.autocorrectionType = UITextAutocorrectionTypeNo;
        textField.clearButtonMode = UITextFieldViewModeWhileEditing;
        textField.text = DNSConfiguration.shared.uid;
    }];

    [alert addAction:[UIAlertAction actionWithTitle:@"Get UID"
        style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction *action) {
            NFDOpenDNSPortal();
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                NFDPresentUIDPrompt(isInitialSetup, enableAfterSave);
            });
        }]];

    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel"
        style:UIAlertActionStyleCancel
        handler:^(__unused UIAlertAction *action) {
            gDNSPromptVisible = NO;
            if (isInitialSetup) {
                // Choosing Enable but cancelling UID entry is treated as a saved opt-out.
                [DNSConfiguration.shared completeSetupWithEnabled:NO uid:nil];
                gSetupDismissedForSession = NO;
                NSLog(@"[NexRevokeDNS] Initial setup cancelled; Dynamic saved as disabled.");
            }
        }]];

    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"Save"
        style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction *action) {
            NSString *uid = [weakAlert.textFields.firstObject.text
                stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (uid.length == 0) {
                gDNSPromptVisible = NO;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), ^{
                    UIViewController *top = NFDTopViewController();
                    if (top && !top.presentedViewController) {
                        UIAlertController *missing = [UIAlertController
                            alertControllerWithTitle:@"UID required"
                            message:@"Enter your Dynamic UID to enable NexRevokeDNS Dynamic."
                            preferredStyle:UIAlertControllerStyleAlert];
                        [missing addAction:[UIAlertAction actionWithTitle:@"OK"
                            style:UIAlertActionStyleDefault
                            handler:^(__unused UIAlertAction *a) {
                                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)),
                                               dispatch_get_main_queue(), ^{
                                    NFDPresentUIDPrompt(isInitialSetup, enableAfterSave);
                                });
                            }]];
                        [top presentViewController:missing animated:YES completion:nil];
                    }
                });
                return;
            }

            DNSConfiguration *configuration = DNSConfiguration.shared;
            if (isInitialSetup) {
                [configuration completeSetupWithEnabled:enableAfterSave uid:uid];
            } else {
                [configuration setUID:uid];
                [configuration setEnabled:enableAfterSave];
            }
            gDNSPromptVisible = NO;
            gSetupDismissedForSession = NO;
            NSLog(@"[NexRevokeDNS] Dynamic UID saved. Enabled: %@.",
                  enableAfterSave ? @"YES" : @"NO");
        }]];

    [controller presentViewController:alert animated:YES completion:nil];
}

@implementation DNSUI

+ (void)start {
    [[NSNotificationCenter defaultCenter] addObserver:self
        selector:@selector(applicationDidBecomeActive:)
        name:UIApplicationDidBecomeActiveNotification
        object:nil];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [self scanUI];
    });
}

+ (void)applicationDidBecomeActive:(NSNotification *)notification {
    (void)notification;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [self scanUI];
    });
}

+ (void)scanUI {
    if (gDNSUIScanning) return;
    gDNSUIScanning = YES;

    if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive) {
        UIViewController *top = NFDTopViewController();
        if (!DNSConfiguration.shared.setupCompleted && !gSetupDismissedForSession) {
            NFDShowFirstRunPrompt();
        }

        UIViewController *settingsController = NFDFindSettingsController(top);
        if (settingsController) {
            if (gSettingsController != settingsController || !gSettingsButton.superview) {
                [gSettingsButton removeFromSuperview];
                gSettingsController = settingsController;
                gSettingsButton = [UIButton buttonWithType:UIButtonTypeSystem];
                gSettingsButton.translatesAutoresizingMaskIntoConstraints = NO;
                gSettingsButton.backgroundColor = [UIColor systemBlueColor];
                [gSettingsButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
                gSettingsButton.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
                gSettingsButton.layer.cornerRadius = 11.0;
                gSettingsButton.layer.masksToBounds = YES;
                [gSettingsButton addTarget:NFDSettingsButtonTarget.shared
                    action:@selector(openSettings:)
                    forControlEvents:UIControlEventTouchUpInside];

                UIView *container = settingsController.view;
                [container addSubview:gSettingsButton];
                UILayoutGuide *safeArea = container.safeAreaLayoutGuide;
                [NSLayoutConstraint activateConstraints:@[
                    [gSettingsButton.leadingAnchor constraintEqualToAnchor:safeArea.leadingAnchor constant:16],
                    [gSettingsButton.trailingAnchor constraintEqualToAnchor:safeArea.trailingAnchor constant:-16],
                    [gSettingsButton.bottomAnchor constraintEqualToAnchor:safeArea.bottomAnchor constant:-12],
                    [gSettingsButton.heightAnchor constraintEqualToConstant:44]
                ]];
            }

            NSString *state = DNSConfiguration.shared.enabled ? @"On" : @"Off";
            [gSettingsButton setTitle:[NSString stringWithFormat:@"NexRevokeDNS Dynamic · %@", state]
                              forState:UIControlStateNormal];
        } else {
            [gSettingsButton removeFromSuperview];
            gSettingsButton = nil;
            gSettingsController = nil;
        }
    }

    gDNSUIScanning = NO;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [self scanUI];
    });
}

+ (void)presentSettings {
    UIViewController *controller = NFDTopViewController();
    if (!controller || controller.presentedViewController) return;

    DNSConfiguration *configuration = DNSConfiguration.shared;
    NSString *status = configuration.enabled ? @"Enabled" : @"Disabled";
    NSString *uidText = configuration.uid.length ? configuration.uid : @"Not configured";
    NSString *message = [NSString stringWithFormat:@"Status: %@\nDynamic UID: %@", status, uidText];

    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:@"NexRevokeDNS Dynamic"
        message:message
        preferredStyle:UIAlertControllerStyleActionSheet];

    NSString *toggleTitle = configuration.enabled ? @"Turn Off" : @"Turn On";
    [alert addAction:[UIAlertAction actionWithTitle:toggleTitle
        style:configuration.enabled ? UIAlertActionStyleDestructive : UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction *action) {
            if (configuration.enabled) {
                [configuration setEnabled:NO];
                NSLog(@"[NexRevokeDNS] Dynamic disabled in settings.");
            } else if (configuration.uid.length > 0) {
                [configuration setEnabled:YES];
                NSLog(@"[NexRevokeDNS] Dynamic enabled in settings.");
            } else {
                NFDPresentUIDPrompt(NO, YES);
            }
        }]];

    [alert addAction:[UIAlertAction actionWithTitle:@"Change UID"
        style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction *action) {
            NFDPresentUIDPrompt(NO, configuration.enabled);
        }]];

    [alert addAction:[UIAlertAction actionWithTitle:@"Get a Dynamic UID"
        style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction *action) {
            NFDOpenDNSPortal();
        }]];

    [alert addAction:[UIAlertAction actionWithTitle:@"Done"
        style:UIAlertActionStyleCancel
        handler:nil]];

    UIPopoverPresentationController *popover = alert.popoverPresentationController;
    if (popover) {
        popover.sourceView = controller.view;
        popover.sourceRect = CGRectMake(CGRectGetMidX(controller.view.bounds),
                                        CGRectGetMidY(controller.view.bounds), 1, 1);
        popover.permittedArrowDirections = 0;
    }

    [controller presentViewController:alert animated:YES completion:nil];
}

@end
