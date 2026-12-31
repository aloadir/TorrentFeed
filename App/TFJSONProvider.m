#import "TFJSONProvider.h"
#import "TFJSON.h"
#import "AFClient.h"

// Own both steps of an EZTV search. All state transitions happen on main,
// including the decision to start a second request after cancellation.
@interface TFJSONRequest : NSObject <TFCancellable>
@property(nonatomic, strong) id<TFCancellable> task;
@property(nonatomic, copy) NSArray *lookupAttempts;
@property(nonatomic, copy) TFProviderCompletion completion;
@property(nonatomic, copy) NSString *source, *query;
- (void)load:(NSString *)address;
@end

@implementation TFJSONRequest
- (void)cancel {
    self.completion = nil;
    [self.task cancel];
    self.task = nil;
}
- (void)finish:(TFResponse *)response {
    TFProviderCompletion done = self.completion;
    self.completion = nil;
    self.task = nil;
    if (done) done(response);
}
- (void)load:(NSString *)address {
    NSURL *url = address ? [NSURL URLWithString:address] : nil;
    if (!url) {
        dispatch_async(dispatch_get_main_queue(), ^{
            TFResponse *r = [TFResponse new];
            r.error = [NSError errorWithDomain:@"TorrentFeed" code:4 userInfo:@{NSLocalizedDescriptionKey:@"Enter a title or IMDb ID."}];
            [self finish:r];
        });
        return;
    }
    BOOL lookup = [url.host isEqualToString:@"api.tvmaze.com"];
    NSDictionary *headers = @{@"Accept": @"application/json"};
    if ([self.source isEqual:@"neko"]) headers = @{@"Accept": @"application/rss+xml, application/xml, text/xml"};
    if ([self.source isEqual:@"tosho"] || [self.source isEqual:@"rutor"]) headers = @{@"Accept": @"text/html"};
    if ([self.source isEqual:@"tgx"]) headers = @{@"Accept": @"text/html", @"Cookie": @"tgok=1"};
    self.task = [[AFClient shared] get:url headers:headers
        completion:^(NSData *data, NSInteger status, NSString *type, NSError *error, NSArray *attempts) {
        TFResponse *r = [TFResponse new];
        r.status = status; r.bytes = data.length; r.mimeType = type; r.host = attempts.lastObject[@"host"] ?: url.host;
        r.attempts = [self.lookupAttempts arrayByAddingObjectsFromArray:attempts] ?: attempts;
        NSString *imdb = nil, *message = nil;
        if (error) r.error = error;
        else if (status != 200) {
            message = [NSString stringWithFormat:@"%@ returned HTTP %ld.%@", r.host, (long)status,
                status == 429 ? @" Wait a few minutes before retrying." : @""];
        } else {
            if (lookup) {
                imdb = TFShowID(data, self.query);
                if (imdb && !imdb.length) r.items = @[];
            } else r.items = TFReadReleases(self.source, data, self.query);
            if (!r.items && !imdb) message = [NSString stringWithFormat:@"%@ returned an unreadable response.", r.host];
        }
        if (message) r.error = [NSError errorWithDomain:@"TorrentFeed" code:status userInfo:@{NSLocalizedDescriptionKey:message}];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!self.completion) return;
            if (imdb.length) { self.lookupAttempts = attempts; [self load:TFSearchURL(self.source, self.query, imdb)]; }
            else [self finish:r];
        });
    }];
}
@end

@implementation TFJSONProvider {
    NSString *_key, *_label, *_test;
}
+ (NSArray *)providers {
    return @[ [[self alloc] initWithKey:@"yts" name:@"YTS" test:@"Sintel"],
              [[self alloc] initWithKey:@"eztv" name:@"EZTV" test:@"The Sinner"],
              [[self alloc] initWithKey:@"knaben" name:@"Knaben" test:@"Sintel"],
              [[self alloc] initWithKey:@"tpb" name:@"The Pirate Bay" test:@"Sintel"],
              [[self alloc] initWithKey:@"tgx" name:@"TorrentGalaxy" test:@"Sintel"],
              [[self alloc] initWithKey:@"tosho" name:@"AnimeTosho" test:@"Naruto"],
              [[self alloc] initWithKey:@"neko" name:@"nekoBT" test:@"Naruto"],
              [[self alloc] initWithKey:@"rutor" name:@"Rutor" test:@"Sintel"] ];
}
- (instancetype)initWithKey:(NSString *)key name:(NSString *)name test:(NSString *)test {
    if ((self = [super init])) { _key = key; _label = name; _test = test; }
    return self;
}
- (NSString *)identifier { return _key; }
- (NSString *)name { return _label; }
- (NSString *)testQuery { return _test; }
- (NSString *)host {
    return [NSURL URLWithString:TFSearchURL(_key, _test, @"tt6048596")].host;
}
- (id<TFCancellable>)search:(NSString *)q options:(NSDictionary *)options completion:(TFProviderCompletion)done {
    TFJSONRequest *request = [TFJSONRequest new];
    request.source = _key; request.query = q; request.completion = done;
    [request load:TFSearchURL(_key, q, nil)];
    return request;
}
@end
