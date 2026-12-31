#import "AFHistory.h"
#import "AFCore.h"
NSString *const AFHistoryChanged = @"AFHistoryChanged";

NSString *AFClock(double seconds) {
    NSInteger s = seconds > 0 ? (NSInteger)seconds : 0;
    if (s >= 3600) return [NSString stringWithFormat:@"%ld:%02ld:%02ld", (long)(s / 3600), (long)(s / 60 % 60), (long)(s % 60)];
    return [NSString stringWithFormat:@"%ld:%02ld", (long)(s / 60), (long)(s % 60)];
}

#pragma mark Magnet links

static NSString *Param(NSString *magnet, NSString *key) {
    NSRange q = [magnet rangeOfString:@"?"];
    if (q.location == NSNotFound) return nil;
    for (NSString *p in [[magnet substringFromIndex:q.location + 1] componentsSeparatedByString:@"&"]) {
        NSRange e = [p rangeOfString:@"="];
        if (e.location != NSNotFound && [[p substringToIndex:e.location] caseInsensitiveCompare:key] == NSOrderedSame) return [p substringFromIndex:e.location + 1];
    }
    return nil;
}
NSString *AFMagnetHash(NSString *magnet) {
    NSString *x = [Param(magnet ?: @"", @"xt") stringByRemovingPercentEncoding];
    if (![[x lowercaseString] hasPrefix:@"urn:btih:"]) return nil;
    x = [[x substringFromIndex:9] lowercaseString];
    if (x.length == 40 && [x rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"] invertedSet]].location == NSNotFound) return x;
    if (x.length != 32) return nil;
    // The older form of the same number, with 32 letters.
    NSMutableString *out = [NSMutableString string];
    unsigned long long bits = 0; int n = 0;
    for (NSUInteger i = 0; i < 32; i++) {
        NSUInteger v = [@"abcdefghijklmnopqrstuvwxyz234567" rangeOfString:[x substringWithRange:NSMakeRange(i, 1)]].location;
        if (v == NSNotFound) return nil;
        bits = (bits << 5 | v) & 0xFFFF; n += 5;
        while (n >= 4) { n -= 4; [out appendFormat:@"%x", (unsigned)(bits >> n & 15)]; }
    }
    return out;
}
NSString *AFMagnetName(NSString *magnet) {
    return [[Param(magnet ?: @"", @"dn") stringByReplacingOccurrencesOfString:@"+" withString:@" "] stringByRemovingPercentEncoding];
}

#pragma mark One torrent

@implementation AFWatch
- (NSArray *)spot:(NSInteger)file { return [self.spots objectForKey:[NSString stringWithFormat:@"%ld", (long)file]]; }
- (double)positionOf:(NSInteger)file { return [[[self spot:file] firstObject] doubleValue]; }
- (double)lengthOf:(NSInteger)file { return [[[self spot:file] lastObject] doubleValue]; }
// The credits don't count: 5% from the end, five minutes at most.
- (BOOL)watched:(NSInteger)file {
    double l = [self lengthOf:file], rest = l * 0.05;
    return l > 0 && l - [self positionOf:file] <= (rest > 300 ? 300 : rest);
}
- (double)resumeAt:(NSInteger)file { double p = [self positionOf:file]; return p < 10 || [self watched:file] ? 0 : p; }
- (NSDictionary *)resumes {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (NSString *k in self.spots) {
        double p = [self resumeAt:[k integerValue]];
        if (p > 0) [d setObject:[NSNumber numberWithDouble:p] forKey:[NSNumber numberWithInteger:[k integerValue]]];
    }
    return d;
}
- (NSString *)spotText:(NSInteger)file {
    if ([self watched:file]) return @"Watched";
    double p = [self resumeAt:file], l = [self lengthOf:file];
    return p > 0 ? [NSString stringWithFormat:@"Stopped at %@ of %@", AFClock(p), AFClock(l)] : nil;
}
- (NSDictionary *)dictionary {
    return @{ @"hash": self.infoHash ?: @"", @"title": self.title ?: @"", @"magnet": self.magnet ?: @"", @"name": self.fileName ?: @"",
              @"date": self.date ?: [NSDate date], @"file": @(self.file), @"videos": @(self.videos), @"spots": self.spots };
}
+ (AFWatch *)watchWithDictionary:(NSDictionary *)d {
    if (![d isKindOfClass:[NSDictionary class]]) return nil;
    for (NSString *k in @[ @"hash", @"title", @"magnet", @"name" ]) if (![[d objectForKey:k] isKindOfClass:[NSString class]]) return nil;
    AFWatch *w = [AFWatch new];
    w.infoHash = [d objectForKey:@"hash"]; w.title = [d objectForKey:@"title"]; w.magnet = [d objectForKey:@"magnet"]; w.fileName = [d objectForKey:@"name"];
    w.date = [d objectForKey:@"date"]; w.file = [[d objectForKey:@"file"] integerValue]; w.videos = [[d objectForKey:@"videos"] integerValue];
    w.spots = [NSMutableDictionary dictionaryWithDictionary:[d objectForKey:@"spots"]];
    return w.infoHash.length == 40 && w.magnet.length ? w : nil;
}
@end

#pragma mark The list

@implementation AFHistory
+ (AFHistory *)shared {
    static AFHistory *h;
    if (!h) {
        NSString *dir = [[NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES) firstObject] stringByAppendingPathComponent:@"TorrentFeed"];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
        h = [[AFHistory alloc] initWithPath:[dir stringByAppendingPathComponent:@"history.plist"]];
    }
    return h;
}
- (instancetype)initWithPath:(NSString *)path {
    if ((self = [super init])) {
        _path = [path copy]; _list = [NSMutableArray new];
        _episodePath = [path stringByAppendingPathExtension:@"episodes"];
        _episodes = [NSMutableDictionary dictionaryWithContentsOfFile:_episodePath];
        BOOL upgrade = !_episodes;
        if (upgrade) _episodes = [NSMutableDictionary dictionary];
        for (NSDictionary *d in [NSArray arrayWithContentsOfFile:path]) {
            AFWatch *w = [AFWatch watchWithDictionary:d];
            if (w) [_list addObject:w];
            if (upgrade && w.date) [self storeCompletion:w];
        }
        if (upgrade && _list.count) [_episodes writeToFile:_episodePath atomically:YES];
    }
    return self;
}
- (NSArray *)list { return _list; }
- (AFWatch *)find:(NSString *)h {
    for (AFWatch *w in _list) if ([w.infoHash isEqualToString:h ?: @""]) return w;
    return nil;
}
// Episode state has a longer lifetime than the 50-entry playback list. Never
// transfer seconds between different encodes, even for the same episode.
static TFReleaseGroup *WatchGroup(AFWatch *w) {
    AFItem *item = [AFItem new];
    item.title = w.title;
    item.infoHash = w.infoHash;
    TFReleaseGroup *g = TFReleaseGroups(@[item],nil).firstObject;
    if (g.episode < 0 && w.fileName.length) {
        item.title = w.fileName;
        g = TFReleaseGroups(@[item],nil).firstObject;
    }
    return g.episode >= 0 ? g : nil;
}
- (NSDictionary *)episodeRecord:(NSString *)key { return [_episodes objectForKey:key]; }
- (void)markEpisode:(NSString *)key watched:(BOOL)watched {
    if (!key.length) return;
    [_episodes setObject:@{@"watched":@(watched),@"date":[NSDate date]} forKey:key];
    [_episodes writeToFile:_episodePath atomically:YES];
}
- (BOOL)storeCompletion:(AFWatch *)w {
    if (!w.date || w.file < 0 || ![w watched:w.file]) return NO;
    TFReleaseGroup *g = WatchGroup(w);
    if (!g) return NO;
    NSDictionary *old = [self episodeRecord:g.key];
    NSDate *stamp = [old objectForKey:@"date"];
    if (stamp && [w.date compare:stamp] != NSOrderedDescending) return NO;
    [_episodes setObject:@{@"watched":@(YES),@"date":w.date} forKey:g.key];
    return YES;
}
- (void)save {
    if (_updated && [self storeCompletion:_updated]) [_episodes writeToFile:_episodePath atomically:YES];
    _updated = nil;
    NSMutableArray *a = [NSMutableArray array];
    for (AFWatch *w in _list) [a addObject:[w dictionary]];
    [a writeToFile:_path atomically:YES];
    [[NSNotificationCenter defaultCenter] postNotificationName:AFHistoryChanged object:self];
}
- (AFWatch *)opened:(NSString *)magnet title:(NSString *)title at:(NSDate *)date {
    NSString *h = AFMagnetHash(magnet);
    if (!h) return nil;
    AFWatch *w = [self find:h];
    NSUInteger at = w ? [_list indexOfObjectIdenticalTo:w] : 0;
    if (!w) {
        w = [AFWatch new];
        w.infoHash = h; w.file = -1; w.spots = [NSMutableDictionary dictionary]; w.fileName = @"";
        [_list insertObject:w atIndex:0];
    } else if (at) { [_list insertObject:w atIndex:0]; [_list removeObjectAtIndex:at + 1]; }
    w.magnet = magnet; w.date = date;
    if (!w.title.length) w.title = title.length ? title : AFMagnetName(magnet) ?: @"";
    while (_list.count > AFHistoryMax) [_list removeLastObject];
    [self save];
    return w;
}
- (void)torrent:(NSString *)h title:(NSString *)title videos:(NSInteger)videos {
    AFWatch *w = [self find:h];
    if (!w || ((!title.length || w.title.length) && w.videos == videos)) return;
    if (!w.title.length) w.title = title;
    w.videos = videos;
    [self save];
}
- (void)torrent:(NSString *)h file:(NSInteger)file name:(NSString *)name {
    AFWatch *w = [self find:h];
    if (!w || w.file == file) return;
    w.file = file; w.fileName = name ?: @"";
    [self save];
}
- (void)torrent:(NSString *)h file:(NSInteger)file position:(double)p length:(double)l {
    if (!(p >= 0) || !(l > 0)) return;                  // also false when the player doesn't know them yet
    _updated = [self find:h];
    [_updated.spots setObject:@[ @(p), @(l) ] forKey:[NSString stringWithFormat:@"%ld", (long)file]];
}
- (void)remove:(AFWatch *)w { if (_updated == w) _updated = nil; [_list removeObjectIdenticalTo:w]; [self save]; }
- (void)clear { _updated = nil; [_list removeAllObjects]; [self save]; }
@end

@implementation TFEpisodePlan
- (instancetype)initWithGroups:(NSArray *)groups history:(AFHistory *)history {
    if (!(self = [super init])) return nil;
    _states = [NSMutableDictionary dictionary];
    _gaps = [NSMutableDictionary dictionary];
    _resumes = [NSMutableDictionary dictionary];
    NSMutableDictionary *byHash = [NSMutableDictionary dictionary], *watches = [NSMutableDictionary dictionary];
    for (TFReleaseGroup *g in groups) {
        if (g.episode < 0) continue;
        for (AFItem *i in g.releases) if (i.infoHash.length) [byHash setObject:g.key forKey:i.infoHash];
    }
    for (AFWatch *w in history.list) {
        if (w.file < 0 || ![w spotText:w.file]) continue;
        NSString *key = [byHash objectForKey:w.infoHash] ?: WatchGroup(w).key;
        if (!key) continue;
        NSMutableArray *list = [watches objectForKey:key];
        if (!list) { list = [NSMutableArray array]; [watches setObject:list forKey:key]; }
        [list addObject:w];
    }
    TFReleaseGroup *previous = nil, *latest = nil;
    NSDate *lastActivity = nil, *lastPartial = nil;
    for (TFReleaseGroup *g in groups) {
        if (g.episode < 0) continue;
        if ([previous.family isEqual:g.family] && previous.season == g.season && g.episode > previous.episode+1) {
            NSInteger lo = previous.episode+1, hi = g.episode-1;
            NSString *gap = lo == hi ? [NSString stringWithFormat:@"E%02ld",(long)lo] :
                [NSString stringWithFormat:@"E%02ld–E%02ld",(long)lo,(long)hi];
            [_gaps setObject:gap forKey:g.key];
        }
        previous = g;
        NSDictionary *record = [history episodeRecord:g.key];
        NSDate *marked = [record objectForKey:@"date"];
        BOOL watched = [[record objectForKey:@"watched"] boolValue];
        NSDate *activity = watched ? marked : nil;
        AFWatch *resume = nil;
        for (AFWatch *w in [watches objectForKey:g.key]) {
            if (marked && [w.date compare:marked] != NSOrderedDescending) continue;
            if (!activity || [w.date compare:activity] == NSOrderedDescending) activity = w.date;
            if ([w watched:w.file]) watched = YES;
            else if (!resume || [w.date compare:resume.date] == NSOrderedDescending) resume = w;
        }
        if (activity && (!lastActivity || [activity compare:lastActivity] == NSOrderedDescending)) {
            latest = g; lastActivity = activity;
        }
        if (!watched && resume) {
            [_resumes setObject:resume forKey:g.key];
            if (!lastPartial || [resume.date compare:lastPartial] == NSOrderedDescending) {
                _continuing = g; lastPartial = resume.date;
            }
        }
        [_states setObject:watched ? @"Watched" : resume ? @"In progress" : @"Unwatched" forKey:g.key];
    }
    // The order of families follows the active sort. Never move to another show.
    BOOL after = NO;
    for (TFReleaseGroup *g in groups) {
        if (g.episode < 0 || (latest && ![g.family isEqual:latest.family])) continue;
        if (g == latest) { after = YES; continue; }
        if (latest && (!after || (latest.season < 0) != (g.season < 0))) continue;
        if (![[self state:g] isEqual:@"Watched"]) { _nextEpisode = g; break; }
    }
    return self;
}
- (NSString *)state:(TFReleaseGroup *)g { return [_states objectForKey:g.key]; }
- (NSString *)gapBefore:(TFReleaseGroup *)g { return [_gaps objectForKey:g.key]; }
- (AFWatch *)resumeFor:(TFReleaseGroup *)g { return [_resumes objectForKey:g.key]; }
- (TFReleaseGroup *)continuing { return _continuing; }
- (TFReleaseGroup *)nextEpisode { return _nextEpisode; }
@end

NSString *TFEpisodeReport(void) {
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSProcessInfo processInfo] globallyUniqueString]];
    AFHistory *h = [[AFHistory alloc] initWithPath:path];
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *title in @[@"North Star S01E01 720p", @"North Star 1x01 1080p",
            @"North Star S02E01", @"North Star S01E03", @"Orbit (1980) 720p", @"Other S01E01"]) {
        AFItem *item = [AFItem new]; item.title = title;
        item.infoHash = [NSString stringWithFormat:@"%040x",(unsigned)items.count+1];
        [items addObject:item];
    }
    NSArray *groups = TFReleaseGroups(items,nil);
    if (groups.count != 5) return @"Episode tracking FAIL | unexpected group count\n";
    TFReleaseGroup *one = groups.firstObject, *three = [groups objectAtIndex:1], *two = [groups objectAtIndex:2];
    NSInteger total = 0, passed = 0;
