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
    BOOL catalog = [source isEqual:@"yts"] || [source isEqual:@"eztv"];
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
    if ([source isEqual:@"neko"]) return [NSString stringWithFormat:@"https://nekobt.to/api/torznab/api?t=search&q=%@&limit=50", q];
    if ([source isEqual:@"rutor"]) return [@"https://rutor.info/search/0/0/000/0/" stringByAppendingString:q];
    if ([source isEqual:@"tpb"]) return [NSString stringWithFormat:@"https://apibay.org/q.php?q=%@&cat=200", q];
    if ([source isEqual:@"tosho"]) return [@"https://animetosho.org/search?q=" stringByAppendingString:q];
    if ([source isEqual:@"tgx"]) return [@"https://torrentgalaxy.one/get-posts/?keywords=" stringByAppendingString:q];
    if ([source isEqual:@"yts"]) return [NSString stringWithFormat:
        @"https://movies-api.accel.li/api/v2/list_movies.json?query_term=%@&limit=25&sort_by=date_added&order_by=desc", q];
    if ([source isEqual:@"knaben"]) return [NSString stringWithFormat:
        @"https://api.knaben.org/v2/search?q=%@&c=2000000,3000000&s=50&o=date&d=desc", q];
    if (!imdb && Matches(name, @"^tt[0-9]{7,10}$")) imdb = name;
    if (!imdb) return [@"https://api.tvmaze.com/search/shows?q=" stringByAppendingString:q];
    if (!Matches(imdb, @"^tt[0-9]{7,10}$")) return nil;
    return [NSString stringWithFormat:@"https://eztv.wf/api/get-torrents?imdb_id=%@&limit=100&page=1", [imdb substringFromIndex:2]];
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
        item.languageTag = Text(movie, @"language");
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

// Use only fields in the server-rendered search rows. Never evaluate page scripts.
static NSString *Field(NSString *row, NSString *start, NSString *end) {
    if (!row.length) return nil;
    NSRange a = [row rangeOfString:start];
    if (a.location == NSNotFound) return nil;
    NSUInteger pos = NSMaxRange(a);
    NSRange b = [row rangeOfString:end options:0 range:NSMakeRange(pos, row.length-pos)];
    return b.location == NSNotFound ? nil : [row substringWithRange:NSMakeRange(pos,b.location-pos)];
}
static NSString *Unescape(NSString *s) {
    NSArray *entities = @[@"&quot;",@"&#039;",@"&#39;",@"&#x27;",@"&lt;",@"&gt;",@"&nbsp;",@"&amp;"];
    NSArray *text = @[@"\"",@"'",@"'",@"'",@"<",@">",@" ",@"&"];
    for (NSUInteger i=0; i<entities.count; i++)
        s = [s stringByReplacingOccurrencesOfString:[entities objectAtIndex:i] withString:[text objectAtIndex:i]];
    return s;
}
static NSInteger Peers(NSString *value) {
    return MAX(0, [value stringByReplacingOccurrencesOfString:@"," withString:@""].integerValue);
}
static NSArray *PageEntries(NSData *data, BOOL galaxy) {
    if (data.length > 4*1024*1024) return nil;
    NSString *html = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!html.length) return nil;
    NSString *marker = galaxy ? @"<div class=\"tgxtablerow " : @"<div class=\"home_list_entry ";
    NSArray *parts = [html componentsSeparatedByString:marker];
    if (parts.count < 2) {
        NSString *empty = galaxy ? @">0 results for <b>" : @"No items found!";
        return [html rangeOfString:empty].location != NSNotFound ? @[] : nil;
    }
    NSDateFormatter *clock = [NSDateFormatter new];
    clock.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
    clock.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
    clock.dateFormat = galaxy ? @"dd/MM/yy HH:mm" : @"dd/MM/yyyy HH:mm";
    NSMutableArray *out = [NSMutableArray array];
    for (NSUInteger n=1; n<parts.count && n<=100; n++) {
        @autoreleasepool {
            NSString *row = [parts objectAtIndex:n];
            NSString *body = Field(row, @"href=\"magnet:?", @"\"");
            if (!body.length || body.length > 16384) continue;
            AFItem *i = [AFItem new];
            i.originalMagnet = [@"magnet:?" stringByAppendingString:
                [body stringByReplacingOccurrencesOfString:@"&amp;" withString:@"&"]];
            i.infoHash = AFMagnetHash(i.originalMagnet);
            if (!i.infoHash.length) continue;
            NSString *stamp;
            if (galaxy) {
                i.title = Unescape(Field(row, @"<a class=\"txlight\" title=\"", @"\""));
                stamp = Field(row, @"class=\"added-date\">", @"<");
                i.sizeText = [Unescape(Field(row, @"border-radius:4px;\">", @"<")) stringByReplacingOccurrencesOfString:@"\u00a0" withString:@" "];
                NSString *health = Field(row, @"title=\"Seeders/Leechers\">", @"</span>");
                i.seeders = Peers(Field(health, @"color=\"green\"><b>", @"<"));
                i.leechers = Peers(Field(health, @"color=\"#ff0000\"><b>", @"<"));
            } else {
                NSString *link = Field(row, @"class=\"link\"><a href=\"", @"</a>");
                i.pageURL = Web([[link componentsSeparatedByString:@"\""] firstObject]);
                i.title = Unescape(Field([link stringByAppendingString:@"<"], @"\">", @"<"));
                stamp = Field(row, @"Date/time submitted: ", @"\"");
                i.sizeText = Field([Field(row, @"class=\"size\"", @"</div>") stringByAppendingString:@"<"], @">", @"<") ?: ReleaseSize(
                    [[Field(row, @"Total file size: ", @" bytes") stringByReplacingOccurrencesOfString:@"," withString:@""] doubleValue]);
                i.seeders = Peers(Field(row, @"Seeders: ", @" /"));
                i.leechers = Peers(Field(row, @"Leechers: ", @"\""));
            }
            if (!i.title.length || !stamp.length) continue;
            i.date = [clock dateFromString:stamp];
            if (i.date) [out addObject:i];
        }
    }
    return out.count ? out : nil;
}

