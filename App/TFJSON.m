#import "TFJSON.h"
#import "AFHistory.h"

static NSDictionary *Dict(id x) { return [x isKindOfClass:[NSDictionary class]] ? x : nil; }
static NSArray *List(id x) { return [x isKindOfClass:[NSArray class]] ? x : nil; }
static NSString *Text(id row, NSString *key) {
    id v = [Dict(row) objectForKey:key];
    if ([v isKindOfClass:[NSNumber class]]) return [v stringValue];
    return [v isKindOfClass:[NSString class]] ? v : @"";
}
static BOOL Matches(NSString *s, NSString *pattern) {
    return [s rangeOfString:pattern options:NSRegularExpressionSearch | NSCaseInsensitiveSearch].location != NSNotFound;
}
static NSString *Web(NSString *s) {
    NSURL *u = [NSURL URLWithString:s];
    return u.host.length && [u.scheme.lowercaseString isEqual:@"https"] ? s : nil;
}

// Keep release terms out of the catalogue lookup. Apply them to the returned versions.
static NSString *Lookup(NSString *query, NSString *source, NSMutableArray *terms) {
    NSMutableArray *title = [NSMutableArray array];
    BOOL catalog = ![source isEqual:@"knaben"];
    if (catalog) query = [query stringByReplacingOccurrencesOfString:@"." withString:@" "];
    for (NSString *w in AFWords(query)) {
        if ([w hasPrefix:@"-"] && w.length > 1) { [terms addObject:w]; continue; }
        if (catalog && Matches(w, @"^(s[0-9]{1,2}(e[0-9]{1,3})?|[0-9]{3,4}p|4k|[xh]26[45]|hevc|av1|10-bit|web-dl|webrip|bluray)$")) {
            [terms addObject:w]; continue;
        }
        if (catalog && title.count && Matches(w, @"^[(]?(19|20)[0-9]{2}[)]?$")) {
            if ([source isEqual:@"yts"]) [terms addObject:[w stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"()"]]];
            continue;
        }
        [title addObject:w];
    }
    return [title componentsJoinedByString:@" "];
}

NSString *TFSearchURL(NSString *source, NSString *query, NSString *imdb) {
    NSString *name = Lookup(query, source, nil);
    if (!name.length) return nil;
    NSString *q = AFEncode(name);
    if ([source isEqual:@"yts"]) return [NSString stringWithFormat:
        @"https://movies-api.accel.li/api/v2/list_movies.json?query_term=%@&limit=25&sort_by=date_added&order_by=desc", q];
    if ([source isEqual:@"knaben"]) return [NSString stringWithFormat:
        @"https://api.knaben.org/v2/search?q=%@&c=2000000,3000000&s=50&o=date&d=desc", q];
    if (!imdb && Matches(name, @"^tt[0-9]{7,10}$")) imdb = name;
    if (!imdb) return [@"https://api.tvmaze.com/search/shows?q=" stringByAppendingString:q];
    if (!Matches(imdb, @"^tt[0-9]{7,10}$")) return nil;
    return [NSString stringWithFormat:@"https://eztvx.to/api/get-torrents?imdb_id=%@&limit=100&page=1", [imdb substringFromIndex:2]];
}

static NSString *Normalized(NSString *s) {
    return [[[s lowercaseString] componentsSeparatedByCharactersInSet:
        [[NSCharacterSet alphanumericCharacterSet] invertedSet]] componentsJoinedByString:@""];
}
NSString *TFShowID(NSData *data, NSString *query) {
    if (!data.length) return nil;
    NSArray *hits = List([NSJSONSerialization JSONObjectWithData:data options:0 error:NULL]);
    if (!hits) return nil;
    NSString *title = Normalized(Lookup(query, @"eztv", nil));
    NSString *best = @"";
    NSInteger rank = 0;
    for (id hit in hits) {
        NSDictionary *show = Dict([Dict(hit) objectForKey:@"show"]);
        NSString *code = Text([show objectForKey:@"externals"], @"imdb");
        if (!Matches(code, @"^tt[0-9]{7,10}$")) continue;
        NSString *candidate = Normalized(Text(show, @"name"));
        NSInteger score = [candidate isEqual:title] ? 4 : [candidate hasPrefix:title] ? 1 : 0;
        if (!score) continue;
        NSString *date = Text(show, @"premiered");
        if (date.length >= 4 && [query rangeOfString:[date substringToIndex:4]].location != NSNotFound) score += 2;
        if (score > rank) { best = code; rank = score; }
    }
    return best;
}