#define EPTEST(expr) do { total++; if (expr) passed++; } while (0)
    TFEpisodePlan *plan = [[TFEpisodePlan alloc] initWithGroups:groups history:h];
    EPTEST(one.releases.count == 2 && one.episode == 1 && three.episode == 3 && two.season == 2);
    EPTEST(plan.nextEpisode == one && !plan.continuing);
    EPTEST([[plan gapBefore:three] isEqual:@"E02"] && ![plan gapBefore:two]);
    EPTEST(![plan state:[groups objectAtIndex:3]]);
    AFItem *a = items.firstObject, *b = [items objectAtIndex:1];
    [h opened:a.magnet title:a.title at:[NSDate dateWithTimeIntervalSinceNow:-60]];
    [h torrent:a.infoHash file:2 name:a.title];
    [h torrent:a.infoHash file:2 position:150 length:1200]; [h save];
    h = [[AFHistory alloc] initWithPath:path];
    plan = [[TFEpisodePlan alloc] initWithGroups:groups history:h];
    EPTEST(plan.continuing == one && [[plan state:one] isEqual:@"In progress"]);
    EPTEST([plan resumeFor:one].file == 2 && [[plan resumeFor:one] resumeAt:2] == 150);
    EPTEST(plan.nextEpisode == three);
    NSArray *alternate = TFReleaseGroups(@[b],nil);
    plan = [[TFEpisodePlan alloc] initWithGroups:alternate history:h];
    EPTEST([[plan resumeFor:alternate.firstObject].infoHash isEqual:a.infoHash]);
    [h opened:b.magnet title:b.title at:[NSDate dateWithTimeIntervalSinceNow:-30]];
    [h torrent:b.infoHash file:0 name:b.title];
    [h torrent:b.infoHash file:0 position:1199 length:1200]; [h save];
    h = [[AFHistory alloc] initWithPath:path];
    plan = [[TFEpisodePlan alloc] initWithGroups:groups history:h];
    EPTEST([[plan state:one] isEqual:@"Watched"] && !plan.continuing);
    EPTEST([[h find:a.infoHash] resumeAt:2] == 150);
    // Simulate a pre-1.1.2 installation with only the original history file.
    [[NSFileManager defaultManager] removeItemAtPath:[path stringByAppendingPathExtension:@"episodes"] error:NULL];
    h = [[AFHistory alloc] initWithPath:path];
    EPTEST([[[h episodeRecord:one.key] objectForKey:@"watched"] boolValue] && h.list.count == 2);
    [h markEpisode:one.key watched:NO];
    h = [[AFHistory alloc] initWithPath:path];
    plan = [[TFEpisodePlan alloc] initWithGroups:groups history:h];
    EPTEST([[plan state:one] isEqual:@"Unwatched"] && [[h find:a.infoHash] resumeAt:2] == 150);
    [h markEpisode:three.key watched:YES];
    plan = [[TFEpisodePlan alloc] initWithGroups:groups history:h];
    EPTEST(plan.nextEpisode == two);
    [h markEpisode:two.key watched:YES];
    [h clear];
    h = [[AFHistory alloc] initWithPath:path];
    plan = [[TFEpisodePlan alloc] initWithGroups:groups history:h];
    EPTEST([[plan state:three] isEqual:@"Watched"] && !plan.nextEpisode);
    EPTEST([[plan state:groups.lastObject] isEqual:@"Unwatched"]);
#undef EPTEST
    [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
    [[NSFileManager defaultManager] removeItemAtPath:[path stringByAppendingPathExtension:@"episodes"] error:NULL];
    return [NSString stringWithFormat:@"Episode tracking %@ | %ld/%ld local checks\n",passed == total ? @"PASS" : @"FAIL",(long)passed,(long)total];
}
