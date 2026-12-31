#import "TFProvider.h"
#import <Block.h>

// Manual replies exercise the real coordinator without depending on network timing.
@interface StubSource : NSObject <TFProvider,TFCancellable> {
    NSString *_key;
    TFProviderCompletion _reply;
@public
    BOOL cancelled;
    NSUInteger starts;
}
- (instancetype)initWithKey:(NSString *)key;
- (void)reply:(NSArray *)items;
@end

@implementation StubSource
- (instancetype)initWithKey:(NSString *)key {
    if ((self = [super init])) _key = key;
    return self;
}
- (NSString *)identifier { return _key; }
- (NSString *)name { return _key; }
- (NSString *)host { return @"example.org"; }
- (NSString *)testQuery { return @"test"; }
- (void)cancel { cancelled = YES; }
- (id<TFCancellable>)search:(NSString *)q options:(NSDictionary *)options completion:(TFProviderCompletion)done {
    starts++;
    if (_reply) Block_release(_reply);
    _reply = Block_copy(done);
    return self;
}
- (void)reply:(NSArray *)items {
    TFResponse *response = [TFResponse new];
    response.items = items;
    if (!items) response.error = [NSError errorWithDomain:_key code:403 userInfo:nil];
    _reply(response);
}
@end

static void testProviders(void) {
    StubSource *a = [[StubSource alloc] initWithKey:@"a"], *b = [[StubSource alloc] initWithKey:@"b"];
    StubSource *c = [[StubSource alloc] initWithKey:@"c"], *d = [[StubSource alloc] initWithKey:@"d"];
    NSArray *list = @[a,a,b,c,d];
    __block int finished = 0;
    TFSearchCoordinator *search = [[TFSearchCoordinator alloc] initWithProviders:list];
    [search start:@"test" options:@{} completion:^(NSArray *items, NSError *error, NSDictionary *map) {
        finished++;
        OK(!error && items.count == 2 && map.count == 4);
        EQ([[items firstObject] sourceID], @"a");
        EQ([[items lastObject] sourceID], @"c");
        OK([(TFResponse *)[map objectForKey:@"b"] error].code == 403);
    }];
    OK(a->starts == 1 && b->starts && c->starts && !d->starts);
    [c reply:@[[AFItem new]]];
    OK(d->starts == 1);
    [b reply:nil]; [d reply:@[]]; [c reply:nil];
    OK(!finished);
    [a reply:@[[AFItem new]]]; [a reply:nil];
    OK(finished == 1);
    search = [[TFSearchCoordinator alloc] initWithProviders:list];
    [search start:@"cancel" options:@{} completion:^(NSArray *items, NSError *error, NSDictionary *map) { finished++; }];
    [search cancel]; [search cancel]; [a reply:@[]]; [b reply:nil];
    OK(finished == 1 && a->cancelled && b->cancelled && c->cancelled && d->starts == 1);
    search = [[TFSearchCoordinator alloc] initWithProviders:@[a]];
    [search start:@"error" options:@{} completion:^(NSArray *items, NSError *error, NSDictionary *map) {
        finished++; OK(!items && error.code == 403);
    }];
    [a reply:nil]; OK(finished == 2);
    search = [[TFSearchCoordinator alloc] initWithProviders:@[a]];
    [search start:@"empty" options:@{} completion:^(NSArray *items, NSError *error, NSDictionary *map) {
        finished++; OK(items && items.count == 0 && !error);
    }];
    [a reply:@[]]; OK(finished == 3);
}

