#import "DNSClient.h"

@implementation DNSClient

+ (void)allowPPQForUID:(NSString *)uid completion:(DNSAllowPPQCompletion)completion {
    NSString *cleanUID = [uid stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (cleanUID.length == 0) {
        if (completion) completion(NO, @"No Dynamic UID is configured.");
        return;
    }

    NSCharacterSet *pathSafe = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~"];
    NSString *encodedUID = [cleanUID stringByAddingPercentEncodingWithAllowedCharacters:pathSafe];
    if (encodedUID.length == 0) {
        if (completion) completion(NO, @"The Dynamic UID could not be encoded.");
        return;
    }

    NSString *endpoint = [NSString stringWithFormat:
        @"https://dns.sideloading.net/dynamic/%@/allowPPQ", encodedUID];
    NSURL *url = [NSURL URLWithString:endpoint];
    if (!url) {
        if (completion) completion(NO, @"The NexRevokeDNS endpoint URL is invalid.");
        return;
    }

    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url
        cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
        timeoutInterval:15.0];
    request.HTTPMethod = @"POST";
    [request setValue:@"text/plain, */*" forHTTPHeaderField:@"Accept"];

    NSURLSessionDataTask *task = [[NSURLSession sharedSession]
        dataTaskWithRequest:request
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            if (error) {
                if (completion) completion(NO, error.localizedDescription ?: @"The DNS request failed.");
                return;
            }

            NSHTTPURLResponse *httpResponse = (NSHTTPURLResponse *)response;
            NSString *body = data.length > 0
                ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]
                : @"";
            NSInteger status = httpResponse.statusCode;
            BOOL accepted = status >= 200 && status < 300 &&
                [body rangeOfString:@"PPQ allowed for 4 minutes"
                            options:NSCaseInsensitiveSearch].location != NSNotFound;

            if (completion) {
                completion(accepted, body.length > 0
                    ? body
                    : [NSString stringWithFormat:@"NexRevokeDNS returned HTTP %ld.", (long)status]);
            }
        }];
    [task resume];
}

@end
