#ifdef GNUSTEP
#define L(x) (x)
#else
#import "TFStrings.h"
#endif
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

// Both old two-field entries and newer peak/date entries are valid.
BOOL AFValidSpot(NSString *key, NSArray *spot) {
    if (![key isKindOfClass:NSString.class] || key.integerValue<0 ||
        ![key isEqual:@(key.integerValue).stringValue] || ![spot isKindOfClass:NSArray.class] ||
        spot.count<2 || spot.count>4) return NO;
    for (NSUInteger i=0;i<spot.count;i++) {
        id v = [spot objectAtIndex:i];
        if (i==3) return [v isKindOfClass:NSDate.class];
        if (![v isKindOfClass:NSNumber.class] || !isfinite([v doubleValue]) ||
            [v doubleValue]<0 || [v doubleValue]>(i==2 ? 1.0 : 1e9)) return NO;
    }
    return YES;
}
static NSMutableDictionary *ReadSpots(id raw) {
    NSMutableDictionary *spots = [NSMutableDictionary dictionary];
    if ([raw isKindOfClass:NSDictionary.class])
        for (NSString *key in raw)
            if (AFValidSpot(key,[raw objectForKey:key])) [spots setObject:[raw objectForKey:key] forKey:key];
    return spots;
}

@implementation AFWatch
- (NSArray *)spot:(NSInteger)file { return [self.spots objectForKey:[NSString stringWithFormat:@"%ld", (long)file]]; }
- (double)positionOf:(NSInteger)file { return [[[self spot:file] firstObject] doubleValue]; }
- (double)lengthOf:(NSInteger)file { return [[[self spot:file] objectAtIndex:1] doubleValue]; }
// Old records contain position and duration. New ones also keep peak fraction and update time.
- (BOOL)watched:(NSInteger)file {
    NSArray *spot = [self spot:file];
    if (spot.count >= 3) return [[spot objectAtIndex:2] doubleValue] >= 0.9;
    double length = [self lengthOf:file];
    return length > 0 && [self positionOf:file] >= length * 0.9;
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
    if ([self watched:file]) return L(@"Watched");
    double p = [self resumeAt:file], l = [self lengthOf:file];
    return p > 0 ? [NSString stringWithFormat:L(@"Stopped at %@ of %@"), AFClock(p), AFClock(l)] : nil;
}
- (NSDictionary *)dictionary {
    return @{ @"hash": self.infoHash ?: @"", @"title": self.title ?: @"", @"magnet": self.magnet ?: @"", @"name": self.fileName ?: @"",
              @"date": self.date ?: [NSDate date], @"file": @(self.file), @"videos": @(self.videos), @"spots": self.spots };
}
+ (AFWatch *)watchWithDictionary:(NSDictionary *)d {
    if (![d isKindOfClass:[NSDictionary class]]) return nil;
    for (NSString *k in @[ @"hash", @"title", @"magnet", @"name" ]) if (![[d objectForKey:k] isKindOfClass:[NSString class]]) return nil;
    for (NSString *k in @[@"file",@"videos"])
        if ([d objectForKey:k] && ![[d objectForKey:k] isKindOfClass:NSNumber.class]) return nil;
    if ([d objectForKey:@"date"] && ![[d objectForKey:@"date"] isKindOfClass:NSDate.class]) return nil;
    AFWatch *w = [AFWatch new];
    w.infoHash = [d objectForKey:@"hash"]; w.title = [d objectForKey:@"title"]; w.magnet = [d objectForKey:@"magnet"]; w.fileName = [d objectForKey:@"name"];
    w.date = [d objectForKey:@"date"]; w.file = [[d objectForKey:@"file"] integerValue]; w.videos = [[d objectForKey:@"videos"] integerValue];
    w.spots = ReadSpots([d objectForKey:@"spots"]);
    NSString *hash = AFMagnetHash(w.magnet);
    if (!hash || ![hash isEqual:w.infoHash.lowercaseString]) return nil;
    w.infoHash = hash;
    return w;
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
        _packPath = [path stringByAppendingPathExtension:@"files"];
        _packs = [NSMutableDictionary dictionaryWithContentsOfFile:_packPath] ?: [NSMutableDictionary dictionary];
        for (NSString *hash in _packs.allKeys) {
            NSDictionary *pack = [_packs objectForKey:hash];
            if (![pack isKindOfClass:NSDictionary.class]) { [_packs removeObjectForKey:hash]; continue; }
            id files = [pack objectForKey:@"files"];
            NSMutableArray *valid = [NSMutableArray array];
            if ([files isKindOfClass:NSArray.class]) for (NSDictionary *f in files) {
                if (![f isKindOfClass:NSDictionary.class] || ![[f objectForKey:@"index"] isKindOfClass:NSNumber.class] ||
                    [[f objectForKey:@"index"] integerValue]<0 || ![[f objectForKey:@"name"] isKindOfClass:NSString.class]) continue;
                if (![f objectForKey:@"detail"] || [[f objectForKey:@"detail"] isKindOfClass:NSString.class]) [valid addObject:f];
            }
            [_packs setObject:@{@"files":valid,@"spots":ReadSpots([pack objectForKey:@"spots"])} forKey:hash];
        }
        _episodePath = [path stringByAppendingPathExtension:@"episodes"];
        _episodes = [NSMutableDictionary dictionaryWithContentsOfFile:_episodePath];
        for (NSString *key in _episodes.allKeys) {
            NSDictionary *e = [_episodes objectForKey:key];
            if (![e isKindOfClass:NSDictionary.class] || ![[e objectForKey:@"date"] isKindOfClass:NSDate.class] ||
                ![[e objectForKey:@"watched"] isKindOfClass:NSNumber.class]) [_episodes removeObjectForKey:key];
        }
        BOOL upgrade = !_episodes;
        if (upgrade) _episodes = [NSMutableDictionary dictionary];
        for (NSDictionary *d in [NSArray arrayWithContentsOfFile:path]) {
            AFWatch *w = [AFWatch watchWithDictionary:d];
            if (w) [_list addObject:w];
            if (w.videos > 1 && ![_packs objectForKey:w.infoHash]) [self storePack:w];
            if (upgrade && w.date) [self storeCompletion:w];
        }
        [self flushPacks];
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
- (NSArray *)filesFor:(NSString *)hash { return [[_packs objectForKey:hash] objectForKey:@"files"] ?: @[]; }
- (void)flushPacks {
    if (_dirty && [_packs writeToFile:_packPath atomically:YES]) _dirty = NO;
}
- (void)storePack:(AFWatch *)w {
    if (w.videos < 2 && ![_packs objectForKey:w.infoHash]) return;
    [_packs setObject:@{@"files":[self filesFor:w.infoHash], @"spots":[w.spots copy]} forKey:w.infoHash];
    _dirty = YES;
}
- (void)registerFiles:(NSArray *)files hash:(NSString *)hash {
    if (!hash.length || files.count < 2) return;
    AFWatch *w = [self progressFor:hash];
    [_packs setObject:@{@"files":[files copy],@"spots":[w.spots copy]} forKey:hash];
    _dirty = YES; [self flushPacks];
}
- (AFWatch *)progressFor:(NSString *)hash {
    AFWatch *w = [self find:hash];
    if (w) return w;
    w = [AFWatch new]; w.infoHash = hash; w.file = -1;
    w.spots = [[[_packs objectForKey:hash] objectForKey:@"spots"] mutableCopy] ?: [NSMutableDictionary dictionary];
    return w;
}
- (void)markFiles:(NSArray *)files hash:(NSString *)hash watched:(BOOL)watched {
    AFWatch *w = [self progressFor:hash];
    for (NSDictionary *file in files) {
        NSString *key = [[file objectForKey:@"index"] stringValue];
        if (watched) [w.spots setObject:@[@0,@0,@1,[NSDate date]] forKey:key];
        else [w.spots removeObjectForKey:key];
    }
    [self storePack:w]; [self save];
}
- (NSInteger)watchedCount:(NSString *)hash {
    AFWatch *w = [self progressFor:hash];
    NSInteger count = 0;
    for (NSDictionary *f in [self filesFor:hash]) if ([w watched:[[f objectForKey:@"index"] integerValue]]) count++;
    return count;
}
- (NSInteger)nextFile:(NSString *)hash after:(NSInteger)index {
    BOOL found = index < 0;
    AFWatch *w = [self progressFor:hash];
    for (NSDictionary *f in [self filesFor:hash]) {
        NSInteger i = [[f objectForKey:@"index"] integerValue];
        if (found && ![w watched:i]) return i;
        if (i == index) found = YES;
    }
    return -1;
}
- (NSInteger)continueFile:(NSString *)hash {
    AFWatch *w = [self progressFor:hash];
    NSDate *latest = nil;
    NSInteger candidate = -1;
    for (NSDictionary *f in [self filesFor:hash]) {
        NSInteger i = [[f objectForKey:@"index"] integerValue];
        if ([w resumeAt:i] <= 0) continue;
        NSArray *spot = [w.spots objectForKey:[@(i) stringValue]];
        NSDate *date = spot.count > 3 ? spot.lastObject : (i == w.file ? w.date : nil);
        if (candidate < 0 || (date && (!latest || [date compare:latest] == NSOrderedDescending))) {
            candidate = i; latest = date;
        }
    }
    return candidate >= 0 ? candidate : [self nextFile:hash after:-1];
}
- (NSDictionary *)backupHistory {
    if (_updated) [self save];
    NSMutableArray *rows = [NSMutableArray array];
    for (AFWatch *w in _list) [rows addObject:[w dictionary]];
    return @{@"history":rows,@"episodes":[_episodes copy],@"files":[_packs copy]};
}
- (void)reloadBackupHistory:(NSDictionary *)data {
    _updated = nil; _dirty = NO;
    _episodes = [[data objectForKey:@"episodes"] mutableCopy];
    _packs = [[data objectForKey:@"files"] mutableCopy];
    [_list removeAllObjects];
    for (NSDictionary *d in [data objectForKey:@"history"]) [_list addObject:[AFWatch watchWithDictionary:d]];
}
- (void)save {
    if (_updated) [self storePack:_updated];
    [self flushPacks];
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
        w.infoHash = h; w.file = -1; w.spots = [self progressFor:h].spots; w.fileName = @"";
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
    if (file < 0 || !isfinite(p) || !isfinite(l)) return;
    _updated = [self find:h];
    if (!_updated) return;
    NSString *key = [@(file) stringValue];
    NSArray *old = [_updated.spots objectForKey:key];
    double previousLength = [_updated lengthOf:file];
    double peak = old.count >= 3 ? [[old objectAtIndex:2] doubleValue] :
        (previousLength > 0 ? [_updated positionOf:file]/previousLength : 0);
    double fraction = MIN(1.0,p/l);
    [_updated.spots setObject:@[@(p),@(l),@(MAX(peak,fraction)),[NSDate date]] forKey:key];
    if (peak < 0.9 && fraction >= 0.9) [self save];
}
+ (NSString *)packReport {
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSProcessInfo processInfo] globallyUniqueString]];
    NSString *hash = @"1234567890123456789012345678901234567890";
    NSString *magnet = [@"magnet:?xt=urn:btih:" stringByAppendingString:hash];
    NSArray *files = @[@{@"index":@8,@"name":@"Test S01E01"},@{@"index":@3,@"name":@"Test S01E02"},@{@"index":@11,@"name":@"Test S01E03"}];
    AFHistory *h = [[AFHistory alloc] initWithPath:path];
    AFWatch *w = [h opened:magnet title:@"Test S01" at:[NSDate date]];
    [h torrent:hash title:@"Test S01" videos:3];
    [h torrent:hash file:8 name:@"Test S01E01"];
    [w.spots setObject:@[@899,@1000] forKey:@"8"];
    [h save];
    h = [[AFHistory alloc] initWithPath:path];
    [h registerFiles:files hash:hash];
    w = [h find:hash];
    NSInteger passed = 0, total = 0;