static void testSourcePreferences(void) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults removeObjectForKey:@"disabledSourceIDs"];
    [defaults removeObjectForKey:@"searchSourceIDs"];
    NSArray *ids = @[@"a", @"b", @"c"];
    TFSourcePreferences *s = [[TFSourcePreferences alloc] initWithIDs:ids defaults:defaults];
    OK(s.usesAll && [s.selectedIDs isEqual:ids]);
    [s setEnabled:NO source:@"b"];
    OK([s.selectedIDs isEqual:(@[@"a", @"c"])]);
    OK(![s selectIDs:@[]] && ![s selectIDs:@[@"b"]] && s.usesAll);
    OK([s selectIDs:@[@"c"]] && !s.usesAll);
    [s setEnabled:NO source:@"c"];
    OK(!s.selectedIDs.count && s.enabledIDs.count == 1);
    [s setEnabled:YES source:@"c"];
    OK([s.selectedIDs isEqual:@[@"c"]]);
    NSArray *pair = @[@"c", @"a", @"a"];
    OK([s selectIDs:pair]);
    TFSourcePreferences *again = [[TFSourcePreferences alloc] initWithIDs:@[@"b",@"a",@"c",@"d"] defaults:defaults];
    OK(!again.usesAll && [again.selectedIDs isEqual:(@[@"a", @"c"])]);
    OK(![again.enabledIDs containsObject:@"b"]);
    OK([again selectIDs:nil] && again.usesAll && again.selectedIDs.count == 3);
    for (NSString *key in again.enabledIDs) [again setEnabled:NO source:key];
    OK(!again.enabledIDs.count && !again.selectedIDs.count && ![again selectIDs:nil]);
    [again setEnabled:YES source:@"b"];
    OK([again.selectedIDs isEqual:@[@"b"]]);
    [defaults removeObjectForKey:@"disabledSourceIDs"];
    [defaults removeObjectForKey:@"searchSourceIDs"];
}

#import "TFJSON.h"
#import "AFHistory.h"
static NSData *JSON(id x) { return [NSJSONSerialization dataWithJSONObject:x options:0 error:NULL]; }
static void testAdapters(void) {
    NSString *hash = @"0123456789abcdef0123456789abcdef01234567";
    NSString *magnet = [@"magnet:?xt=urn:btih:" stringByAppendingString:hash];
    NSDictionary *version = @{@"hash":hash.uppercaseString, @"quality":@"1080p", @"video_codec":@"x265", @"bit_depth":@"10", @"size_bytes":@"4294967296", @"seeds":@42};
    NSDictionary *movie = @{@"title_long":@"Example (2021)", @"torrents":@[version, @{@"hash":[NSNull null]}]};
    NSData *data = JSON(@{@"status":@"ok", @"data":@{@"movies":@[movie]}});
    AFItem *y = [TFReadReleases(@"yts",data,@"Example 2021 1080p") firstObject];
    EQ(y.infoHash, hash); EQ(AFMagnetHash(y.magnet),hash); EQ(y.incompatibility,@"HEVC");
    OK(y.sizeBytes == 4294967296.0 && y.seeders == 42);
    OK(!TFReadReleases(@"yts",data,@"Example 720p").count);
    OK([TFSearchURL(@"yts",@"Example 2021 1080p",nil) rangeOfString:@"query_term=Example&"].location!=NSNotFound);
    NSArray *shows = @[@{@"show":@{@"name":@"Example", @"premiered":@"1999-01-01", @"externals":@{@"imdb":@"tt1234567"}}},
                       @{@"show":@{@"name":@"Example", @"premiered":@"2021-01-01", @"externals":@{@"imdb":@"tt0001234"}}}];
    EQ(TFShowID(JSON(shows),@"Example 2021 S01E02"),@"tt0001234");
    EQ(TFShowID(JSON(shows),@"Unrelated"),@"");
    OK([TFSearchURL(@"eztv",@"tt0001234",nil) rangeOfString:@"imdb_id=0001234"].location!=NSNotFound);
    NSDictionary *episode = @{@"title":@"Example S01E02 1080p", @"magnet_url":magnet, @"date_released_unix":@1718441309, @"seeds":@"11"};
    data=JSON(@{@"torrents":@[episode]});
    AFItem *e = [TFReadReleases(@"eztv",data,@"Example S01") firstObject];
    EQ(e.originalMagnet,magnet); OK(e.seeders==11 && e.date.timeIntervalSince1970==1718441309);
    OK(!TFReadReleases(@"eztv",data,@"Example S01E03").count);
    OK(TFReadReleases(@"eztv", JSON(@{@"torrents_count":@0}),@"Example")!=nil);
    OK(!TFReadReleases(@"knaben", data, @"Example"));
    OK(!TFReadReleases(@"yts", [@"<html>" dataUsingEncoding:4],@"Example"));
    NSDictionary *hit = @{@"title":@"Example 720p", @"magnetUrl":magnet, @"date":@"2010-11-01T06:29:46+00:00", @"bytes":@1048576, @"seeders":@4};
    data=JSON(@{@"hits":@[hit]});
    AFItem *k = [TFReadReleases(@"knaben",data,@"Example") firstObject];
    EQ(k.infoHash,hash); OK(k.date && k.seeders==4 && k.sizeBytes==1048576);
    OK(!TFReadReleases(@"knaben",data,@"Example -720p").count);
    TFResponse *empty = [TFResponse new], *failed = [TFResponse new];
    empty.items = @[];
    NSArray *updated = TFRefreshedItems(@[e],@[y,k],@{@"yts":empty,@"knaben":failed});
    OK(updated.count==1 && [[[updated firstObject] providersForItem] isEqual:(@[@"eztv",@"knaben"])]);
    OK(TFRefreshedItems(@[],@[y],@{}).count==1);
}

