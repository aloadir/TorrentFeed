#import "TFBackup.h"
#import "AFHistory.h"

// JSON schema 1. Dates have a distinct representation even inside progress arrays.
#define get(o,k) [(o) objectForKey:(k)]
static BOOL map(id x) { return [x isKindOfClass:NSDictionary.class]; }
static BOOL list(id x) { return [x isKindOfClass:NSArray.class]; }
static BOOL str(id x) { return [x isKindOfClass:NSString.class]; }
static BOOL num(id x) { return [x isKindOfClass:NSNumber.class] && isfinite([x doubleValue]); }
static BOOL integer(id x) { return num(x) && fabs([x doubleValue])<=2147483647 && [x integerValue]==[x doubleValue]; }
static BOOL dateValue(id x) { return [x isKindOfClass:NSDate.class]; }
static id convert(id x, BOOL encode, int depth) {
    if (depth>10) return nil;
    if (encode && dateValue(x)) return @{@"$date":@([x timeIntervalSince1970])};
    if (list(x)) {
        NSMutableArray *a = [NSMutableArray array];
        for (id v in x) {
            id item = convert(v,encode,depth+1);
            if (!item) return nil;
            [a addObject:item];
        }
        return a;
    }
    if (map(x)) {
        id stamp = get(x,@"$date");
        if (!encode && stamp && [x count]==1)
            return num(stamp) && fabs([stamp doubleValue])<1e11 ? [NSDate dateWithTimeIntervalSince1970:[stamp doubleValue]] : nil;
        NSMutableDictionary *d = [NSMutableDictionary dictionary];
        for (NSString *k in x) {
            id v = convert(get(x,k),encode,depth+1);
            if (!v || !str(k) || k.length>4096) return nil;
            [d setObject:v forKey:k];
        }
        return d;
    }
    return num(x) || (str(x) && [x length]<=262144) ? x : nil;
}
static BOOL strings(id a) {
    if (!list(a)) return NO;
    for (id x in a) if (!str(x)) return NO;
    return YES;
}
static BOOL fields(id d, NSString *text, NSString *numbers, NSString *dates, NSString *arrays, NSString *special) {
    if (!map(d)) return NO;
    NSArray *groups = @[text,numbers,dates,arrays,special];
    for (NSString *key in d) {
        id v = get(d,key);
        BOOL ok = NO;
        for (NSInteger i=0;i<5;i++) {
            if (!key.length || ![[[groups objectAtIndex:i] componentsSeparatedByString:@" "] containsObject:key]) continue;
            ok = i==0 ? str(v) : i==1 ? integer(v) : i==2 ? dateValue(v) : i==3 ? strings(v) : YES;
            break;
        }
        if (!ok) return NO;
    }
    return YES;
}
static int prefType(NSString *k) {
    if ([k hasPrefix:@"TFSubProfile."] || [k isEqual:@"TFSubDefaults"]) return 4;
    if ([k hasPrefix:@"TFSubFile."]) return 5;
    if ([k isEqual:@"TFHiddenContinue"]) return 6;
    if ([k isEqual:@"searchAdvanced"] || [k isEqual:@"seriesAdvanced"]) return 7;
    if ([@[@"disabledSourceIDs",@"searchSourceIDs",@"TFRecentSearches",@"homeRowOrder",@"homeHiddenRows"] containsObject:k]) return 3;
    if ([@[@"TFInterfaceLanguage",@"soundTrack",@"subtitleLanguage",@"searchNyaaCategory",@"groupLanguage"] containsObject:k]) return 2;
    return [[@"theme TFAccentRGB TFPlayerTeal TFAspect TFHide TFJump TFNoSwipes TFSpeed subtitlePosition subtitleSize nativePlayerControls autoRefresh bufferMode bufferSeconds cacheDiscovery cacheIndexes cacheLimitMB cacheMetadata pieceLimitMB followingFavorites followingFlat followingGrid followingSort groupSearchResults seriesOrder seriesHideDead searchOrder searchHideDead" componentsSeparatedByString:@" "] containsObject:k] ? 1 : 0;
}
BOOL TFBackupPreference(NSString *k) { return prefType(k)!=0; }
static BOOL prefsOK(id d) {
    if (!map(d)) return NO;
    for (NSString *k in d) {
        id v = get(d,k);
        if ([k isEqual:@"theme"] && (!integer(v) || [v integerValue]<0 || [v integerValue]>2)) return NO;
        if ([k isEqual:@"TFInterfaceLanguage"] && ![@[@"en",@"pt-BR",@"es",@"fr",@"it",@"de",@"ja"] containsObject:v]) return NO;
        switch (prefType(k)) {
            case 1: if (!integer(v)) return NO; break;
            case 2: if (!str(v)) return NO; break;
            case 3: if (!strings(v) || ([k isEqual:@"TFRecentSearches"] && [v count]>25)) return NO; break;
            case 4: if (!fields(v,@"primary fallback last color font stroke back",@"size position",@"",@"",@"")) return NO; break;
            case 5: if (!fields(v,@"name",@"delay active",@"",@"",@"")) return NO; break;
            case 6:
                if (!map(v)) return NO;
                for (id key in v) if (!dateValue(get(v,key))) return NO;
                break;
            case 7:
                if (!fields(v,@"resolution codec type scope language dual compatible",@"season episode year min max seeders",@"",@"",@"")) return NO;
                break;
            default: return NO;
        }
    }
    return YES;
}
static BOOL spotsOK(id d) {
    if (!map(d)) return NO;
    for (NSString *k in d) if (!AFValidSpot(k,get(d,k))) return NO;
    return YES;
}
static BOOL hashOK(NSString *s) {
    return str(s) && s.length==40 && [s rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"] invertedSet]].location==NSNotFound;
}
static BOOL valid(id d) {
    if (!map(d) || [d count]!=8 || ![get(d,@"format") isEqual:@"TorrentFeed"] || ![get(d,@"version") isEqual:@1] ||
        !dateValue(get(d,@"created")) || !list(get(d,@"following")) || !list(get(d,@"history")) ||
        !map(get(d,@"files")) || !map(get(d,@"episodes")) || !prefsOK(get(d,@"settings"))) return NO;
    NSMutableSet *seen = [NSMutableSet set];
    for (id s in get(d,@"following")) {
        if (!fields(s,@"ident name query exclude category filter sourceTitle lastError latestTitle",@"customName favorite pinned displayType hideIncompatible newCount",@"addedAt baseline lastChecked latestDate",@"sourceIDs seen",@"savedTorrent")) return NO;
        NSString *key = get(s,@"ident");
        if (!key || ![[NSUUID alloc] initWithUUIDString:key] || key.length!=36 || ![get(s,@"name") length] || [seen containsObject:key]) return NO;
        [seen addObject:key];
        id item = get(s,@"savedTorrent");
        if (!item) { if (!str(get(s,@"query"))) return NO; continue; }
        if (!fields(item,@"language source magnet t h u p z c",@"s l r k",@"d",@"sources",@"") || !hashOK(get(item,@"h")) || !str(get(item,@"t"))) return NO;
        NSString *hash = [get(item,@"h") lowercaseString];
        if ([seen containsObject:hash] || ([get(item,@"magnet") length] && ![AFMagnetHash(get(item,@"magnet")) isEqual:hash])) return NO;
        [seen addObject:hash];
    }
    [seen removeAllObjects];
    for (id h in get(d,@"history")) {
        if (!fields(h,@"hash title magnet name",@"file videos",@"date",@"",@"spots") || [h count]!=8 || !spotsOK(get(h,@"spots")) ||
            ![AFMagnetHash(get(h,@"magnet")) isEqual:get(h,@"hash")] || [seen containsObject:get(h,@"hash")]) return NO;
        [seen addObject:get(h,@"hash")];
    }
    for (NSString *k in get(d,@"files")) {
        id p = get(get(d,@"files"),k);
        if (!hashOK(k) || !map(p) || [p count]!=2 || !list(get(p,@"files")) || !spotsOK(get(p,@"spots"))) return NO;
        NSMutableSet *indices = [NSMutableSet set];
        for (id row in get(p,@"files")) {
            if (!fields(row,@"name detail",@"index",@"",@"",@"") || !get(row,@"index") || [get(row,@"index") integerValue]<0 || !get(row,@"name")) return NO;
            if ([indices containsObject:get(row,@"index")]) return NO;
            [indices addObject:get(row,@"index")];
        }
    }
    for (NSString *k in get(d,@"episodes")) {
        id e = get(get(d,@"episodes"),k);
        if (!fields(e,@"",@"watched",@"date",@"",@"") || [e count]!=2) return NO;
    }
    return YES;
}
NSData *TFEncodeBackup(NSDictionary *snapshot) {
    if (!valid(snapshot)) return nil;
    id root = convert(snapshot,YES,0);
    NSData *data = root ? [NSJSONSerialization dataWithJSONObject:root options:0 error:NULL] : nil;
    return data.length<=TFBackupLimit ? data : nil;
}
NSDictionary *TFDecodeBackup(NSData *data) {
    if (!data.length || data.length>TFBackupLimit) return nil;
    id d = convert([NSJSONSerialization JSONObjectWithData:data options:0 error:NULL],NO,0);
    return valid(d) ? d : nil;
}

static NSMutableDictionary *combine(NSDictionary *local, NSDictionary *incoming) {
    NSMutableDictionary *out = [NSMutableDictionary dictionaryWithDictionary:incoming ?: @{}];
    if (local) [out addEntriesFromDictionary:local];
    return out;
}
NSDictionary *TFMergeBackup(NSDictionary *local, NSDictionary *incoming) {
    NSMutableDictionary *out = [local mutableCopy];
    NSMutableSet *seen = [NSMutableSet set];
    NSMutableArray *rows = [NSMutableArray array];
    for (id s in [get(local,@"following") arrayByAddingObjectsFromArray:get(incoming,@"following")]) {
        NSString *key = get(s,@"ident");
        NSString *hash = [get(get(s,@"savedTorrent"),@"h") lowercaseString];
        if ([seen containsObject:key] || (hash && [seen containsObject:hash])) continue;
        [seen addObject:key];
        if (hash) [seen addObject:hash];
        [rows addObject:s];
    }
    [out setObject:rows forKey:@"following"];
    for (NSString *key in @[@"episodes",@"files",@"settings"])
        [out setObject:combine(get(local,key),get(incoming,key)) forKey:key];
    NSMutableDictionary *prefs = get(out,@"settings");
    NSMutableOrderedSet *recent = [NSMutableOrderedSet orderedSet];
    for (id d in @[local,incoming]) {
        for (NSString *q in get(get(d,@"settings"),@"TFRecentSearches"))
            if (recent.count<25) [recent addObject:q];
    }
    [prefs setObject:recent.array forKey:@"TFRecentSearches"];
    NSMutableDictionary *files = get(out,@"files");
    NSMutableDictionary *history = [NSMutableDictionary dictionary];
    // Index progress once. A local history row wins over a local pack,
    // and both take priority over the corresponding imported records.
    NSMutableDictionary *progress = [NSMutableDictionary dictionary];
    for (id d in @[incoming,local]) {
        for (NSString *key in get(d,@"files")) {
            NSDictionary *pack = get(get(d,@"files"),key);
            [progress setObject:combine(get(pack,@"spots"),get(progress,key)) forKey:key];
        }
        for (id h in get(d,@"history")) {
            NSString *key = get(h,@"hash");
            [history setObject:h forKey:key];
            [progress setObject:combine(get(h,@"spots"),get(progress,key)) forKey:key];
        }
    }
    for (NSString *hash in progress) {
        NSDictionary *spots = get(progress,hash);
        for (NSMutableDictionary *dest in @[files,history]) {
            id row = get(dest,hash);
            if (row) [dest setObject:combine(@{@"spots":spots},row) forKey:hash];
        }
    }
    NSArray *sorted = [history.allValues sortedArrayUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"date" ascending:NO]]];
    [out setObject:sorted forKey:@"history"];
    return out;
}

