#import "TFHome.h"
#import "TFBackup.h"
#import "TFProvider.h"
#import "AFStore.h"
#import "AFClient.h"
NSString *const AFStoreChanged = @"AFStoreChanged";

@implementation AFSeries
+ (NSArray *)keys { return @[ @"ident", @"addedAt", @"customName", @"favorite", @"pinned", @"displayType", @"savedTorrent", @"sourceIDs", @"name", @"query", @"exclude", @"category", @"filter", @"sourceTitle", @"lastError",
                              @"latestTitle", @"hideIncompatible", @"seen", @"baseline", @"lastChecked", @"latestDate", @"newCount" ]; }
- (instancetype)init {
    if ((self = [super init])) { _sourceIDs = @[@"nyaa"]; _ident = [NSUUID UUID].UUIDString; _category = @"0_0"; _filter = @"0"; _query = @""; _exclude = @""; _seen = @[]; }
    return self;
}
- (NSDictionary *)dictionary {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (NSString *k in [AFSeries keys]) { id v = [self valueForKey:k]; if (v) d[k] = v; }
    return d;
}
- (instancetype)initWithDictionary:(NSDictionary *)d {
    if ((self = [self init])) for (NSString *k in [AFSeries keys]) if (d[k]) [self setValue:d[k] forKey:k];
    return self;
}
- (AFItem *)torrentItem { return self.savedTorrent ? [AFItem itemWithDictionary:self.savedTorrent] : nil; }
- (NSString *)displayName {
    if (self.customName) return self.name;
    if (!self.savedTorrent) return TFSearchDisplayName(self.name);
    AFItem *item = self.torrentItem;
    return item && [self.name isEqual:item.title] ? TFFollowTitle(item) : self.name;
}
- (NSString *)sectionName {
    if (!self.savedTorrent) return @"Saved searches";
    BOOL series = self.displayType ? self.displayType == 2 : TFFollowSeries(self.torrentItem);
    return series ? @"Series" : @"Movies";
}
- (NSString *)fullQuery { return AFFullQuery(self.query, self.exclude); }
- (NSArray *)visible:(NSArray *)items {
    if (!self.hideIncompatible) return items ?: @[];
    NSMutableArray *a = [NSMutableArray array];
    for (AFItem *i in items) if (![i incompatibility]) [a addObject:i];
    return a;
}
@end

@implementation AFStore { NSMutableArray *_series; NSString *_dir; dispatch_queue_t _io; NSMutableDictionary *_cache; BOOL _isolated; }
+ (AFStore *)shared { static AFStore *s; static dispatch_once_t o; dispatch_once(&o, ^{ s = [AFStore new]; }); return s; }
- (instancetype)init { if ((self = [self initWithDirectory:[NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES).firstObject stringByAppendingPathComponent:@"TorrentFeed"]])) _isolated = NO; return self; }
- (instancetype)initWithDirectory:(NSString *)dir {
    if ((self = [super init])) {
        _io = dispatch_queue_create("torrentfeed.io", DISPATCH_QUEUE_SERIAL);
        _cache = [NSMutableDictionary dictionary];
        _dir = dir; _isolated = YES;
        [[NSFileManager defaultManager] createDirectoryAtPath:_dir withIntermediateDirectories:YES attributes:nil error:NULL];
        _series = [NSMutableArray array];
        for (NSDictionary *d in [NSArray arrayWithContentsOfFile:[_dir stringByAppendingPathComponent:@"series.plist"]])
            if ([d isKindOfClass:[NSDictionary class]]) [_series addObject:[[AFSeries alloc] initWithDictionary:d]];
    }
    return self;
}
- (NSArray *)series { return _series; }
- (NSInteger)totalNew { NSInteger n = 0; for (AFSeries *s in _series) n += s.newCount; return n; }