#define PACKCHECK(expr) do { total++; if (expr) passed++; } while (0)
    PACKCHECK([w resumeAt:8] == 899 && ![w watched:8]);
    PACKCHECK([h continueFile:hash] == 8);
    [h torrent:hash file:8 position:900 length:1000];
    PACKCHECK([w watched:8] && [h watchedCount:hash] == 1);
    [h torrent:hash file:8 position:25 length:1000];
    PACKCHECK([w watched:8] && ![w watched:3]);
    [h torrent:hash file:3 name:@"Test S01E02"];
    [h torrent:hash file:3 position:245 length:1000]; [h save];
    h = [[AFHistory alloc] initWithPath:path];
    PACKCHECK([h filesFor:hash].count == 3 && [h watchedCount:hash] == 1);
    PACKCHECK([h continueFile:hash] == 3 && [[h progressFor:hash] resumeAt:3] == 245);
    PACKCHECK([h nextFile:hash after:8] == 3 && [h nextFile:hash after:11] == -1);
    [h markFiles:@[files.firstObject] hash:hash watched:NO];
    PACKCHECK([h watchedCount:hash] == 0 && [h continueFile:hash] == 3);
    [h markFiles:@[[files objectAtIndex:1]] hash:hash watched:YES];
    PACKCHECK([h nextFile:hash after:8] == 11);
    [h markFiles:files hash:hash watched:YES];
    PACKCHECK([h watchedCount:hash] == 3 && [h continueFile:hash] == -1);
    [h clear];
    h = [[AFHistory alloc] initWithPath:path];
    PACKCHECK(!h.list.count && [h watchedCount:hash] == 3);
    [h markFiles:files hash:hash watched:NO];
    PACKCHECK(![h watchedCount:hash] && [h continueFile:hash] == 8);
    w = [h opened:magnet title:@"Test S01" at:[NSDate date]];
    PACKCHECK(![w watched:8] && ![w resumeAt:3]);
    [w.spots setObject:@[@12] forKey:@"3"];
    [w.spots setObject:@[@20,@100] forKey:@"8"];
    [w.spots setObject:@[@"bad",@100] forKey:@"11"];
    [h save];
    h = [[AFHistory alloc] initWithPath:path];
    w = [h find:hash];
    PACKCHECK(w.spots.count==1 && [w resumeAt:8]==20);
    PACKCHECK(![w lengthOf:3] && ![w watched:11]);
    PACKCHECK(!AFValidSpot(@"0",(@[@0,@1,@2])));
