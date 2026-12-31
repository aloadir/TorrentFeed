#import "TFNyaaProvider.h"
#import "TFNyaaFeed.h"
#import "AFClient.h"

@implementation TFNyaaProvider
- (NSString *)identifier { return @"nyaa"; }
- (NSString *)name { return @"Nyaa"; }
- (NSString *)host { return @"nyaa.si"; }
- (NSString *)testQuery { return @"1080p"; }
- (id<TFCancellable>)search:(NSString *)q options:(NSDictionary *)options completion:(TFProviderCompletion)done {
    NSString *c = options[@"category"], *f = options[@"filter"];
    NSURL *url = [NSURL URLWithString:AFFeedURLString(q, c, f)];
    return (id<TFCancellable>)[[AFClient shared] get:url headers:@{ @"Accept": @"application/rss+xml, application/xml;q=0.9, */*;q=0.5" }
          completion:^(NSData *data, NSInteger status, NSString *type, NSError *error, NSArray *attempts) {
        NSArray *items = nil;
        TFResponse *result = [TFResponse new];
        result.attempts = attempts;
        result.status = status; result.mimeType = type; result.bytes = data.length;
        if (!error && status != 200) {
            NSString *m = status == 429 ? @"Nyaa asked the app to slow down (429). Try again in a few minutes."
                : status == 403 ? @"Nyaa refused the request (403). It may be asking for a browser check."
                : [NSString stringWithFormat:@"Nyaa answered with error %ld. Try again later.", (long)status];
            error = [NSError errorWithDomain:@"TorrentFeed" code:status userInfo:@{ NSLocalizedDescriptionKey: m }];
        }
        if (!error) items = [AFFeedParser itemsFromData:data ?: [NSData data] error:&error];
        result.items = items; result.error = items ? nil : error;
        dispatch_async(dispatch_get_main_queue(), ^{ done(result); });
    }];
}
@end