static void testDiagnostics(void) {
    TFResponse *r = [TFResponse new];
    r.status = 200;
    EQ([r diagnosticOutcomeFor:@"x" details:NULL], @"FAIL");
    r.items = @[];
    EQ([r diagnosticOutcomeFor:@"x" details:NULL], @"EMPTY");
    AFItem *a = [AFItem new];
    a.infoHash = @"0123456789012345678901234567890123456789";
    a.sourceID = @"x";
    a.title = @"Private title";
    r.items = @[a];
    EQ([r diagnosticOutcomeFor:@"x" details:NULL], @"FAIL");
    a.date = [NSDate date];
    NSString *details = nil;
    EQ([r diagnosticOutcomeFor:@"x" details:&details], @"PASS");
    OK([details rangeOfString:a.title].location == NSNotFound);
    OK([details rangeOfString:a.infoHash].location == NSNotFound);
    EQ([r diagnosticOutcomeFor:@"y" details:NULL], @"FAIL");
    r.status = 403;
    EQ([r diagnosticOutcomeFor:@"x" details:NULL], @"FAIL");
    r.status = 200;
    AFItem *b = [AFItem itemWithDictionary:[a dictionary]];
    b.originalMagnet = @"magnet:?xt=urn:btih:1123456789012345678901234567890123456789";
    r.items = @[a,b];
    EQ([r diagnosticOutcomeFor:@"x" details:NULL], @"PARTIAL");
    r.items = @[b];
    EQ([r diagnosticOutcomeFor:@"x" details:NULL], @"FAIL");
    r.error = [NSError errorWithDomain:NSURLErrorDomain code:-1001 userInfo:nil];
    r.items = @[];
    EQ([r diagnosticOutcomeFor:@"x" details:NULL], @"FAIL");
}

static void testNetworkPolicy(void) {
    NSString *url = @"https://eztv.wf/api/get-torrents?imdb_id=6048596&limit=100&page=1";
    NSString *mirror = @"https://eztvx.to/api/get-torrents?imdb_id=6048596&limit=100&page=1";
    NSError *timeout = [NSError errorWithDomain:NSURLErrorDomain code:-1001 userInfo:nil];
    EQ(TFRetryAddress(url, timeout, 0, 1), mirror);
    OK(!TFRetryAddress(mirror, timeout, 0, 2));
    EQ(TFRetryAddress(@"https://nyaa.si/", timeout, 0, 1), @"https://nyaa.si/");
    EQ(TFRetryAddress(url, nil, 502, 1), mirror);
    EQ(TFRetryAddress(url, nil, 504, 1), mirror);
    for (NSNumber *n in @[@200,@401,@403,@429,@503])
        OK(!TFRetryAddress(url, nil, n.integerValue, 1));
    for (NSNumber *n in @[@(-999),@(-1009),@(-1200),@(-1202)]) {
        NSError *e = [NSError errorWithDomain:NSURLErrorDomain code:n.integerValue userInfo:nil];
        OK(!TFRetryAddress(url, e, 0, 1));
    }
    EQ(TFNetworkStage(nil, 403), @"HTTP");
    EQ(TFNetworkStage(timeout, 0), @"timeout (phase unknown)");
    EQ(TFNetworkStage([NSError errorWithDomain:NSURLErrorDomain code:-1003 userInfo:nil],0), @"DNS");
    EQ(TFNetworkStage([NSError errorWithDomain:NSURLErrorDomain code:-1004 userInfo:nil],0), @"TCP");
    EQ(TFNetworkStage([NSError errorWithDomain:NSURLErrorDomain code:-1202 userInfo:nil],0), @"TLS");
    NSString *log = @"PASS YTS | ok\nFAIL EZTV | bad\nFinished | PASS 1 | FAIL 1";
    OK(TFLastTestFailed(log, @"EZTV"));
    OK(!TFLastTestFailed(log, @"YTS"));
    OK(!TFLastTestFailed(log, @"EZ"));
    OK(!TFLastTestFailed([log stringByAppendingString:@"\nPASS EZTV | ok"], @"EZTV"));
}