NSString *TFBackupReport(void) {
    int total=0, pass=0;
#define CHECK(...) do { total++; if ((__VA_ARGS__)) pass++; } while(0)
    NSDate *now = [NSDate dateWithTimeIntervalSince1970:1000];
    NSString *hash = @"0123456789012345678901234567890123456789";
    NSString *link = [@"magnet:?xt=urn:btih:" stringByAppendingString:hash];
    NSDictionary *spots = @{@"0":@[@90,@100,@0.9,now]};
    NSDictionary *s = @{@"ident":NSUUID.UUID.UUIDString,@"name":@"Teste 日本語",@"savedTorrent":@{@"t":@"Example",@"h":hash,@"magnet":link}};
    NSDictionary *h = @{@"hash":hash,@"title":@"Example",@"name":@"episode",@"file":@0,@"videos":@2,@"magnet":link,@"date":now,@"spots":spots};
    NSDictionary *d = @{@"format":@"TorrentFeed",@"version":@1,@"created":now,@"following":@[s],@"history":@[h],
        @"files":@{hash:@{@"files":@[@{@"index":@0,@"name":@"episode"}],@"spots":spots}},
        @"episodes":@{@"a":@{@"watched":@1,@"date":now}},@"settings":@{@"theme":@1,@"TFRecentSearches":@[@"abc"]}};
    NSDictionary *decoded = TFDecodeBackup(TFEncodeBackup(d));
    CHECK([decoded isEqual:d]);
    CHECK(!TFDecodeBackup([@"{" dataUsingEncoding:NSUTF8StringEncoding]));
    CHECK(!TFDecodeBackup([@"[]" dataUsingEncoding:NSUTF8StringEncoding]));
    CHECK(!TFEncodeBackup(combine(@{@"version":@2},d)));
    id f = @{@"name":@"episode",@"index":@1};
    CHECK(!TFEncodeBackup(combine(@{@"files":@{hash:@{@"files":@[f,f],@"spots":spots}}},d)));
    CHECK(!TFEncodeBackup(combine(@{@"files":@{hash:@{@"files":@[f],@"spots":@{@"1":@[@0,@1,@2]}}}},d)));
    CHECK(!TFEncodeBackup(combine(@{@"settings":@{@"theme":@9}},d)));
    CHECK(!TFEncodeBackup(combine(@{@"settings":@{@"TFInterfaceLanguage":@"invalid"}},d)));
    CHECK(!TFEncodeBackup(combine(@{@"following":@[s,s]},d)));
    CHECK(!TFEncodeBackup(combine(@{@"history":@[h,h]},d)));
    CHECK(!TFEncodeBackup(combine(@{@"history":@[combine(@{@"magnet":@"broken"},h)]},d)));
    CHECK(!TFDecodeBackup([@"{\"format\":\"TorrentFeed\",\"version\":1}" dataUsingEncoding:NSUTF8StringEncoding]));
    CHECK(!TFEncodeBackup(combine(@{@"following":@[combine(@{@"ident":@"../bad"},s)]},d)));
    CHECK(!TFEncodeBackup(combine(@{@"history":@[combine(@{@"spots":@{@"0":@[@1]}},h)]},d)));
    CHECK(!TFEncodeBackup(combine(@{@"settings":@{@"AppleLanguages":@[@"ja"]}},d)));
    CHECK(!TFEncodeBackup(combine(@{@"settings":@{@"searchAdvanced":@{@"year":@[]}}},d)));
    NSDictionary *other = combine(@{@"following":@[combine(@{@"ident":NSUUID.UUID.UUIDString},s)],
        @"settings":@{@"theme":@2,@"TFRecentSearches":@[@"abc",@"xyz"]},
        @"history":@[combine(@{@"spots":@{@"1":@[@11,@90]}},h)]},d);
    NSDictionary *merged = TFMergeBackup(d,other);
    CHECK([get(merged,@"following") count]==1);
    CHECK([get(merged,@"history") count]==1);
    CHECK([get(get(get(merged,@"files"),hash),@"spots") count]==2);
    CHECK([get(get(merged,@"settings"),@"theme") isEqual:@1]);
    CHECK([get(get(merged,@"settings"),@"TFRecentSearches") count]==2);
    CHECK([TFDecodeBackup(TFEncodeBackup(merged)) isEqual:merged]);
    CHECK([TFMergeBackup(merged,other) isEqual:merged]);
#undef CHECK
    return [NSString stringWithFormat:@"Backup %@ | %d/%d local checks\n",pass==total ? @"PASS":@"FAIL",pass,total];
}