// Store the original release inline, independent of refreshable .items caches.
- (BOOL)saveTorrent:(AFItem *)item {
    if (!item.infoHash.length || !item.magnet.length) return NO;
    for (AFSeries *entry in _series) {
        if (entry.savedTorrent && [entry.torrentItem.infoHash caseInsensitiveCompare:item.infoHash] == NSOrderedSame) return NO;
    }
    AFSeries *entry = [AFSeries new];
    entry.addedAt = [NSDate date];
    entry.name = item.title.length ? item.title : item.infoHash;
    entry.sourceIDs = item.providersForItem;
    entry.savedTorrent = item.dictionary;
    [_series insertObject:entry atIndex:0];
    [self save];
    return YES;
}
- (void)rename:(AFSeries *)entry name:(NSString *)name {
    NSString *trimmed = [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!trimmed.length || ![_series containsObject:entry]) return;
    entry.customName = YES;
    entry.name = trimmed;
    [self save];
}
- (NSArray *)searches {
    NSMutableArray *list = [NSMutableArray array];
    for (AFSeries *entry in _series) if (!entry.savedTorrent) [list addObject:entry];
    return list;
}
- (void)save {
    NSMutableArray *a = [NSMutableArray array];
    for (AFSeries *s in _series) [a addObject:[s dictionary]];
    NSString *path = [_dir stringByAppendingPathComponent:@"series.plist"];
    dispatch_async(_io, ^{ [a writeToFile:path atomically:YES]; });
    if (!_isolated) [[NSNotificationCenter defaultCenter] postNotificationName:AFStoreChanged object:self];
}
- (NSString *)itemsPath:(AFSeries *)s { return [_dir stringByAppendingPathComponent:[s.ident stringByAppendingPathExtension:@"items"]]; }
- (void)setItems:(NSArray *)items for:(AFSeries *)s {
    _cache[s.ident] = items;
    NSString *path = [self itemsPath:s];
    dispatch_async(_io, ^{
        NSMutableArray *a = [NSMutableArray array];
        for (AFItem *i in items) [a addObject:[i dictionary]];
        [a writeToFile:path atomically:YES];
    });
}
- (NSArray *)itemsFor:(AFSeries *)s {
    if (s.savedTorrent) return @[s.torrentItem];
    NSArray *c = _cache[s.ident];
    if (!c) {
        NSMutableArray *a = [NSMutableArray array];
        for (NSDictionary *d in [NSArray arrayWithContentsOfFile:[self itemsPath:s]]) [a addObject:[AFItem itemWithDictionary:d]];
        _cache[s.ident] = c = TFMergeItems(a);
    }
    return c;
}
// Avoid retaining the full result set for every search when Home opens.
- (NSArray *)homeItemsFor:(AFSeries *)entry {
    BOOL loaded = [_cache objectForKey:entry.ident] != nil;
    NSArray *visible = [entry visible:[self itemsFor:entry]];
    if (!loaded) [_cache removeObjectForKey:entry.ident];
    return visible;
}
// Only current releases qualify. Avoid keeping every saved search in RAM
// just to determine which video cache entries are still eligible.
- (NSSet *)followingHashes {
    NSMutableSet *hashes = [NSMutableSet set];
    for (AFSeries *s in _series) @autoreleasepool {
        for (AFItem *item in [self homeItemsFor:s])
            if (item.infoHash.length == 40) [hashes addObject:item.infoHash.lowercaseString];
    }
    return hashes;
}
- (void)applyItems:(NSArray *)items to:(AFSeries *)s {
    [self setItems:items for:s];
    AFItem *top = [s visible:items].firstObject;
    s.latestTitle = top.title; s.latestDate = top.date;
    s.lastChecked = [NSDate date]; s.lastError = nil;
    s.newCount = AFNewItems([s visible:items], s.seen, s.baseline).count;
}
- (void)setSeen:(NSArray *)items for:(AFSeries *)s {
    NSMutableOrderedSet *h = [NSMutableOrderedSet orderedSet];
    NSDate *newest = nil;
    for (AFItem *i in items) {
        if (i.infoHash) [h addObject:i.infoHash];
        if (i.date && (!newest || [i.date compare:newest] == NSOrderedDescending)) newest = i.date;
    }
    [h addObjectsFromArray:s.seen ?: @[]];
    NSArray *all = h.array;
    s.seen = all.count > 400 ? [all subarrayWithRange:NSMakeRange(0, 400)] : all;
    if (newest && (!s.baseline || [newest compare:s.baseline] == NSOrderedDescending)) s.baseline = newest;
}
- (void)add:(AFSeries *)s items:(NSArray *)items {
    s.addedAt = [NSDate date];
    [_series insertObject:s atIndex:0];
    [self updated:s items:items];
}
- (void)updated:(AFSeries *)s items:(NSArray *)items {
    s.seen = @[]; s.baseline = items ? [NSDate date] : nil; s.lastError = nil;
    if (items) {
        s.baseline = nil;
        [self setSeen:items for:s];
        if (!s.baseline) s.baseline = [NSDate date];
        [self applyItems:items to:s];
    } else {
        [self setItems:@[] for:s];
        s.latestTitle = nil; s.latestDate = nil; s.newCount = 0; s.lastChecked = nil;
    }
    [self save];
}
- (void)touched:(AFSeries *)s {
    NSArray *v = [s visible:[self itemsFor:s]];
    AFItem *top = v.firstObject;
    s.latestTitle = top.title; s.latestDate = top.date;
    s.newCount = s.baseline ? AFNewItems(v, s.seen, s.baseline).count : 0;
    [self save];
}
- (void)remove:(AFSeries *)s { [self removeEntries:@[s]]; }
- (void)setDisplayType:(NSInteger)type forEntry:(AFSeries *)entry {
    if (!entry.savedTorrent || ![_series containsObject:entry] || type<0 || type>2) return;
    entry.displayType = type;
    [self save];
}
- (void)removeEntries:(NSArray *)entries {
    for (AFSeries *s in [entries copy]) {
        if (![_series containsObject:s]) continue;
        [_series removeObject:s]; [_cache removeObjectForKey:s.ident];
        NSString *path = [self itemsPath:s];
        dispatch_async(_io, ^{ [[NSFileManager defaultManager] removeItemAtPath:path error:NULL]; });
    }
    [self save];
}
- (void)updateEntries:(NSArray *)entries favorite:(NSNumber *)favorite pinned:(NSNumber *)pinned {
    for (AFSeries *s in entries) {
        if (favorite) s.favorite = favorite.boolValue;
        if (pinned) s.pinned = pinned.boolValue;
    }
    [self save];
}
// Derived sections never reorder the saved list. Ties retain manual order.
- (NSArray *)followingSections:(NSString *)query favorites:(BOOL)favorites sort:(NSInteger)sort {
    NSString *term = [query stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSMutableDictionary *groups = [NSMutableDictionary dictionary], *names = [NSMutableDictionary dictionary];
    for (AFSeries *s in _series) {
        if (favorites && !s.favorite) continue;
        NSString *name = s.displayName ?: @"";
        if (term.length) {
            NSString *text = [NSString stringWithFormat:@"%@ %@ %@",name,s.name,s.torrentItem.title ?: s.query ?: @""];
            if ([text.lowercaseString rangeOfString:term.lowercaseString options:NSDiacriticInsensitiveSearch].location == NSNotFound) continue;
        }
        NSString *key = s.sectionName;
        if (![groups objectForKey:key]) [groups setObject:[NSMutableArray array] forKey:key];
        [[groups objectForKey:key] addObject:s];
        [names setObject:name forKey:s.ident];
    }
    NSMutableArray *result = [NSMutableArray array];
    for (NSString *key in @[@"Movies",@"Series",@"Saved searches"]) {
        NSMutableArray *entries = [groups objectForKey:key];
        if (!entries.count) continue;
        [entries sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(AFSeries *a, AFSeries *b) {
            if (a.pinned != b.pinned) return a.pinned ? NSOrderedAscending : NSOrderedDescending;
            if (sort == 2 && a.favorite != b.favorite) return a.favorite ? NSOrderedAscending : NSOrderedDescending;
            if (sort == 3 && a.newCount != b.newCount) return a.newCount>b.newCount ? NSOrderedAscending : NSOrderedDescending;
            if (sort == 1) return [[names objectForKey:a.ident] compare:[names objectForKey:b.ident] options:NSCaseInsensitiveSearch|NSNumericSearch];
            return NSOrderedSame;
        }];
        [result addObject:@{@"title":key,@"entries":entries}];
    }
    return result;
}
- (void)moveFrom:(NSInteger)a to:(NSInteger)b {
    AFSeries *s = _series[a]; [_series removeObjectAtIndex:a]; [_series insertObject:s atIndex:b]; [self save];
}
- (void)markSeen:(AFSeries *)s items:(NSArray *)items {
    [self setSeen:items for:s]; s.newCount = 0; [self save];
}
- (void)releaseCachedResults {
    // Evict only after queued writes finish, and keep results replaced meanwhile.
#ifndef GNUSTEP
    NSDictionary *snapshot = [_cache copy];
    dispatch_async(_io, ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            for (NSString *key in snapshot)
                if (self->_cache[key]==snapshot[key]) [self->_cache removeObjectForKey:key];
        });
    });