static void testProgress(void) {
    StubSource *a = [[StubSource alloc] initWithKey:@"a"], *b = [[StubSource alloc] initWithKey:@"b"];
    StubSource *c = [[StubSource alloc] initWithKey:@"c"];
    AFItem *x = [AFItem new], *y = [AFItem new];
    x.infoHash = @"abcdef0123456789abcdef0123456789abcdef01";
    y.infoHash = x.infoHash.uppercaseString;
    x.title = @"First"; y.title = @"Alternate";
    y.seeders = 9;
    __block int partial = 0, finals = 0;
    __block AFItem *row = nil;
    TFSearchCoordinator *search = [[TFSearchCoordinator alloc] initWithProviders:@[a,b,c]];
    TFSearchCompletion progress = ^(NSArray *items, NSError *error, NSDictionary *responses) {
        partial++;
        OK(!error && responses.count == partial && items.count == 1);
        EQ([[items firstObject] title], @"Alternate");
    };
    TFSearchCompletion done = ^(NSArray *items, NSError *error, NSDictionary *responses) {
        finals++;
        OK(partial == 2 && !error && responses.count == 3 && items.count == 1);
        row = [items firstObject];
    };
    [search start:@"test" options:@{} progress:progress completion:done];
    [b reply:@[y]]; OK(partial == 1 && !finals);
    [c reply:nil]; OK(partial == 2 && !finals);
    [a reply:@[x]]; OK(finals == 1 && row.seeders == 9 && x.seeders == 0);
    EQ(row.title, @"First");
    OK([row.providersForItem isEqual:(@[@"a",@"b"])] && y.providersForItem.count==1);
    AFItem *saved = [AFItem itemWithDictionary:row.dictionary];
    OK([saved.providersForItem isEqual:row.providersForItem]);
    TFResponse *empty = [TFResponse new]; empty.items = @[];
    AFItem *cached = [TFRefreshedItems(@[],@[saved],@{@"a":empty}) firstObject];
    EQ(cached.sourceID, @"b"); OK(cached.providersForItem.count == 1);
    OK(!TFRefreshedItems(@[],@[saved],(@{@"a":empty,@"b":empty})).count);
    OK(TFMergeItems((@[[AFItem new],[AFItem new]])).count == 2);
    NSString *report = TFMergeReport(@[x,y]);
    OK([report rangeOfString:@"Batch merge PASS | raw 2 | unique 1 | duplicates removed 1 | multiple sources 1"].location != NSNotFound);
    OK([report rangeOfString:@"Duplicate control PASS"].location != NSNotFound);
    OK([report rangeOfString:x.infoHash].location == NSNotFound);
    search = [[TFSearchCoordinator alloc] initWithProviders:@[a,b]];
    partial = 0;
    [search start:@"cancel" options:@{} progress:progress completion:done];
    [b reply:@[y]]; [search cancel]; [a reply:@[x]];
    OK(partial == 1 && finals == 1);
}