#undef PACKCHECK
    for (NSString *suffix in @[@"",@".episodes",@".files"])
        [[NSFileManager defaultManager] removeItemAtPath:[path stringByAppendingString:suffix] error:NULL];
    return [NSString stringWithFormat:@"Multi-file tracking %@ | %@/%@ local checks\n",passed == total ? @"PASS" : @"FAIL",@(passed),@(total)];
}
- (void)discardPositions:(NSString *)hash {
    if (![_packs objectForKey:hash]) return;
    AFWatch *w = [self progressFor:hash];
    NSMutableDictionary *marks = [NSMutableDictionary dictionary];
    for (NSString *key in w.spots) if ([w watched:key.integerValue]) [marks setObject:@[@0,@0,@1] forKey:key];
    [_packs setObject:@{@"files":[self filesFor:hash],@"spots":marks} forKey:hash]; _dirty = YES;
}
- (void)remove:(AFWatch *)w { [self discardPositions:w.infoHash]; if (_updated == w) _updated = nil; [_list removeObjectIdenticalTo:w]; [self save]; }
- (void)clear { for (NSString *hash in _packs.allKeys) [self discardPositions:hash]; _updated = nil; [_list removeAllObjects]; [self save]; }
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
    [[NSFileManager defaultManager] removeItemAtPath:[path stringByAppendingPathExtension:@"files"] error:NULL];
    [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
    [[NSFileManager defaultManager] removeItemAtPath:[path stringByAppendingPathExtension:@"episodes"] error:NULL];
    return [NSString stringWithFormat:@"Episode tracking %@ | %ld/%ld local checks\n",passed == total ? @"PASS" : @"FAIL",(long)passed,(long)total];
}