#endif
}
- (NSArray *)backupRows {
#ifndef GNUSTEP
    dispatch_sync(_io, ^{});
#endif
    NSMutableArray *rows = [NSMutableArray array];
    for (AFSeries *entry in _series) [rows addObject:entry.dictionary];
    return rows;
}
- (void)reloadBackupRows:(NSArray *)rows {
    [_cache removeAllObjects];
    [_series removeAllObjects];
    for (NSDictionary *d in rows) [_series addObject:[[AFSeries alloc] initWithDictionary:d]];
}
- (void)refresh:(AFSeries *)s completion:(void (^)(NSArray *, NSError *))done {
    if (s.savedTorrent) { if (done) done(@[s.torrentItem],nil); return; }
    if (![TFProviderManager shared].sources.enabledIDs.count) {
        if (done) done(nil, [NSError errorWithDomain:@"TorrentFeed" code:3 userInfo:
            @{NSLocalizedDescriptionKey: @"Enable a source in Settings to refresh."}]);
        return;
    }
    NSArray *sources = s.sourceIDs;
    NSString *asked = [NSString stringWithFormat:@"%@|%@|%@", [s fullQuery], s.category, s.filter];
    NSDictionary *options = @{@"nyaa": @{@"category":s.category, @"filter":s.filter}};
    [[TFProviderManager shared] search:[s fullQuery] sourceIDs:s.sourceIDs options:options completion:^(NSArray *items, NSError *error, NSDictionary *responses) {
        NSString *now = [NSString stringWithFormat:@"%@|%@|%@", [s fullQuery], s.category, s.filter];
        if ([self->_series indexOfObjectIdenticalTo:s] != NSNotFound && [sources isEqual:s.sourceIDs] && [asked isEqualToString:now]) {   // not deleted or edited meanwhile
            if (items) {
                items = TFRefreshedItems(items, [self itemsFor:s], responses);
                BOOL first = !s.baseline;          // saved while offline: today's list is the starting point
                if (first) { [self setSeen:items for:s]; if (!s.baseline) s.baseline = [NSDate date]; }
                [self applyItems:items to:s];
            } else s.lastError = AFExplain(error);
            [self save];
        }
        if (done) done(items, error);
    }];
}
- (void)refreshAll:(void (^)(NSInteger))done {
    if (_refreshing) { if (done) done(0); return; }
    _refreshing = YES;
    [self next:[self searches] at:0 failed:0 done:done];
}
// One at a time with a short pause, to stay polite to the site.
- (void)next:(NSArray *)list at:(NSUInteger)i failed:(NSInteger)failed done:(void (^)(NSInteger))done {
    if (![TFProviderManager shared].sources.enabledIDs.count) {
        _refreshing = NO;
        if (done) done(0);
        return;
    }
    if (i >= list.count) {
        _refreshing = NO;
        if (list.count && failed < (NSInteger)list.count) [[NSUserDefaults standardUserDefaults] setObject:[NSDate date] forKey:@"lastRefreshAll"];
        if (!_isolated) [[NSNotificationCenter defaultCenter] postNotificationName:AFStoreChanged object:self];
        if (done) done(failed);
        return;
    }
    if ([_series indexOfObjectIdenticalTo:list[i]] == NSNotFound) { [self next:list at:i + 1 failed:failed done:done]; return; }
    [self refresh:list[i] completion:^(NSArray *items, NSError *error) {
        BOOL offline = [error.domain isEqualToString:NSURLErrorDomain] && error.code == NSURLErrorNotConnectedToInternet;
        NSUInteger n = offline ? list.count : i + 1;       // no point in trying the rest
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self next:list at:n failed:offline ? (NSInteger)list.count : failed + (error ? 1 : 0) done:done];
        });
    }];
}
- (void)refreshIfOld {
    NSUserDefaults *u = [NSUserDefaults standardUserDefaults];
    if ([u objectForKey:@"autoRefresh"] && ![u boolForKey:@"autoRefresh"]) return;
    NSDate *last = [u objectForKey:@"lastRefreshAll"];
    if (self.searches.count && (!last || fabs([last timeIntervalSinceNow]) > 15 * 60)) [self refreshAll:nil];
}
// Use a separate directory and wait for queued writes before simulating a restart.
+ (NSString *)followingReport {
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSProcessInfo processInfo] globallyUniqueString]];
    AFStore *store = [[AFStore alloc] initWithDirectory:dir];
    AFSeries *search = [AFSeries new]; search.query = @"Example"; search.name = @"Example";
    [store add:search items:nil];
    AFItem *item = [AFItem new]; item.title = @"Example S01 Complete";
    item.infoHash = @"0123456789abcdef0123456789abcdef01234567";
    item.originalMagnet = [item.magnet stringByAppendingString:@"&tr=udp%3A%2F%2Fexample.invalid"];
    item.sourceID = @"yts";
    NSInteger passed = [store saveTorrent:item] ? 1 : 0;
    if (![store saveTorrent:item] && store.series.count == 2) passed++;
    [store updateEntries:store.series favorite:@(YES) pinned:nil];
    [store updateEntries:@[store.series.firstObject] favorite:nil pinned:@(YES)];
    [store rename:store.series.firstObject name:@"Season one"];
    [store rename:search name:@"My show"];
    dispatch_sync(store->_io, ^{});
    store = [[AFStore alloc] initWithDirectory:dir];
    AFSeries *entry = store.series.firstObject, *other = store.series.lastObject;
    if ([entry.name isEqual:@"Season one"] && [entry.torrentItem.title isEqual:item.title]) passed++;
    if ([entry.torrentItem.magnet isEqual:item.magnet]) passed++;
    if ([other.name isEqual:@"My show"] && [other.query isEqual:@"Example"]) passed++;
    if (store.searches.count == 1 && store.searches.firstObject == other && !store.totalNew) passed++;
    if ([[store followingHashes] containsObject:item.infoHash]) passed++;
    if (entry.favorite && other.favorite && entry.pinned && !other.pinned) passed++;
    if ([entry.sectionName isEqual:@"Series"] && [other.sectionName isEqual:@"Saved searches"]) passed++;
    if ([[store followingSections:@"EXAMPLE" favorites:YES sort:0] count] == 2) passed++;
    if ([[store followingSections:@"Season one" favorites:NO sort:0] count] == 1) passed++;
    [store setDisplayType:1 forEntry:entry];
    dispatch_sync(store->_io, ^{});
    store = [[AFStore alloc] initWithDirectory:dir];
    entry = store.series.firstObject;
    if ([entry.sectionName isEqual:@"Movies"]) passed++;
    [store updateEntries:@[entry] favorite:@(NO) pinned:nil];
    if ([[store followingSections:@"" favorites:YES sort:0] count] == 1) passed++;
    if (entry.savedTorrent) {
        [store remove:entry];
        dispatch_sync(store->_io, ^{});
        store = [[AFStore alloc] initWithDirectory:dir];
        if (store.series.count == 1 && ![store.series.firstObject savedTorrent]) passed++;
    }
    if (![store followingHashes].count) passed++;
    [store setItems:@[item] for:store.series.firstObject];
    dispatch_sync(store->_io, ^{});
    store = [[AFStore alloc] initWithDirectory:dir];
    if ([[store followingHashes] containsObject:item.infoHash]) passed++;
    [store setItems:@[] for:store.series.firstObject];
    if (![store followingHashes].count) passed++;
    dispatch_sync(store->_io, ^{});
    AFSeries *extra = [AFSeries new]; extra.name = @"Alpha"; extra.query = @"alpha";
    [store add:extra items:nil];
    NSArray *sorted = [[[store followingSections:@"" favorites:NO sort:1] firstObject] objectForKey:@"entries"];
    if (sorted.firstObject == extra) passed++;
    [store updateEntries:@[store.series.lastObject] favorite:nil pinned:@(YES)];
    sorted = [[[store followingSections:@"" favorites:NO sort:1] firstObject] objectForKey:@"entries"];
    if (sorted.lastObject == extra && store.series.firstObject == extra) passed++;
    [store removeEntries:store.series];
    if (!store.series.count) passed++;
    dispatch_sync(store->_io, ^{});
    [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
    return [NSString stringWithFormat:@"Following %@ | %ld/20 local checks\n",passed == 20 ? @"PASS" : @"FAIL",(long)passed];
}
+ (NSString *)homeReport {
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSProcessInfo processInfo] globallyUniqueString]];
    AFStore *store = [[AFStore alloc] initWithDirectory:dir];
    NSString *path = [dir stringByAppendingPathComponent:@"watch.plist"];
    AFHistory *history = [[AFHistory alloc] initWithPath:path];
    NSInteger passed = 0;
    if (!TFHomeRows(store,history,nil,nil).count) passed++;
    NSArray *order = TFHomeOrder(@[@"Favorites",@"Favorites",@"Unknown"]);
    if (order.count==5 && [order.firstObject isEqual:@"Favorites"]) passed++;
    AFItem *pack = [AFItem new];
    pack.infoHash = @"1234567890123456789012345678901234567890";
    pack.title = @"Example S01 Complete"; pack.sourceID = @"nyaa";
    [store saveTorrent:pack];
    [store updateEntries:store.series favorite:@(YES) pinned:nil];
    NSString *hash = pack.infoHash;
    [history opened:pack.magnet title:pack.title at:[NSDate date]];
    [history torrent:hash title:pack.title videos:3];
    NSArray *files = @[@{@"name":@"Example.S01E01.mkv",@"index":@7},@{@"name":@"Example.S01E02.mkv",@"index":@3},@{@"name":@"Example.S01E03.mkv",@"index":@11}];
    [history registerFiles:files hash:hash];
    [history torrent:hash file:7 name:@"Example.S01E01.mkv"];
    [history torrent:hash file:7 position:50 length:100];
    [history save];
    AFSeries *show = [AFSeries new];
    show.name = @"Spy x Family Henshū Saison 3 1080p.MULTI.VF/VOSTFR.x264"; show.query = @"original terms";
    [store add:show items:nil];
    if ([show.displayName isEqual:@"Spy x Family Henshū · S03"] && [show.query isEqual:@"original terms"]) passed++;
    [store rename:show name:@"My show 1080p"];
    if ([show.displayName isEqual:@"My show 1080p"]) passed++;
    AFItem *episode = [AFItem new]; episode.title = @"Orbit S02E01 720p";
    episode.infoHash = @"abcdef0123456789abcdef0123456789abcdef01"; episode.date = [NSDate date]; episode.sourceID = @"nyaa";
    show.addedAt = [NSDate dateWithTimeIntervalSinceNow:10];
    [store applyItems:@[episode] to:show];
    [store save];
    dispatch_sync(store->_io, ^{});
    store = [[AFStore alloc] initWithDirectory:dir];
    history = [[AFHistory alloc] initWithPath:path];
    NSArray *rows = TFHomeRows(store,history,order,nil);
    if (rows.count==5 && [[[rows firstObject] objectForKey:@"name"] isEqual:@"Favorites"]) passed++;
    NSMutableDictionary *all = [NSMutableDictionary dictionary];
    for (NSDictionary *row in rows) [all setObject:[row objectForKey:@"cards"] forKey:[row objectForKey:@"name"]];
    NSDictionary *resume = [[all objectForKey:@"Continue watching"] firstObject];
    if ([[resume objectForKey:@"file"] isEqual:@7] && [[resume objectForKey:@"progress"] doubleValue]==0.5) passed++;
    NSArray *next = [all objectForKey:@"Next episodes"];
    if (next.count==2 && [[next valueForKey:@"file"] containsObject:@3]) passed++;
    if ([[[all objectForKey:@"New releases"] firstObject] objectForKey:@"item"] && store.totalNew==1) passed++;
    if ([[[[all objectForKey:@"Recently added"] firstObject] objectForKey:@"title"] isEqual:@"My show 1080p"]) passed++;
    if (TFHomeRows(store,history,nil,@[@"Favorites",@"Recently added"]).count==3) passed++;
    if (!TFHomeRows(store,history,nil,order).count) passed++;
    [history markFiles:files hash:hash watched:YES];
    if (TFHomeRows(store,history,nil,@[@"Recently added",@"Favorites",@"Next episodes",@"New releases"]).count==0) passed++;
    AFSeries *reloaded = store.searches.firstObject;
    [store markSeen:reloaded items:[store itemsFor:reloaded]];
    if (!TFHomeRows(store,history,nil,@[@"Recently added",@"Favorites",@"Next episodes",@"Continue watching"]).count) passed++;
    if ([[[store followingSections:@"original terms" favorites:NO sort:0] firstObject] objectForKey:@"entries"]) passed++;
    if (store.series.count==2 && reloaded.addedAt && reloaded.customName) passed++;
    // Round-trip real model records in the isolated Home fixture.
    [history markFiles:@[files.firstObject] hash:hash watched:NO];
    [history torrent:hash file:7 position:50 length:100];
    [history save];
    NSMutableDictionary *snapshot = [history.backupHistory mutableCopy];
    [snapshot addEntriesFromDictionary:@{@"format":@"TorrentFeed",@"version":@1,@"created":[NSDate date],
        @"following":store.backupRows,@"settings":@{@"TFInterfaceLanguage":@"pt-BR",@"TFAccentRGB":@14434888}}];
    NSDictionary *decoded = TFDecodeBackup(TFEncodeBackup(snapshot));
    if (decoded) {
        [store reloadBackupRows:[decoded objectForKey:@"following"]];
        [history reloadBackupHistory:decoded];
        if (store.series.count==2 && [[store.searches.firstObject name] isEqual:@"My show 1080p"] &&
            [[history filesFor:hash] count]==3 && [[history find:hash] resumeAt:7]==50 && [history watchedCount:hash]==2) passed++;
    }
    // Same episode, two releases with different file indexes and positions.
    NSDate *later = [NSDate dateWithTimeIntervalSinceNow:60];
    NSString *identity = nil;
    NSString *label = TFVideoTitle(@"Example 1x01 1080p",nil,&identity);
    if ([label isEqual:[resume objectForKey:@"title"]] && [identity isEqual:[resume objectForKey:@"identity"]]) passed++;
    NSDictionary *alternate = @{@"identity":identity ?: @"?",@"date":later,@"file":@2,@"progress":@0.22,@"item":episode};
    NSArray *pair = @[resume ?: @{},alternate];
    NSArray *visible = resume ? TFVisibleResume(pair,nil) : nil;
    if (visible.count==1 && visible.firstObject==alternate) passed++;
    if (resume && !TFVisibleResume(pair,@{identity ?: @"?":later}).count) passed++;
    if (resume && TFVisibleResume(pair,@{identity ?: @"?":[resume objectForKey:@"date"]}).firstObject==alternate) passed++;
    dispatch_sync(store->_io, ^{});
    [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
    return [NSString stringWithFormat:@"Home %@ | %ld/20 local checks\n",passed==20 ? @"PASS" : @"FAIL",(long)passed];
}
@end
