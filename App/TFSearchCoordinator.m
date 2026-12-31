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

// Keep a stable representative in provider order. Never change a raw response
// or a previously emitted snapshot when another provider joins a group.
NSArray *TFMergeItems(NSArray *items) {
    NSMutableDictionary *positions = [NSMutableDictionary dictionary];
    NSMutableArray *out = [NSMutableArray array];
    NSCharacterSet *invalid = [[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"] invertedSet];
    for (AFItem *item in items) {
        NSString *hash = item.infoHash.lowercaseString;
        if (hash.length != 40 || [hash rangeOfCharacterFromSet:invalid].location != NSNotFound) {
            [out addObject:item];
            continue;
        }
        NSNumber *index = [positions objectForKey:hash];
        if (!index) {
            [positions setObject:@(out.count) forKey:hash];
            [out addObject:item];
            continue;
        }
        AFItem *first = [out objectAtIndex:index.unsignedIntegerValue];
        AFItem *row = [AFItem itemWithDictionary:first.dictionary];
        row.date = first.date ?: item.date;
        NSMutableOrderedSet *ids = [NSMutableOrderedSet orderedSetWithArray:first.providersForItem];
        [ids addObjectsFromArray:item.providersForItem];
        row.sourceIDs = ids.array;
        row.seeders = MAX(first.seeders, item.seeders);
        row.leechers = MAX(first.leechers, item.leechers);
        [out replaceObjectAtIndex:index.unsignedIntegerValue withObject:row];
    }
    return out;
}

// A successful source replaces only its own contribution to a cached row.
NSArray *TFRefreshedItems(NSArray *fresh, NSArray *cached, NSDictionary *responses) {
    NSMutableArray *merged = [NSMutableArray arrayWithArray:fresh];
    for (AFItem *old in cached) {
        NSMutableArray *keep = [NSMutableArray array];
        for (NSString *key in old.providersForItem) {
            TFResponse *r = [responses objectForKey:key];
            if (!r.items) [keep addObject:key];
        }
        if (!keep.count) continue;
        AFItem *remaining = [AFItem itemWithDictionary:old.dictionary];
        remaining.sourceIDs = keep;
        remaining.sourceID = keep.firstObject;
        [merged addObject:remaining];
    }
    return AFFilterItems(TFMergeItems(merged), [AFItemFilter new], [NSDate date]);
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
    [self start:query options:options progress:nil completion:done];
}
- (void)start:(NSString *)query options:(NSDictionary *)options progress:(TFSearchCompletion)progress completion:(TFSearchCompletion)done {
    NSAssert([NSThread isMainThread] && !_query && !_finished, @"Start once on main");
    _query = [query copy];
    _options = [options copy];
    [self pump:done progress:progress];
}
- (void)pump:(TFSearchCompletion)done progress:(TFSearchCompletion)progress {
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
            [self pump:done progress:progress];
        }];
        if (task) [_running setObject:task forKey:key];
        else {
            TFResponse *failure = [TFResponse new];
            failure.error = [NSError errorWithDomain:@"TorrentFeed" code:2 userInfo:
                @{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"Could not start %@.", p.name]}];
            [_responses setObject:failure forKey:key];
        }
    }
    if (_finished) return;
    BOOL final = !_running.count;
    if (!final && (!progress || !_responses.count)) return;
    _finished = final;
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
    NSArray *snapshot = TFMergeItems(items);
    if (!final) { progress(snapshot, nil, [_responses copy]); return; }
    if (!succeeded && !error) error = [NSError errorWithDomain:@"TorrentFeed" code:3
        userInfo:@{NSLocalizedDescriptionKey: @"No search source available."}];
    NSDictionary *responses = [_responses copy];
    [_responses removeAllObjects];
    done(succeeded ? snapshot : nil, succeeded ? nil : error, responses);
}
@end

NSString *TFNetworkStage(NSError *error, NSInteger status) {
    if (status) return @"HTTP";
    if (![error.domain isEqual:NSURLErrorDomain]) return @"unknown";
    switch (error.code) {
        case NSURLErrorCannotFindHost: case NSURLErrorDNSLookupFailed: return @"DNS";
        case NSURLErrorCannotConnectToHost: return @"TCP";
        case NSURLErrorTimedOut: return @"timeout (phase unknown)";
        case NSURLErrorNotConnectedToInternet: return @"offline";
        case NSURLErrorNetworkConnectionLost: return @"connection lost";
        default: return error.code <= -1200 && error.code >= -1206 ? @"TLS" : @"unknown";
    }
}

