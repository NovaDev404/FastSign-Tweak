#import <Foundation/Foundation.h>
#import "DNSUI.h"
#import "InstallHooks.h"

%ctor {
    @autoreleasepool {
        NSString *bundleIdentifier = NSBundle.mainBundle.bundleIdentifier;
        if (![bundleIdentifier isEqualToString:@"dev.fastsign.app"]) {
            return;
        }

        NSLog(@"[NexRevokeDNS] FastSign tweak loaded.");

        dispatch_async(dispatch_get_main_queue(), ^{
            NFDInstallHooks();
            [DNSUI start];
        });
    }
}