static NSArray *BayEntries(NSData *data) {
    NSArray *rows = List([NSJSONSerialization JSONObjectWithData:data options:0 error:NULL]);
    if (!rows) return nil;
    NSMutableArray *out = [NSMutableArray array];
    for (id row in rows) {
        if (!Dict(row)) continue;
        NSString *hash = Text(row, @"info_hash").lowercaseString;
        if ([hash isEqual:@"0000000000000000000000000000000000000000"]) {
            if (rows.count == 1 && [Text(row, @"id") isEqual:@"0"]) return @[];
            continue;
        }
        if (hash.length != 40 || !Matches(hash, @"^[a-f0-9]{40}$")) continue;
        AFItem *i = [AFItem new];
        i.infoHash = hash;
        i.title = Text(row, @"name");
        i.category = Text(row, @"category");
        if (i.category.integerValue / 100 != 2) continue;
        i.seeders = Peers(Text(row, @"seeders"));
        i.leechers = Peers(Text(row, @"leechers"));
        i.sizeText = ReleaseSize(Text(row, @"size").doubleValue);
        double stamp = Text(row, @"added").doubleValue;
        if (!i.title.length || stamp <= 0) continue;
        i.date = [NSDate dateWithTimeIntervalSince1970:stamp];
        [out addObject:i];
        if (out.count == 100) break;
    }
    return rows.count && !out.count ? nil : out;
}

// Torznab RSS. Reject truncated feeds so a broken response cannot erase a follow.
@interface TFNekoFeed : NSObject <NSXMLParserDelegate> {
    NSMutableArray *_entries;
    AFItem *_item;
    NSMutableString *_text;
    NSDateFormatter *_clock;
    BOOL _rss, _channel, _sawItem;
}
+ (NSArray *)entries:(NSData *)data;
@end

