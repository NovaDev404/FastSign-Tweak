#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface DNSConfiguration : NSObject

+ (instancetype)shared;

@property(nonatomic, readonly, getter=isEnabled) BOOL enabled;
@property(nonatomic, copy, readonly) NSString *uid;
@property(nonatomic, readonly, getter=isSetupCompleted) BOOL setupCompleted;

- (void)completeSetupWithEnabled:(BOOL)enabled uid:(nullable NSString *)uid;
- (void)setEnabled:(BOOL)enabled;
- (void)setUID:(NSString *)uid;

@end

NS_ASSUME_NONNULL_END