static void testStageSix(void) {
    NSString *hash = @"0123456789abcdef0123456789abcdef01234567";
    NSDictionary *entry = @{@"info_hash":hash.uppercaseString,@"name":@"Example 1080p",@"size":@"1048576",
        @"seeders":@"12",@"leechers":@3,@"category":@"207",@"added":@"1700000000"};
    NSData *bay = JSON(@[entry]);
    AFItem *a = [TFReadReleases(@"tpb",bay,@"Example") firstObject];
    EQ(a.infoHash,hash); EQ(AFMagnetHash(a.magnet),hash);
    OK(a.seeders==12 && a.leechers==3 && a.date.timeIntervalSince1970==1700000000);
    OK(!TFReadReleases(@"tpb",bay,@"Example -1080p").count);
    NSData *none = JSON(@[@{@"id":@"0",@"info_hash":@"0000000000000000000000000000000000000000"}]);
    OK([TFReadReleases(@"tpb",none,@"test") isEqual:@[]]);
    EQ(TFSearchURL(@"tpb",@"A & B -x",nil),@"https://apibay.org/q.php?q=A%20%26%20B&cat=200");
    EQ(TFSearchURL(@"tgx",@"1080p",nil),@"https://torrentgalaxy.one/get-posts/?keywords=1080p");
    EQ(TFSearchURL(@"tosho",@"A.B",nil),@"https://animetosho.org/search?q=A.B");
    NSString *g = [NSString stringWithFormat:@"<div class=\"tgxtablerow txlight\"><a class=\"txlight\" title=\"A &amp; B\"></a><a href=\"magnet:?xt=urn:btih:%@&amp;dn=Example\"></a><span title=\"Seeders/Leechers\">[<font color=\"green\"><b>17</b></font>]</span><small class=\"added-date\">02/01/25 00:00</small></div>",hash];
    AFItem *b = [TFReadReleases(@"tgx",[g dataUsingEncoding:4],@"A") firstObject];
    EQ(b.title,@"A & B"); EQ(AFMagnetHash(b.magnet),hash);
    OK(b.date.timeIntervalSince1970==1735776000 && b.seeders==17);
    OK(TFMergeItems((@[a,b])).count==1);
    NSString *t = @"<div class=\"home_list_entry alt\"><div title=\"Date/time submitted: 02/01/2025 00:00\"></div><div class=\"link\"><a href=\"https://animetosho.org/view/sample\">Sample</a></div><a href=\"magnet:?xt=urn:btih:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAB&amp;tr=example\"></a><span title=\"Seeders: 7 / Leechers: 2\"></span></div>";
    AFItem *c = [TFReadReleases(@"tosho",[t dataUsingEncoding:4],@"Sample") firstObject];
    EQ(c.title,@"Sample"); EQ(c.infoHash,@"0000000000000000000000000000000000000001");
    OK(c.date.timeIntervalSince1970==1735776000 && c.seeders==7 && c.leechers==2);
    OK([TFReadReleases(@"tosho", [@"No items found!" dataUsingEncoding:4],@"x") isEqual:@[]]);
    OK([TFReadReleases(@"tgx", [@">0 results for <b>" dataUsingEncoding:4],@"x") isEqual:@[]]);
    for (NSString *source in @[@"tpb",@"tgx",@"tosho"])
        OK(!TFReadReleases(source, [@"<title>Just a moment...</title>" dataUsingEncoding:4],@"x"));
}

static void testStageSeven(void) {
    NSString *hash = @"0123456789abcdef0123456789abcdef01234567";
    NSString *feed = [NSString stringWithFormat:
        @"<rss xmlns:torznab=\"http://torznab.com/schemas/2015/feed\"><channel><item>"
        "<title>Sample &amp; Test</title><link>magnet:?xt=urn:btih:%@&amp;dn=Sample</link>"
        "<pubDate>Wed, 01 Jan 2025 00:00:00 +0000</pubDate><size>1048576</size>"
        "<torznab:attr name=\"seeders\" value=\"15\"/><torznab:attr name=\"leechers\" value=\"3\"/>"
        "<torznab:attr name=\"infohash\" value=\"%@\"/></item></channel></rss>", hash, hash.uppercaseString];
    AFItem *n = [TFReadReleases(@"neko",[feed dataUsingEncoding:4],@"Sample") firstObject];
    EQ(n.title,@"Sample & Test"); EQ(n.infoHash,hash);
    OK(n.seeders == 15 && n.leechers == 3 && n.date.timeIntervalSince1970 == 1735689600);
    NSString *bad = [feed stringByReplacingOccurrencesOfString:hash.uppercaseString withString:@"invalid"];
    OK(!TFReadReleases(@"neko",[bad dataUsingEncoding:4],@"Sample"));
    OK(!TFReadReleases(@"neko",[[feed substringToIndex:feed.length-6] dataUsingEncoding:4],@"Sample"));
    OK([TFReadReleases(@"neko",[@"<rss><channel/></rss>" dataUsingEncoding:4],@"Test") isEqual:@[]]);
    NSString *html = [NSString stringWithFormat:
        @"<tr class=\"tum\"><td>01&nbsp;Янв&nbsp;25</td><td><a href=\"magnet:?xt=urn:btih:%@\"></a>"
        "<a href=\"/torrent/1/test\">Пример / Sample </a></td><td align=\"right\">2&nbsp;GB</td>"
        "<td><img alt=\"S\" />&nbsp;8</span><span class=\"red\">&nbsp;2</span></td></tr>",hash];
    AFItem *r = [TFReadReleases(@"rutor",[html dataUsingEncoding:4],@"Sample") firstObject];
    EQ(r.title,@"Пример / Sample"); EQ(r.sizeText,@"2 GB");
    OK(r.seeders==8 && r.leechers==2 && r.date.timeIntervalSince1970==1735689600);
    OK([TFReadReleases(@"rutor",[html dataUsingEncoding:4],@"Sample -Пример") isEqual:@[]]);
    OK([TFReadReleases(@"rutor",[@"Результатов поиска 0 (max. 2000)" dataUsingEncoding:4],@"Test") isEqual:@[]]);
    OK(!TFReadReleases(@"rutor",[@"<title>Just a moment...</title>" dataUsingEncoding:4],@"Test"));
    EQ(TFSearchURL(@"rutor",@"A / B",nil),@"https://rutor.info/search/0/0/000/0/A%20%2F%20B");
    EQ(TFSearchURL(@"neko",@"A & B",nil),@"https://nekobt.to/api/torznab/api?t=search&q=A%20%26%20B&limit=50");
    if (r && n) OK(TFMergeItems((@[r,n])).count==1);
}

