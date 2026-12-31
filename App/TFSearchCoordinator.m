#import "TFProvider.h"
#import "AFHistory.h"

@implementation TFResponse
- (NSString *)diagnosticOutcomeFor:(NSString *)source details:(NSString **)details {
    NSUInteger valid = 0, dated = 0, magnets = 0, labeled = 0;
    for (AFItem *item in self.items) {
        NSString *hash = item.infoHash;
        BOOL link = [item.magnet.lowercaseString hasPrefix:@"magnet:?"] && [AFMagnetHash(item.magnet) isEqual:hash.lowercaseString];
        BOOL label = item.title.length && [source isEqual:item.sourceID];
        if (label) labeled++;
        if (link) magnets++;
        if (item.date) dated++;
        if (label && link && item.date) valid++;
    }
    if (details) *details = [NSString stringWithFormat:@"Results %@ | title + source %@ | dates %@ | matching magnets %@ | complete %@",
        @(self.items.count), @(labeled), @(dated), @(magnets), @(valid)];
    if (self.error || !self.items || self.status != 200) return @"FAIL";
    if (!self.items.count) return @"EMPTY";
    if (!valid) return @"FAIL";
    return valid == self.items.count ? @"PASS" : @"PARTIAL";
}
@end

// Successful empty responses clear old results. A disabled or failed source
// cannot tell us whether its old releases are still available.
NSArray *TFRefreshedItems(NSArray *fresh, NSArray *cached, NSDictionary *responses) {
    NSMutableArray *merged = [NSMutableArray arrayWithArray:fresh];
    for (AFItem *old in cached) {
        TFResponse *r = [responses objectForKey:old.sourceID];
        if (!r.items) [merged addObject:old];
    }
    return AFFilterItems(merged, [AFItemFilter new], [NSDate date]);
}

@implementation TFSearchCoordinator
- (instancetype)initWithProviders:(NSArray *)providers {
    if ((self = [super init])) {
        NSMutableArray *unique = [NSMutableArray array];
        NSMutableSet *ids = [NSMutableSet set];
        for (id<TFProvider> p in providers) {
            if (!p.identifier.length || [ids containsObject:p.identifier]) continue;
            [unique addObject:p];
            [ids addObject:p.identifier];
        }
        _providers = [unique copy];
        _running = [NSMutableDictionary new];
        _responses = [NSMutableDictionary new];
    }
    return self;
}
- (void)cancel {
    if (_finished) return;
    _finished = YES;
    NSArray *tasks = [_running allValues];
    [_running removeAllObjects];
    [_responses removeAllObjects];
    for (id<TFCancellable> task in tasks) [task cancel];
}
- (void)start:(NSString *)query options:(NSDictionary *)options completion:(TFSearchCompletion)done {
    NSAssert([NSThread isMainThread] && !_query && !_finished, @"Start once on main");
    _query = [query copy];
    _options = [options copy];
    [self pump:done];
}
- (void)pump:(TFSearchCompletion)done {
    // The provider retains its completion until it finishes. This also keeps
    // a refresh alive if its caller doesn't need the cancellation handle.
    while (!_finished && _running.count < 3 && _next < _providers.count) {
        id<TFProvider> p = [_providers objectAtIndex:_next++];
        NSString *key = p.identifier;
        id<TFCancellable> task = [p search:_query options:[_options objectForKey:key] ?: @{}
                               completion:^(TFResponse *response) {
            if (self->_finished || ![self->_running objectForKey:key]) return;
            [self->_running removeObjectForKey:key];
            for (AFItem *item in response.items) item.sourceID = key;
            [self->_responses setObject:response forKey:key];
            [self pump:done];
        }];
        if (task) [_running setObject:task forKey:key];
        else {
            TFResponse *failure = [TFResponse new];
            failure.error = [NSError errorWithDomain:@"TorrentFeed" code:2 userInfo:
                @{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"Could not start %@.", p.name]}];
            [_responses setObject:failure forKey:key];
        }
    }
    if (_finished || _running.count) return;
    _finished = YES;
    // Stable order regardless of network timing. One success, even empty,
    // is sufficient. Callers can inspect failures in the response map.
    NSMutableArray *items = [NSMutableArray array];
    BOOL succeeded = NO;
    NSError *error = nil;
    for (id<TFProvider> p in _providers) {
        TFResponse *r = [_responses objectForKey:p.identifier];
        if (r.items) { succeeded = YES; [items addObjectsFromArray:r.items]; }
        else if (!error) error = r.error;
    }
    if (!succeeded && !error) error = [NSError errorWithDomain:@"TorrentFeed" code:3
        userInfo:@{NSLocalizedDescriptionKey: @"No search source available."}];
    NSDictionary *responses = [_responses copy];
    [_responses removeAllObjects];
    done(succeeded ? items : nil, succeeded ? nil : error, responses);
}
@end