@implementation TFNekoFeed
+ (NSArray *)entries:(NSData *)data {
    TFNekoFeed *feed = [TFNekoFeed new];
    feed->_entries = [NSMutableArray array];
    feed->_clock = [NSDateFormatter new];
    feed->_clock.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
    feed->_clock.dateFormat = @"EEE, dd MMM yyyy HH:mm:ss Z";
    NSXMLParser *xml = [[NSXMLParser alloc] initWithData:data];
    xml.shouldResolveExternalEntities = NO;
    xml.delegate = feed;
    if (![xml parse] || !feed->_rss || !feed->_channel || (feed->_sawItem && !feed->_entries.count)) return nil;
    return feed->_entries;
}
- (void)parser:(NSXMLParser *)parser didStartElement:(NSString *)name namespaceURI:(NSString *)uri
    qualifiedName:(NSString *)qualified attributes:(NSDictionary *)attributes {
    if ([name isEqual:@"rss"]) _rss = YES;
    if (_rss && [name isEqual:@"channel"]) _channel = YES;
    if ([name isEqual:@"item"]) {
        _sawItem = YES;
        _item = [AFItem new];
    }
    if (!_item) return;
    _text = [NSMutableString string];
    if ([name isEqual:@"torznab:attr"]) {
        NSString *key = [attributes objectForKey:@"name"], *value = [attributes objectForKey:@"value"];
        if ([key isEqual:@"infohash"]) _item.infoHash = value.lowercaseString;
        if ([key isEqual:@"seeders"]) _item.seeders = Peers(value);
        if ([key isEqual:@"leechers"]) _item.leechers = Peers(value);
    }
}
- (void)parser:(NSXMLParser *)parser foundCharacters:(NSString *)text { [_text appendString:text]; }
- (void)parser:(NSXMLParser *)parser foundCDATA:(NSData *)bytes {
    [_text appendString:[[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding] ?: @""];
}
- (void)parser:(NSXMLParser *)parser didEndElement:(NSString *)name namespaceURI:(NSString *)uri qualifiedName:(NSString *)q {
    if (!_item) return;
    NSString *value = [_text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([name isEqual:@"title"]) _item.title = value;
    else if ([name isEqual:@"guid"]) _item.pageURL = Web(value);
    else if ([name isEqual:@"size"]) _item.sizeText = ReleaseSize(value.doubleValue);
    else if ([name isEqual:@"pubDate"]) _item.date = [_clock dateFromString:value];
    else if ([name isEqual:@"link"] && [value hasPrefix:@"magnet:?"]) _item.originalMagnet = value;
    else if ([name isEqual:@"item"]) {
        NSString *hash = AFMagnetHash(_item.originalMagnet);
        if (hash && _item.title.length && _item.date && (!_item.infoHash.length || [_item.infoHash isEqual:hash])
            && _entries.count < 50) {
            _item.infoHash = hash;
            [_entries addObject:_item];
        }
        _item = nil;
    }
    _text = nil;
}
@end

static NSArray *RutorEntries(NSData *data) {
    NSString *html = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!html.length) return nil;
    NSArray *months = @[@"Янв",@"Фев",@"Мар",@"Апр",@"Май",@"Июн",@"Июл",@"Авг",@"Сен",@"Окт",@"Ноя",@"Дек"];
    NSDateFormatter *clock = [NSDateFormatter new];
    clock.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
    clock.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
    clock.dateFormat = @"yyyy-MM-dd";
    NSMutableArray *out = [NSMutableArray array];
    NSArray *rows = [html componentsSeparatedByString:@"<tr class=\""];
    for (NSString *row in rows) {
        if (![row hasPrefix:@"gai\""] && ![row hasPrefix:@"tum\""]) continue;
        @autoreleasepool {
            NSString *body = Field(row, @"href=\"magnet:?", @"\"");
            if (!body.length || body.length > 16384) continue;
            AFItem *item = [AFItem new];
            item.originalMagnet = [@"magnet:?" stringByAppendingString:[body stringByReplacingOccurrencesOfString:@"&amp;" withString:@"&"]];
            item.infoHash = AFMagnetHash(item.originalMagnet);
            NSString *link = Field(row, @"href=\"/torrent/", @"</a>");
            if (!item.infoHash || !link.length) continue;
            item.title = [Unescape(Field([link stringByAppendingString:@"<"], @"\">", @"<"))
                stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (!item.title.length) continue;
            NSString *path = [[link componentsSeparatedByString:@"\""] firstObject];
            item.pageURL = Web([@"https://rutor.info/torrent/" stringByAppendingString:path]);
            NSArray *date = AFWords(Unescape(Field(row, @"<td>", @"</td>")) ?: @"");
            if (date.count != 3) continue;
            NSUInteger month = [months indexOfObject:[date objectAtIndex:1]];
            NSInteger year = [[date lastObject] integerValue];
            if (month == NSNotFound || year < 0 || year > 99) continue;
            item.date = [clock dateFromString:[NSString stringWithFormat:@"%04ld-%02lu-%02ld", (long)(2000+year),
                (unsigned long)month+1, (long)[[date firstObject] integerValue]]];
            if (!item.date) continue;
            NSString *size = [[row componentsSeparatedByString:@"<td align=\"right\">"] lastObject];
            item.sizeText = Unescape([[size componentsSeparatedByString:@"<"] firstObject]);
            item.seeders = Peers(Field(row, @"alt=\"S\" />&nbsp;", @"</span>"));
            item.leechers = Peers(Field(row, @"class=\"red\">&nbsp;", @"</span>"));
            [out addObject:item];
            if (out.count == 100) break;
        }
    }
    if (!out.count && [html rangeOfString:@"Результатов поиска 0 ("].location == NSNotFound) return nil;
    return out;
}

NSArray *TFReadReleases(NSString *source, NSData *data, NSString *query) {
    if (!data.length) return nil;
    if ([source isEqual:@"neko"] || [source isEqual:@"rutor"] || [source isEqual:@"tpb"] || [source isEqual:@"tosho"] || [source isEqual:@"tgx"]) {
        if (data.length > 4*1024*1024) return nil;
        NSArray *entries = [source isEqual:@"neko"] ? [TFNekoFeed entries:data] :
            [source isEqual:@"rutor"] ? RutorEntries(data) :
            [source isEqual:@"tpb"] ? BayEntries(data) : PageEntries(data, [source isEqual:@"tgx"]);
        if (!entries) return nil;
        NSMutableArray *terms = [NSMutableArray array], *filtered = [NSMutableArray array];
        Lookup(query, source, terms);
        for (AFItem *i in entries) {
            i.sourceID = source;
            BOOL keep = YES;
            for (NSString *term in terms)
                if ([i.title rangeOfString:[term substringFromIndex:1] options:NSCaseInsensitiveSearch].location != NSNotFound) keep = NO;
            if (keep) [filtered addObject:i];
        }
        return filtered;
    }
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