NSString *TFRetryAddress(NSString *address, NSError *error, NSInteger status, NSUInteger attempt) {
    if (attempt != 1) return nil;
    if (error) {
        if (![error.domain isEqual:NSURLErrorDomain] || status) return nil;
        switch (error.code) {
            case NSURLErrorTimedOut: case NSURLErrorNetworkConnectionLost:
            case NSURLErrorCannotConnectToHost: case NSURLErrorCannotFindHost:
            case NSURLErrorDNSLookupFailed: break;
            default: return nil;
        }
    } else if (status != 502 && status != 504) return nil;
    NSString *prefix = @"https://eztv.wf/api/get-torrents?";
    if ([address hasPrefix:prefix])
        return [@"https://eztvx.to/api/get-torrents?" stringByAppendingString:[address substringFromIndex:prefix.length]];
    return address;
}

BOOL TFLastTestFailed(NSString *report, NSString *name) {
    for (NSString *line in [[report componentsSeparatedByString:@"\n"] reverseObjectEnumerator]) {
        for (NSString *state in @[@"PASS", @"FAIL", @"PARTIAL", @"EMPTY", @"SKIP"]) {
            NSString *prefix = [NSString stringWithFormat:@"%@ %@ ", state, name];
            if ([line hasPrefix:prefix]) return [state isEqual:@"FAIL"];
        }
    }
    return NO;
}

// Check the actual batch against independently collected hash/source sets.
// A local control exercises duplicate removal even on disjoint live results.
NSString *TFMergeReport(NSArray *items) {
    NSMutableDictionary *expected = [NSMutableDictionary dictionary];
    for (AFItem *i in items) {
        NSString *key = i.infoHash.lowercaseString;
        if (!key.length || !i.sourceID.length) continue;
        NSMutableSet *ids = [expected objectForKey:key];
        if (!ids) {
            ids = [NSMutableSet set];
            [expected setObject:ids forKey:key];
        }
        [ids addObject:i.sourceID];
    }
    NSArray *merged = TFMergeItems(items);
    BOOL valid = merged.count == expected.count;
    NSUInteger shared = 0;
    for (AFItem *i in merged) {
        NSString *key = i.infoHash.lowercaseString ?: @"";
        NSSet *ids = [expected objectForKey:key];
        if (ids.count > 1) shared++;
        if (ids.count != i.providersForItem.count || ![ids isEqual:[NSSet setWithArray:i.providersForItem]]) valid = NO;
        [expected removeObjectForKey:key];
    }
    AFItem *a = [AFItem new], *b = [AFItem new], *c = [AFItem new];
    a.title = b.title = c.title = @"Sample";
    a.infoHash = @"abcdef0123456789abcdef0123456789abcdef01";
    b.infoHash = a.infoHash.uppercaseString;
    c.infoHash = @"abcdef0123456789abcdef0123456789abcdef02";
    a.sourceID = c.sourceID = @"first";
    b.sourceID = @"second";
    NSArray *control = TFMergeItems(@[a,b,b,c]);
    BOOL pass = control.count == 2 && [[[control firstObject] providersForItem] isEqual:@[@"first",@"second"]]
        && [control lastObject] == c && a.providersForItem.count == 1;
    return [NSString stringWithFormat:@"Batch merge %@ | raw %@ | unique %@ | duplicates removed %@ | multiple sources %@\nDuplicate control %@ | 4 rows, 2 hashes, 2 sources\n",
        !items.count ? @"SKIP" : (valid && !expected.count ? @"PASS" : @"FAIL"), @(items.count), @(merged.count),
        @(items.count - merged.count), @(shared), pass ? @"PASS" : @"FAIL"];
}

NSString *TFEXTAccessStatus(NSInteger status, BOOL challenge, NSString *html) {
    if (challenge) return @"Cloudflare browser challenge (cf-mitigated)";
    if (!status) return @"no HTTP response";
    if (html.length && ([html rangeOfString:@"Just a moment..."].location != NSNotFound ||
        [html rangeOfString:@"/cdn-cgi/challenge-platform"].location != NSNotFound))
        return @"possible browser challenge (HTML)";
    if (status == 403) return @"access denied";
    if (status == 429) return @"rate limited";
    if (status != 200) return @"unavailable";
    if (!html.length) return @"no readable page";
    return [html rangeOfString:@"magnet:?xt=urn:btih:" options:NSCaseInsensitiveSearch].location != NSNotFound ?
        @"magnet link detected, results unverified" : @"page received without direct magnets";
}
