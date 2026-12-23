#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^DNSAllowPPQCompletion)(BOOL success, NSString *message);

@interface DNSClient : NSObject

+ (void)allowPPQForUID:(NSString *)uid completion:(DNSAllowPPQCompletion)completion;

@end

NS_ASSUME_NONNULL_END
