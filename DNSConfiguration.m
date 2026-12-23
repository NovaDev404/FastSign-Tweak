#import "DNSConfiguration.h"

static NSString * const kDNSEnabledKey = @"com.novadev.fastsign.nexrevokedns.enabled";
static NSString * const kDNSUIDKey = @"com.novadev.fastsign.nexrevokedns.uid";
static NSString * const kDNSSetupCompletedKey = @"com.novadev.fastsign.nexrevokedns.setupCompleted";

@implementation DNSConfiguration

+ (instancetype)shared {
    static DNSConfiguration *configuration;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        configuration = [[self alloc] init];
    });
    return configuration;
}

- (BOOL)isEnabled {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kDNSEnabledKey];
}

- (NSString *)uid {
    return [[NSUserDefaults standardUserDefaults] stringForKey:kDNSUIDKey] ?: @"";
}

- (BOOL)isSetupCompleted {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kDNSSetupCompletedKey];
}

- (void)completeSetupWithEnabled:(BOOL)enabled uid:(NSString *)uid {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *cleanUID = [uid stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];

    [defaults setBool:enabled forKey:kDNSEnabledKey];
    if (cleanUID.length > 0) {
        [defaults setObject:cleanUID forKey:kDNSUIDKey];
    } else {
        [defaults removeObjectForKey:kDNSUIDKey];
    }
    [defaults setBool:YES forKey:kDNSSetupCompletedKey];
    [defaults synchronize];
}

- (void)setEnabled:(BOOL)enabled {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setBool:enabled forKey:kDNSEnabledKey];
    [defaults synchronize];
}

- (void)setUID:(NSString *)uid {
    NSString *cleanUID = [uid stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (cleanUID.length == 0) return;

    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:cleanUID forKey:kDNSUIDKey];
    [defaults synchronize];
}

@end