static NSString *ReleaseSize(double bytes) {
    if (bytes <= 0) return @"";
    return bytes >= 1073741824 ? [NSString stringWithFormat:@"%.2f GiB", bytes / 1073741824] :
        [NSString stringWithFormat:@"%.1f MiB", bytes / 1048576];
}
static AFItem *Release(NSDictionary *row, NSString *source, NSDictionary *movie, NSDateFormatter *dates) {
    BOOL k = [source isEqual:@"knaben"];
    NSString *magnet = Text(row, k ? @"magnetUrl" : @"magnet_url");
    NSString *hash = Text(row, @"hash").lowercaseString;
    NSString *fromMagnet = [magnet.lowercaseString hasPrefix:@"magnet:?"] ? AFMagnetHash(magnet) : nil;
    if (!hash.length) hash = fromMagnet;
    if (hash.length != 40 || !Matches(hash, @"^[a-f0-9]{40}$") || (fromMagnet && ![hash isEqual:fromMagnet])) return nil;
    AFItem *item = [AFItem new];
    item.sourceID = source;
    item.infoHash = hash;
    if (fromMagnet) item.originalMagnet = magnet;
    item.title = Text(row, @"title");
    item.seeders = MAX(0, Text(row, k ? @"seeders" : @"seeds").integerValue);
    item.leechers = MAX(0, Text(row, @"peers").integerValue);
    item.sizeText = ReleaseSize(Text(row, k ? @"bytes" : @"size_bytes").doubleValue);
    if (movie) {
        NSString *name = Text(movie, @"title_long");
        if (!name.length) {
            if (!Text(movie, @"title").length) return nil;
            name = [NSString stringWithFormat:@"%@ %@", Text(movie, @"title"), Text(movie, @"year")];
        }
        NSMutableArray *parts = [NSMutableArray arrayWithObject:name];
        for (NSString *key in @[@"quality",@"type",@"video_codec"]) if (Text(row,key).length) [parts addObject:Text(row,key)];
        if (Text(row,@"bit_depth").integerValue >= 10) [parts addObject:@"10-bit"];
        item.title = [parts componentsJoinedByString:@" "];
        item.category = @"Movies";
        item.pageURL = Web(Text(movie, @"url"));
        item.torrentURL = Web(Text(row, @"url"));
        if (!item.sizeText.length) item.sizeText = Text(row, @"size");
        // YTS publishes a hash rather than a magnet. Keep DHT discovery available.
        item.originalMagnet = [[item magnet] stringByAppendingString:@"&tr=udp%3A%2F%2Ftracker.opentrackr.org%3A1337%2Fannounce"];
    } else if (k) {
        item.category = Text(row, @"category");
        item.pageURL = Web(Text(row, @"details"));
        item.date = [dates dateFromString:Text(row, @"date")];
    } else {
        item.category = @"TV";
        if (!item.title.length) item.title = Text(row, @"filename");
        item.torrentURL = Web(Text(row, @"torrent_url"));
    }
    if (!k) {
        double timestamp = Text(row, movie ? @"date_uploaded_unix" : @"date_released_unix").doubleValue;
        if (timestamp > 0) item.date = [NSDate dateWithTimeIntervalSince1970:timestamp];
    }
    return item.title.length ? item : nil;
}

NSArray *TFReadReleases(NSString *source, NSData *data, NSString *query) {
    if (!data.length) return nil;
    NSDictionary *root = Dict([NSJSONSerialization JSONObjectWithData:data options:0 error:NULL]);
    BOOL y = [source isEqual:@"yts"], k = [source isEqual:@"knaben"];
    if (y && ![Text(root, @"status") isEqual:@"ok"]) return nil;
    NSDictionary *body = y ? Dict([root objectForKey:@"data"]) : root;
    NSArray *rows = List([body objectForKey:y ? @"movies" : k ? @"hits" : @"torrents"]);
    if (!rows) return !k && [Text(body, y ? @"movie_count" : @"torrents_count") isEqual:@"0"] ? @[] : nil;
    NSDateFormatter *dates = nil;
    if (k) {
        dates = [NSDateFormatter new];
        dates.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
        dates.dateFormat = @"yyyy-MM-dd'T'HH:mm:ssXXXXX";
    }
    NSMutableArray *terms = [NSMutableArray array], *out = [NSMutableArray array];
    Lookup(query, source, terms);
    NSUInteger valid = 0;
    for (id row in rows) {
        if (!Dict(row)) continue;
        NSArray *versions = y ? List([row objectForKey:@"torrents"]) : @[row];
        for (id version in versions) {
            AFItem *item = Release(version, source, y ? row : nil, dates);
            if (!item) continue;
            valid++;
            BOOL keep = YES;
            for (NSString *term in terms) {
                BOOL exclude = [term hasPrefix:@"-"];
                NSString *word = exclude ? [term substringFromIndex:1] : term;
                if ([word.lowercaseString isEqual:@"4k"]) word = @"2160p";
                BOOL found = [item.title rangeOfString:word options:NSCaseInsensitiveSearch].location != NSNotFound;
                if (found == exclude) { keep = NO; break; }
            }
            if (keep) [out addObject:item];
        }
    }
    return rows.count && !valid ? nil : out;
}