static void testAdvancedFilters(void) {
    NSString *report = TFAdvancedReport();
    printf("%s",report.UTF8String);
    OK([report hasPrefix:@"Advanced filters PASS"]);
    AFItem *i = [AFItem new];
    i.title = @"It.2x07.4K.H.265.Dual.Áudio.PTBR";
    i.languageTag = @"en";
    AFItemFilter *f = [AFItemFilter new];
    NSArray *items = @[[AFItem itemWithDictionary:i.dictionary]];
    f.advanced = @{@"season":@2,@"episode":@7,@"resolution":@"2160p",@"dual":@"Dual audio",
        @"language":@"PT-BR",@"codec":@"H.265",@"type":@"Series"};
    OK(AFFilterItems(items,f,[NSDate date]).count==1);
    f.advanced = @{@"language":@"English"};
    OK(AFFilterItems(items,f,[NSDate date]).count==1);
    f.advanced = @{@"language":@"Italian"};
    OK(!AFFilterItems(items,f,[NSDate date]).count);
    f.advanced = @{@"compatible":@"On"};
    for (NSString *t in @[@"4K",@"x265",@"AV1",@"1080p Hi10P",@"10-bit",@"VP9",@"HEVC"]) {
        i.title = t;
        OK(!AFFilterItems(@[i],f,[NSDate date]).count);
    }
    i.title = @"Example.S02E030.480p.AVC";
    f.advanced = @{@"episode":@3};
    OK(!AFFilterItems(@[i],f,[NSDate date]).count);
    f.advanced = @{@"resolution":@"480p",@"codec":@"H.264"};
    OK(AFFilterItems(@[i],f,[NSDate date]).count==1);
    f.advanced = @{@"max":@100};
    OK(!AFFilterItems(@[i],f,[NSDate date]).count);
    f.advanced = nil;
    OK(f.count==0 && AFFilterItems(@[i],f,[NSDate date]).count==1);
}

static void testGroupedAlternatives(void) {
    AFItem *x = [AFItem new], *y = [AFItem new];
    x.title = @"Orbit (2020) 1080p x264"; y.title = @"ORBIT.2020.720p.H264";
    x.infoHash = @"aaa"; y.infoHash = @"bbb";
    y.languageTag = @"en"; x.seeders = 12; y.seeders = 3;
    NSArray *input = @[x,y];
    TFReleaseGroup *group = TFReleaseGroups(input,@"English").firstObject;
    OK(group.releases.firstObject == y && group.releases.count == 2);
    OK([TFReleaseDetails(y) rangeOfString:@"English"].location != NSNotFound);
    AFItemFilter *f = [AFItemFilter new];
    f.advanced = @{@"resolution":@"1080p"};
    NSArray *filtered = AFFilterItems(input,f,[NSDate date]);
    TFReleaseGroup *single = TFReleaseGroups(filtered,@"English").firstObject;
    EQ(single.key,group.key);
    OK(single.releases.count == 1 && single.releases.firstObject == x);
    OK(input.firstObject == x && input.lastObject == y);
    x.title = y.title = @"Ambiguous";
    OK(TFReleaseGroups(input,nil).count == 2);
    x.title = @"Пример.S01E01"; y.title = @"Пример 1x01";
    OK(TFReleaseGroups(input,nil).count == 1);
    OK(!TFReleaseGroups(@[],nil).count);
}
