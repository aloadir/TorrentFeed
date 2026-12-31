#import "TFNyaaFeed.h"

NSString *AFFeedURLString(NSString *q, NSString *category, NSString *filter) {
    return [NSString stringWithFormat:@"https://nyaa.si/?page=rss&q=%@&c=%@&f=%@", AFEncode(q ?: @""), category ?: @"0_0", filter ?: @"0"];
}

NSString *TFNyaaMagnet(AFItem *item) {
    if (!item.infoHash.length) return nil;
    NSMutableString *m = [NSMutableString stringWithFormat:@"magnet:?xt=urn:btih:%@&dn=%@", item.infoHash, AFEncode(item.title ?: @"")];
    // The trackers Nyaa puts in its own magnet links (checked 2026-12-22).
    for (NSString *t in @[ @"http://nyaa.tracker.wf:7777/announce", @"udp://open.stealth.si:80/announce",
                           @"udp://tracker.opentrackr.org:1337/announce", @"udp://exodus.desync.com:6969/announce",
                           @"udp://tracker.torrent.eu.org:451/announce" ])
        [m appendFormat:@"&tr=%@", AFEncode(t)];
    return m;
}

#pragma mark - Feed parser

@interface AFFeedParser ()
@property (nonatomic, strong) NSMutableArray *items;
@property (nonatomic, strong) AFItem *item;
@property (nonatomic, strong) NSMutableString *text;
@property (nonatomic) BOOL sawFeed;
@end

@implementation AFFeedParser
+ (NSDateFormatter *)dates {
    static NSDateFormatter *f;
    if (!f) {
        f = [NSDateFormatter new];
        f.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
        f.dateFormat = @"EEE, dd MMM yyyy HH:mm:ss Z";
    }
    return f;
}
+ (AFFeedParser *)run:(NSData *)data error:(NSError **)error {
    AFFeedParser *d = [AFFeedParser new];
    d.items = [NSMutableArray array];
    NSXMLParser *x = [[NSXMLParser alloc] initWithData:data];
    x.delegate = d;
    if (![x parse] && error) *error = x.parserError;
    return d;
}
+ (NSArray *)itemsFromData:(NSData *)data error:(NSError **)error {
    NSError *bad = nil;
    AFFeedParser *d = [self run:data error:&bad];
    if (bad && d.sawFeed) {
        // A stray control character in one title would otherwise stop the whole feed.
        NSMutableData *clean = [NSMutableData dataWithData:data];
        unsigned char *b = clean.mutableBytes;
        for (NSUInteger i = 0; i < clean.length; i++) if (b[i] < 32 && b[i] != 9 && b[i] != 10 && b[i] != 13) b[i] = ' ';
        AFFeedParser *again = [self run:clean error:NULL];
        if (again.items.count >= d.items.count) d = again;
    }
    if (!d.sawFeed || (bad && !d.items.count)) {
        if (error) *error = [NSError errorWithDomain:@"TorrentFeed" code:1 userInfo:
            @{ NSLocalizedDescriptionKey: @"Nyaa answered, but not with a feed. It may be showing a browser check or be down for maintenance." }];
        return nil;
    }
    return d.items;
}
- (void)parser:(NSXMLParser *)p didStartElement:(NSString *)n namespaceURI:(NSString *)u qualifiedName:(NSString *)q attributes:(NSDictionary *)a {
    if ([n isEqualToString:@"rss"]) self.sawFeed = YES;
    if ([n isEqualToString:@"item"]) self.item = [AFItem new];
    self.text = [NSMutableString string];
}
- (void)parser:(NSXMLParser *)p foundCharacters:(NSString *)s { [self.text appendString:s]; }
- (void)parser:(NSXMLParser *)p didEndElement:(NSString *)n namespaceURI:(NSString *)u qualifiedName:(NSString *)q {
    AFItem *i = self.item;
    if (!i) return;
    NSString *t = [self.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([n isEqualToString:@"item"]) {
        if (i.title.length && i.infoHash.length) {
            i.sourceID = @"nyaa";
            i.originalMagnet = TFNyaaMagnet(i);
            [self.items addObject:i];
        }
        self.item = nil;
    }
    else if ([n isEqualToString:@"title"]) i.title = t;
    else if ([n isEqualToString:@"link"]) i.torrentURL = t;
    else if ([n isEqualToString:@"guid"]) i.pageURL = t;
    else if ([n isEqualToString:@"pubDate"]) i.date = [[AFFeedParser dates] dateFromString:t];
    else if ([n isEqualToString:@"nyaa:seeders"]) i.seeders = t.integerValue;
    else if ([n isEqualToString:@"nyaa:leechers"]) i.leechers = t.integerValue;
    else if ([n isEqualToString:@"nyaa:infoHash"]) i.infoHash = t.lowercaseString;
    else if ([n isEqualToString:@"nyaa:category"]) i.category = t;
    else if ([n isEqualToString:@"nyaa:size"]) i.sizeText = t;
    else if ([n isEqualToString:@"nyaa:trusted"]) i.trusted = [t isEqualToString:@"Yes"];
    else if ([n isEqualToString:@"nyaa:remake"]) i.remake = [t isEqualToString:@"Yes"];
}
@end
