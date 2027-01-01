#import "AFCore.h"
#import "TFNyaaFeed.h"

@implementation AFPiece
@end

static BOOL Match(NSString *s, NSString *pattern) {
    return [s rangeOfString:pattern options:NSRegularExpressionSearch | NSCaseInsensitiveSearch].location != NSNotFound;
}
static NSString *Sub(NSString *s, NSString *pattern, NSString *with) {
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:pattern
        options:NSRegularExpressionCaseInsensitive error:NULL];
    return [re stringByReplacingMatchesInString:s options:0 range:NSMakeRange(0, s.length) withTemplate:with];
}

NSArray *AFWords(NSString *s) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *w in [s componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]])
        if (w.length) [out addObject:w];
    return out;
}

// Replace every character of a set with a space.
static NSString *Blank(NSString *s, NSString *chars) {
    return [[s componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:chars]] componentsJoinedByString:@" "];
}

NSString *AFEncode(NSString *s) {
    static NSCharacterSet *ok;
    if (!ok) ok = [NSCharacterSet characterSetWithCharactersInString:
        @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"];
    return [s stringByAddingPercentEncodingWithAllowedCharacters:ok] ?: @"";
}

#pragma mark - Title pieces

// Drop characters that Nyaa's search treats as operators, and loose punctuation at the ends.
static NSString *CleanTerm(NSString *s) {
    s = Blank(s, @"\"|()*~[]{}\\");
    NSMutableArray *words = [NSMutableArray array];
    for (NSString *raw in AFWords(s)) {
        NSString *w = [raw stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"-+!?,.:;'\u2019\u2026"]];
        if (w.length && [w rangeOfCharacterFromSet:[NSCharacterSet alphanumericCharacterSet]].location != NSNotFound)
            [words addObject:w];
    }
    return [words componentsJoinedByString:@" "];
}

#define RES   @"^(\\d{3,4}[pi]|\\d{3,4}x\\d{3,4}|4k)$"
#define CODEC @"^([xh]\\.?26[45]|26[45]|hevc|avc|av1|aac[\\d.]*|flac[\\d.]*|opus[\\d.]*|e-?ac-?3|ddp?[\\d.]*|dts.*|10-?bits?|8-?bits?|hi10p?)$"
#define TECH  @"^(web-?dl|web-?rip|web|blu-?ray|bd-?rip|bd-?remux|dvd-?rip|hdtv|multi-?subs?|multi-?audio|multiple|dual-?audio|dual|batch|repack|proper|uncensored|weekly|subs?|subbed|dubbed)$"
#define SHORTTECH @"^(cr|nf|bd|amzn|dsnp|hidive|adn|hulu|bili|iqiyi|h|ma|tv|raw)$"

@interface AFSplitter : NSObject {
    NSMutableArray *_pieces;
    NSMutableSet *_terms;
    BOOL _hasRes, _hasGroup, _nameOpen, _hasName;
}
@end

@implementation AFSplitter
- (id)init {
    if ((self = [super init])) { _pieces = [NSMutableArray array]; _terms = [NSMutableSet set]; _nameOpen = YES;
#if !__has_feature(objc_arc)
        [_pieces retain]; [_terms retain];
#endif
    }
    return self;
}
- (void)add:(NSString *)text kind:(AFPieceKind)kind on:(BOOL)on {
    NSString *term = CleanTerm(text);
    if (!term.length || [_terms containsObject:term.lowercaseString]) return;
    [_terms addObject:term.lowercaseString];
    AFPiece *p = [AFPiece new];
    p.text = term; p.term = term; p.kind = kind; p.selected = on;
    [_pieces addObject:p];
    if (kind == AFPieceGroup) _hasGroup = YES;
    if (kind == AFPieceName) _hasName = YES;
}
- (BOOL)addTechnical:(NSString *)w {
    if (Match(w, RES)) { [self add:w kind:AFPieceResolution on:!_hasRes]; _hasRes = YES; return YES; }
    if (Match(w, CODEC) || Match(w, TECH)) { [self add:w kind:AFPieceTech on:NO]; return YES; }
    // "x264-GROUP", "WEB-DL-GROUP", "AAC2.0-GROUP"
    NSRange dash = [w rangeOfString:@"-" options:NSBackwardsSearch];
    if (dash.location != NSNotFound && dash.location > 0 && NSMaxRange(dash) < w.length) {
        NSString *l = [w substringToIndex:dash.location], *r = [w substringFromIndex:NSMaxRange(dash)];
        if (Match(l, CODEC) || Match(l, TECH) || Match(l, RES)) {
            [self addTechnical:l];
            if (![self addTechnicalOnly:r]) [self add:r kind:AFPieceGroup on:!_hasGroup];
            return YES;
        }
    }
    return NO;
}
- (BOOL)addTechnicalOnly:(NSString *)w {
    if (!(Match(w, CODEC) || Match(w, TECH) || Match(w, RES))) return NO;
    return [self addTechnical:w];
}
- (void)addBracket:(NSString *)s first:(BOOL)first {
    NSArray *words = AFWords(Blank(s, @",/|+&"));
    BOOL tech = NO;
    for (NSString *w in words) if (Match(w, RES) || Match(w, CODEC)) tech = YES;
    if (first && !tech && words.count && words.count <= 5) { [self add:s kind:AFPieceGroup on:YES]; return; }
    for (NSString *w in words) {
        if (Match(w, @"^[0-9a-f]{8}$") && Match(w, @"\\d")) continue;      // file checksum
        if ([self addTechnical:w]) continue;
        if (Match(w, @"^\\d{1,4}(\\.\\d)?(v\\d)?([-~]\\d{1,4})?$")) { [self add:w kind:Match(w, @"^(19|20)\\d\\d$") ? AFPieceOther : AFPieceEpisode on:NO]; continue; }
        [self add:w kind:AFPieceOther on:NO];
    }
}
- (void)addPlain:(NSString *)s {
    NSArray *words = AFWords(Blank(s, @","));
    BOOL afterDash = NO, afterEpisodeWord = NO;
    for (NSUInteger i = 0; i < words.count; i++) {
        NSString *w = [words objectAtIndex:i];
        if (Match(w, @"^[-–—|~/:+&]+$")) { afterDash = YES; continue; }
        BOOL dash = afterDash, epWord = afterEpisodeWord, last = (i + 1 == words.count);
        afterDash = afterEpisodeWord = NO;
        NSRange e = [w rangeOfString:@"^S\\d{1,2}(?=E\\d)" options:NSRegularExpressionSearch | NSCaseInsensitiveSearch];
        if (e.location != NSNotFound) {
            // Nyaa matches the start of words, so "S02" finds S02E01, S02E02...
            [self add:[w substringWithRange:e] kind:AFPieceSeason on:YES];
            [self add:w kind:AFPieceEpisode on:NO];
            _nameOpen = NO; continue;
        }
        if (Match(w, @"^S\\d{1,2}$")) { [self add:w kind:AFPieceSeason on:_nameOpen]; continue; }
        if (Match(w, @"^(episode|ep)$") && _hasName && !last) { afterEpisodeWord = YES; _nameOpen = NO; continue; }
        BOOL num = Match(w, @"^#?\\d{1,4}(\\.\\d)?(v\\d)?$");
        BOOL range = Match(w, @"^\\d{1,4}[-~]\\d{1,4}$");
        BOOL ep = Match(w, @"^(e|ep|#)\\d{1,4}(v\\d)?$") || (range && _hasName) || (num && (dash || epWord) && _hasName);
        if (!ep && num && last && _hasName && _nameOpen && Match(w, @"^(0\\d{1,3}|\\d\\d)(v\\d)?$")) ep = YES;  // "Title 05 [1080p]"
        if (ep) { [self add:w kind:AFPieceEpisode on:NO]; _nameOpen = NO; continue; }
        if (_hasName && [self addTechnical:w]) { _nameOpen = NO; continue; }
        if (!_nameOpen && Match(w, SHORTTECH)) { [self add:w kind:AFPieceTech on:NO]; continue; }
        if (_nameOpen) [self add:w kind:AFPieceName on:YES];
        else [self add:w kind:AFPieceOther on:NO];
    }
}
- (NSArray *)split:(NSString *)title {
    NSString *s = [title stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    s = Sub(s, @"\\.(mkv|mp4|avi|ts|webm)$", @"");
    s = [s stringByReplacingOccurrencesOfString:@"_" withString:@" "];   // Nyaa treats them the same
    if ([s rangeOfString:@" "].location == NSNotFound) {
        if ([s componentsSeparatedByString:@"."].count > 3) {
            s = Sub(s, @"\\b([xh])\\.(26[45])", @"$1\x01$2");
            s = Sub(s, @"([a-z]\\d)\\.(\\d)(?![\\dp])", @"$1\x01$2");       // AAC2.0
            s = [s stringByReplacingOccurrencesOfString:@"." withString:@" "];
            s = [s stringByReplacingOccurrencesOfString:@"\x01" withString:@"."];
        }
    }
    NSMutableString *run = [NSMutableString string];
    NSUInteger depth = 0, start = 0; BOOL first = YES;
    for (NSUInteger i = 0; i <= s.length; i++) {
        unichar c = i < s.length ? [s characterAtIndex:i] : 0;
        BOOL end = (i == s.length);
        BOOL o = !end && (c == '[' || c == '(' || c == '{' || c == 0x3010 || c == 0x300C);
        BOOL x = !end && depth && (c == ']' || c == ')' || c == '}' || c == 0x3011 || c == 0x300D);
        if (!(end || o || x)) continue;
        [run appendString:[s substringWithRange:NSMakeRange(start, i - start)]];
        start = i + 1;
        if (end || (o && depth == 0) || (x && depth == 1)) {
            NSString *part = [NSString stringWithString:run];
            [run setString:@""];
            if (AFWords(part).count) {
                if (depth) [self addBracket:part first:first]; else [self addPlain:part];
                first = NO;
            }
        } else [run appendString:@" "];
        if (o) depth++; else if (x) depth--;
    }
    return _pieces;
}
@end

NSArray *AFPiecesFromTitle(NSString *title) { return [[AFSplitter new] split:title ?: @""]; }

NSString *AFQueryFromPieces(NSArray *pieces) {
    NSMutableArray *t = [NSMutableArray array];
    for (AFPiece *p in pieces) if (p.selected) [t addObject:p.term];
    return [t componentsJoinedByString:@" "];
}
NSString *AFNameFromPieces(NSArray *pieces) {
    NSMutableArray *t = [NSMutableArray array];
    for (AFPiece *p in pieces)
        if (p.selected && (p.kind == AFPieceName || p.kind == AFPieceSeason)) [t addObject:p.text];
    return t.count ? [t componentsJoinedByString:@" "] : AFQueryFromPieces(pieces);
}
static NSArray *LowerWords(NSString *s) { return AFWords((s ?: @"").lowercaseString); }
BOOL AFQueryHasTerm(NSString *query, NSString *term) {
    NSSet *q = [NSSet setWithArray:LowerWords(query)];
    NSArray *t = LowerWords(term);
    if (!t.count) return NO;
    for (NSString *w in t) if (![q containsObject:w]) return NO;
    return YES;
}
NSString *AFQueryRemovingTerm(NSString *query, NSString *term) {
    NSSet *t = [NSSet setWithArray:LowerWords(term)];
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *w in AFWords(query ?: @"")) if (![t containsObject:w.lowercaseString]) [out addObject:w];
    return [out componentsJoinedByString:@" "];
}

#pragma mark - Search address

NSString *AFFullQuery(NSString *query, NSString *exclude) {
    NSMutableArray *t = [NSMutableArray arrayWithArray:AFWords(query ?: @"")];
    for (NSString *w in AFWords(Blank(exclude ?: @"", @",;"))) {
        NSString *c = CleanTerm(w);
        if (c.length) [t addObject:[@"-" stringByAppendingString:[c stringByReplacingOccurrencesOfString:@" " withString:@" -"]]];
    }
    return [t componentsJoinedByString:@" "];
}
#pragma mark - Items

@implementation AFItem
- (NSArray *)providersForItem { return self.sourceIDs.count ? self.sourceIDs : (self.sourceID.length ? @[self.sourceID] : @[]); }
- (NSDictionary *)dictionary {
    return @{ @"language": self.languageTag ?: @"", @"sources": self.providersForItem, @"source": self.sourceID ?: @"", @"magnet": self.originalMagnet ?: @"",
              @"t": self.title ?: @"", @"h": self.infoHash ?: @"", @"u": self.torrentURL ?: @"", @"p": self.pageURL ?: @"",
              @"z": self.sizeText ?: @"", @"c": self.category ?: @"", @"d": self.date ?: [NSDate dateWithTimeIntervalSince1970:0],
              @"s": @(self.seeders), @"l": @(self.leechers), @"r": @(self.trusted), @"k": @(self.remake) };
}
+ (AFItem *)itemWithDictionary:(NSDictionary *)d {
    AFItem *i = [AFItem new];
    i.title = [d objectForKey:@"t"]; i.infoHash = [d objectForKey:@"h"]; i.torrentURL = [d objectForKey:@"u"]; i.pageURL = [d objectForKey:@"p"]; i.sizeText = [d objectForKey:@"z"];
    i.category = [d objectForKey:@"c"]; i.date = [d objectForKey:@"d"]; i.seeders = [[d objectForKey:@"s"] integerValue]; i.leechers = [[d objectForKey:@"l"] integerValue];
    i.trusted = [[d objectForKey:@"r"] boolValue]; i.remake = [[d objectForKey:@"k"] boolValue];
    // 1.0.0 stored only Nyaa items without a source or magnet.
    i.sourceID = [d objectForKey:@"source"] ?: @"nyaa";
    i.sourceIDs = [d objectForKey:@"sources"];
    i.languageTag = [d objectForKey:@"language"];
    i.originalMagnet = [d objectForKey:@"magnet"];
    if (!i.originalMagnet.length && [i.sourceID isEqualToString:@"nyaa"]) i.originalMagnet = TFNyaaMagnet(i);
    return i;
}
- (double)sizeBytes {
    NSArray *p = AFWords(self.sizeText ?: @"");
    if (p.count < 2) return [self.sizeText doubleValue];
    double v = [[p objectAtIndex:0] doubleValue];
    NSUInteger e = [@"BKMGTP" rangeOfString:[[[p objectAtIndex:1] substringToIndex:1] uppercaseString]].location;
    if (e != NSNotFound) while (e--) v *= 1024;
    return v;
}
- (NSString *)magnet {
    if (self.originalMagnet.length) return self.originalMagnet;
    if (!self.infoHash.length) return nil;
    return [NSString stringWithFormat:@"magnet:?xt=urn:btih:%@&dn=%@", self.infoHash, AFEncode(self.title ?: @"")];
}
- (NSString *)incompatibility {
    NSString *t = self.title ?: @"";
    if (Match(t, @"hevc|(?<![a-z0-9])[xh][. ]?265(?!\\d)")) return @"HEVC";
    if (Match(t, @"(?<![a-z0-9])av1(?![a-z0-9])")) return @"AV1";
    if (Match(t, @"(?<!\\d)10[-_. ]?bits?(?![a-z])|(?<![a-z])hi10p?(?![a-z0-9])")) return @"10-bit";
    if (Match(t, @"(?<!\\d)2160p|(?<![a-z0-9])4k(?![a-z0-9])")) return @"4K";
    return nil;
}
@end

NSArray *AFNewItems(NSArray *items, NSArray *seen, NSDate *baseline) {
    NSSet *s = [NSSet setWithArray:seen ?: @[]];
    NSMutableArray *out = [NSMutableArray array];
    for (AFItem *i in items) {
        if ([s containsObject:i.infoHash ?: @""]) continue;
        if (baseline && [i.date timeIntervalSinceDate:baseline] < -3600) continue;
        [out addObject:i];
    }
    return out;
}

#pragma mark - Order and filters

@implementation AFItemFilter
- (NSInteger)count { return (NSInteger)self.advanced.count + (self.order != AFOrderNewest ? 1 : 0) + (self.span ? 1 : 0) + (self.hideDead ? 1 : 0); }
@end
NSString *AFOrderName(NSInteger o) {
    return [[NSArray arrayWithObjects:@"Newest", @"Oldest", @"Most seeders", @"Largest", @"Smallest", nil] objectAtIndex:o];
}
NSString *AFSpanName(NSInteger s) {
    return [[NSArray arrayWithObjects:@"Any time", @"Last 24 hours", @"Last 7 days", @"Last 30 days", @"Last 3 months", @"Last year", nil] objectAtIndex:s];
}
typedef struct { NSInteger order; } AFOrderContext;
static NSInteger Compare(double x, double y) { return x > y ? NSOrderedAscending : x < y ? NSOrderedDescending : NSOrderedSame; }   // larger first
static NSInteger ItemOrder(id p, id q, void *c) {
    AFItem *a = p, *b = q;
    NSInteger o = ((AFOrderContext *)c)->order, r = NSOrderedSame;
    if (o == AFOrderSeeders) r = Compare(a.seeders, b.seeders);
    else if (o == AFOrderLargest) r = Compare(a.sizeBytes, b.sizeBytes);
    else if (o == AFOrderSmallest) r = Compare(b.sizeBytes, a.sizeBytes);
    if (r != NSOrderedSame) return r;
    r = Compare([a.date timeIntervalSince1970], [b.date timeIntervalSince1970]);
    return o == AFOrderOldest ? -r : r;                 // equal ones: newest first
}
// Compile only selected patterns, once per result batch. Never interpolate user
// input into a pattern except after conversion to an integer.
static NSArray *TFPatterns(NSDictionary *options) {
    if (!options.count) return nil;
    NSMutableArray *patterns = [NSMutableArray array];
    NSDictionary *formats = @{
        @"480p":@"480p|(?:720|854)x480", @"720p":@"720p|1280x720",
        @"1080p":@"1080p|1920x1080|full[ ._-]?hd|fhd", @"2160p":@"2160p|4k|3840x2160",
        @"H.264":@"[xh][ ._-]?264|avc1?", @"H.265":@"[xh][ ._-]?265|hevc", @"AV1":@"av1|av01",
        @"Dual audio":@"dual[ ._-]?(?:[áa]udio|aud)|audio[ ._-]?dual|2[ ._-]?audios?"
    };
    for (NSString *key in @[@"resolution",@"codec",@"dual"]) {
        NSString *value = [options objectForKey:key];
        NSString *body = value ? [formats objectForKey:value] : nil;
        if (body) [patterns addObject:[NSString stringWithFormat:@"(?<![a-z0-9])(?:%@)(?![a-z0-9])",body]];
    }
    NSNumber *season = [options objectForKey:@"season"], *episode = [options objectForKey:@"episode"];
    NSNumber *year = [options objectForKey:@"year"];
    if (year) [patterns addObject:[NSString stringWithFormat:@"(?<![a-z0-9])%ld(?![a-z0-9])",(long)year.integerValue]];
    if (season) [patterns addObject:[NSString stringWithFormat:
        @"(?<![a-z0-9])(?:(?:s|season|temporada|saison|staffel|stagione)[ ._-]*0*%ld(?![0-9])|0*%ldx[0-9])",
        (long)season.integerValue,(long)season.integerValue]];
    if (episode) [patterns addObject:[NSString stringWithFormat:
        @"(?:(?<![a-z])(?:e|ep|[ée]pisode|episódio|episodio|folge|capítulo|capitulo)[ ._-]*|(?<![a-z0-9])[0-9]{1,2}x| - )0*%ld(?![0-9p])",
        (long)episode.integerValue]];
    if ([options objectForKey:@"compatible"])
        [patterns addObject:@"(?i)^(?!.*(?:hevc|(?<![a-z0-9])(?:[xh][. _-]?265|av0?1|4k|8k|vp9|hi10p?|(?:10|12)[ ._-]?bits?|(?:1440|2160|4320)p|3840x2160)(?![a-z0-9]))).*"];
    NSString *lang = [options objectForKey:@"language"];
    if (lang) {
        // Short country/language codes such as IT and DE are common title words.
        // Match them only in explicit tag positions or provider metadata.
        NSDictionary *tokens = @{
            @"PT-BR":@"pt[ ._-]?br|por[ ._-]?br|brazilian[ ._-]?portuguese|português[ ._-]?(?:br|brasil)|dublad[oa][ ._-]?br",
            @"Portuguese":@"pt[ ._-]?(?:pt|br)|portugu[eê]s(?:e)?|dublad[oa]|por[ ._-]?br",
            @"English":@"eng|english", @"Spanish":@"spa|esp|spanish|español|castellano|latino",
            @"French":@"fra|fre|french|français", @"Italian":@"ita|italian[oa]?",
            @"Japanese":@"jpn|japanese", @"Russian":@"rus|russian|русский",
            @"German":@"ger|deu|german|deutsch"
        };
        NSDictionary *codes = @{@"English":@"en", @"Portuguese":@"pt|por", @"Spanish":@"es",
            @"French":@"fr", @"Italian":@"it", @"Japanese":@"ja", @"Russian":@"ru", @"German":@"de"};
        NSString *body = [tokens objectForKey:lang], *code = [codes objectForKey:lang];
        if (body) {
            NSString *pattern = [NSString stringWithFormat:@"(?<![a-z0-9])(?:%@)(?![a-z0-9])",body];
            if (code) pattern = [pattern stringByAppendingFormat:@"|(?:\\[|\\(|A=|,|\\+)(?:%@)(?=[,;\\]\\)+])",code];
            [patterns addObject:pattern];
        }
    }
    NSMutableArray *compiled = [NSMutableArray array];
    for (NSString *p in patterns) {
        NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:p
            options:NSRegularExpressionCaseInsensitive error:NULL];
        if (re) [compiled addObject:re];
    }
    return compiled;
}

static NSTextCheckingResult *GroupMatch(NSString *title, NSString *pattern);

// Only explicit markers qualify. A partial range does not establish a full season.
static NSString *TFReleaseScope(NSString *raw) {
    NSString *t = [[raw stringByReplacingOccurrencesOfString:@"." withString:@" "] stringByReplacingOccurrencesOfString:@"_" withString:@" "];
    NSTextCheckingResult *season = GroupMatch(t,@"\\b(?:s|seasons?|temporadas?|saisons?|staffel|stagione)\\s*\\d{1,2}(?!\\d)(?=\\b|e)");
    NSTextCheckingResult *episode = GroupMatch(t,@"(?:\\b(?:s\\d{1,2}\\s*)?(?:e|ep|[ée]pisode|epis[óo]dio|folge|cap[íi]tulo)\\s*[- ]?\\s*\\d{1,4}|\\b\\d{1,2}x\\d{1,3}|\\s-\\s+\\d{1,3})(?:v\\d+)?(?=\\b|e\\d)");
    if (episode) {
        NSString *tail = [t substringFromIndex:NSMaxRange(episode.range)];
        if (GroupMatch(tail,@"^\\s*(?:e\\d+|(?:[-+~,&]|to)\\s*(?:s\\d{1,2})?(?:e|ep|episode)?\\s*\\d{1,3}\\b|(?:s\\d{1,2})?e(?:p|pisode)?\\s*\\d+)"))
            return season && GroupMatch(t,@"\\b(?:complete|completa|integrale)\\b") ? @"Seasons" : nil;
        return @"Episodes";
    }
    if (GroupMatch(t,@"\\b(?:episodes|eps)\\s*\\d+")) return nil;
    return season || GroupMatch(t,@"\\b(?:complete season|season pack|temporada completa|saison compl[èe]te|staffel komplett)\\b") ? @"Seasons" : nil;
}

static BOOL TFMatchesAdvanced(AFItem *item, NSDictionary *options, NSArray *patterns) {
    if (!options.count) return YES;
    NSString *scope = [options objectForKey:@"scope"];
    if (scope && ![TFReleaseScope(item.title ?: @"") isEqual:scope]) return NO;
    if ([options objectForKey:@"seeders"] && item.seeders < [[options objectForKey:@"seeders"] integerValue]) return NO;
    NSNumber *lo = [options objectForKey:@"min"], *hi = [options objectForKey:@"max"];
    if (lo || hi) {
        double size = item.sizeBytes / 1048576.0;
        if (size <= 0 || size < lo.doubleValue || (hi && size > hi.doubleValue)) return NO;
    }
    NSString *title = item.title ?: @"";
    if (item.languageTag.length && [options objectForKey:@"language"])
        title = [title stringByAppendingFormat:@" [%@]",item.languageTag];
    for (NSRegularExpression *re in patterns)
        if (![re firstMatchInString:title options:0 range:NSMakeRange(0,title.length)]) return NO;
    NSString *kind = [options objectForKey:@"type"];
    if (!kind) return YES;
    NSString *category = item.category ?: @"";
    NSArray *ids = item.providersForItem;
    if ([kind isEqual:@"Anime"])
        return [ids containsObject:@"tosho"] || [ids containsObject:@"neko"] || Match(category,@"^anime") ||
            Match(title,@"\\banime\\b");
    if ([kind isEqual:@"Series"])
        return scope || [ids containsObject:@"eztv"] || Match(category,@"^(?:tv|series)\\b|^(?:205|208)$") ||
            Match(title,@"(?<![a-z0-9])(?:s[0-9]{1,2}(?:e[0-9]+)?|[0-9]{1,2}x[0-9]{1,3}|season[ ._-]*[0-9]+|temporada[ ._-]*[0-9]+)(?![0-9])");
    return [ids containsObject:@"yts"] || Match(category,@"^movies?\\b|^(?:201|202|207)$") ||
        Match(title,@"\\b(?:movie|film|filme)\\b");
}

NSArray *AFFilterItems(NSArray *items, AFItemFilter *f, NSDate *now) {
    NSArray *patterns = TFPatterns(f.advanced);
    static const double days[AFSpanCount] = { 0, 1, 7, 30, 91, 365 };
    // If the iPad's clock runs behind, count back from the newest upload instead.
    NSTimeInterval end = [now timeIntervalSince1970];
    for (AFItem *i in items) if ([i.date timeIntervalSince1970] > end) end = [i.date timeIntervalSince1970];
    NSTimeInterval from = f.span > 0 && f.span < AFSpanCount ? end - days[f.span] * 86400 : 0;
    NSMutableArray *out = [NSMutableArray array];
    for (AFItem *i in items) {
        if (f.hideDead && i.seeders <= 0) continue;
        if (!TFMatchesAdvanced(i, f.advanced, patterns)) continue;
        if (from > 0 && (!i.date || [i.date timeIntervalSince1970] < from)) continue;
        [out addObject:i];
    }
    AFOrderContext c = { f.order };
    return [out sortedArrayUsingFunction:ItemOrder context:&c];
}
NSString *AFCountText(NSInteger total, NSInteger shown, BOOL full) {
    NSString *s = shown == total ? [NSString stringWithFormat:@"%ld %@", (long)total, total == 1 ? @"result" : @"results"]
                                 : [NSString stringWithFormat:@"%ld of %ld results shown", (long)shown, (long)total];
    return full ? [s stringByAppendingString:@". Nyaa sends only the 75 newest; add words to find older ones."] : s;
}

NSInteger AFFixedOffset(NSString *name, NSInteger offset, NSInteger dst, NSDate *d) {
    if (dst <= 0 || [d timeIntervalSince1970] < 1551409200) return offset;    // March 2019
    NSArray *z = [NSArray arrayWithObjects:@"America/Sao_Paulo", @"America/Campo_Grande", @"America/Cuiaba", @"Brazil/East", @"Brazil/West", nil];
    return [z containsObject:name ?: @""] ? offset - dst : offset;
}
NSTimeZone *AFFixedZone(NSTimeZone *z, NSDate *d) {
    NSInteger o = [z secondsFromGMTForDate:d], f = AFFixedOffset(z.name, o, (NSInteger)[z daylightSavingTimeOffsetForDate:d], d);
    return f == o ? z : [NSTimeZone timeZoneForSecondsFromGMT:f];
}

// Run the same local filtering path as Search without using saved preferences.
NSString *TFAdvancedReport(void) {
    AFItem *a = [AFItem new], *b = [AFItem new], *c = [AFItem new];
    a.title = @"Sample.S02E03.720p.x264.PT-BR.Dual.Audio";
    a.seeders = 8; a.sizeText = @"1 GiB"; a.category = @"TV";
    b.title = @"Sample 2160p HEVC"; b.sizeText = @"4 GiB";
    b.sourceID = @"yts"; b.languageTag = @"en";
    c.title = @"[Group] Sample - 03 [1080p] AV1"; c.sourceID = @"neko";
    NSArray *rows = @[a,b,c];
    NSDictionary *all = @{@"type":@"Series", @"resolution":@"720p", @"codec":@"H.264",
        @"language":@"PT-BR", @"dual":@"Dual audio", @"season":@2, @"episode":@3,
        @"min":@1024, @"max":@1024, @"seeders":@8, @"compatible":@"On"};
    NSArray *cases = @[
        @[all,@[a]], @[@{@"season":@1},@[]], @[@{@"episode":@3},@[a,c]],
        @[@{@"episode":@30},@[]], @[@{@"language":@"PT-BR"},@[a]],
        @[@{@"language":@"English"},@[b]], @[@{@"dual":@"Dual audio"},@[a]],
        @[@{@"type":@"Movies"},@[b]], @[@{@"type":@"Anime"},@[c]],
        @[@{@"resolution":@"2160p"},@[b]], @[@{@"codec":@"H.265"},@[b]],
        @[@{@"codec":@"AV1"},@[c]], @[@{@"compatible":@"On"},@[a]],
        @[@{@"min":@1025},@[b]], @[@{@"max":@1023},@[]], @[@{@"seeders":@9},@[]],
        @[@{@"resolution":@"480p"},@[]], @[@{@"type":@"Series"},@[a]],
        @[@{@"codec":@"H.264"},@[a]], @[@{@"language":@"Portuguese"},@[a]],
        @[@{},rows]
    ];
    AFItemFilter *filter = [AFItemFilter new];
    NSMutableArray *failed = [NSMutableArray array];
    for (NSArray *pair in cases) {
        filter.advanced = [pair firstObject];
        NSArray *actual = AFFilterItems(rows, filter, [NSDate date]);
        NSArray *expected = [pair lastObject];
        if (actual.count != expected.count || ![[NSSet setWithArray:actual] isEqual:[NSSet setWithArray:expected]] ||
            filter.count != (NSInteger)filter.advanced.count)
            [failed addObject:[filter.advanced.allKeys componentsJoinedByString:@"+"]];
    }
    NSArray *examples = @[
        @[@"Show S01E03",@"Episodes"], @[@"Show Episode3",@"Episodes"], @[@"Show Episode 03",@"Episodes"],
        @[@"Show 1x03 1080p",@"Episodes"], @[@"Show - 03 [720p]",@"Episodes"],
        @[@"Show Season 2 Episode 1",@"Episodes"], @[@"Show.S01.E03",@"Episodes"],
        @[@"The Pitt - Season 1 - Mp4 x264 AC3 1080p",@"Seasons"],
        @[@"The Expanse - S01 (2015-2016) SD",@"Seasons"], @[@"Show - Saison 3 - 1080p",@"Seasons"],
        @[@"Show Temporada 2 Completa",@"Seasons"], @[@"Show S01 Complete",@"Seasons"],
        @[@"Show S01E01-E05",@""], @[@"Show S01E01E02",@""], @[@"Movie 2024 1920x1080",@""],
        @[@"Show S01E01-E10 Complete",@"Seasons"], @[@"Show S01 1080p",@"Seasons"]
    ];
    for (NSArray *example in examples) {
        AFItem *item = [AFItem new]; item.title = example.firstObject;
        for (NSString *choice in @[@"Episodes",@"Seasons"]) {
            filter.advanced = @{@"scope":choice};
            if (AFFilterItems(@[item],filter,[NSDate date]).count != (NSUInteger)[choice isEqual:example.lastObject]) {
                [failed addObject:item.title]; break;
            }
        }
    }
    NSUInteger total = cases.count + examples.count;
    return [NSString stringWithFormat:@"Advanced filters %@ | %@/%@ local checks%@\n",
        failed.count ? @"FAIL" : @"PASS", @(total-failed.count), @(total),
        failed.count ? [@" | Check " stringByAppendingString:[failed componentsJoinedByString:@", "]] : @""];
}

@implementation TFReleaseGroup
@end

NSArray *TFLanguageChoices(void) {
    return @[@"PT-BR",@"Portuguese",@"English",@"Spanish",@"French",@"Italian",@"Japanese",@"Russian",@"German"];
}

// Called on the main thread. Reuse compiled expressions across progressive updates.
static NSRegularExpression *GroupPattern(NSString *pattern) {
    static NSMutableDictionary *cache;
    if (!cache) cache = [NSMutableDictionary new];
    NSRegularExpression *re = [cache objectForKey:pattern];
    if (!re) {
        re = [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:NULL];
        [cache setObject:re forKey:pattern];
    }
    return re;
}
static NSTextCheckingResult *GroupMatch(NSString *title, NSString *pattern) {
    return [GroupPattern(pattern) firstMatchInString:title options:0 range:NSMakeRange(0,title.length)];
}
static NSString *GroupClean(NSString *s, NSString *pattern, NSString *replacement) {
    return [GroupPattern(pattern) stringByReplacingMatchesInString:s options:0 range:NSMakeRange(0,s.length) withTemplate:replacement];
}
static NSString *GroupPart(NSString *title, NSTextCheckingResult *m, NSUInteger index) {
    if (!m || [m rangeAtIndex:index].location == NSNotFound) return nil;
    return [title substringWithRange:[m rangeAtIndex:index]];
}

static NSString *Identify(AFItem *i, TFReleaseGroup *g) {
    NSString *title = GroupClean(i.title ?: @"", @"^\\s*(?:\\[[^\\]]+\\]\\s*)+", @"");
    title = GroupClean(title, @"[._]+", @" ");
    // An explicit season and episode take precedence over movie years and tags.
    NSTextCheckingResult *pair = GroupMatch(title, @"\\b(?:s(?:eason)?|temporada)\\s*(\\d{1,2})[ -]*(?:e(?:p(?:isode)?)?|epis[óo]dio)\\s*(\\d{1,4})(?!\\d)");
    if (!pair) pair = GroupMatch(title, @"\\b(\\d{1,2})x(\\d{1,3})\\b");
    NSTextCheckingResult *season = pair ? nil : GroupMatch(title, @"\\b(?:s(?:eason)?|temporada)\\s*(\\d{1,2})\\b");
    NSTextCheckingResult *episode = pair || season ? nil : GroupMatch(title, @"(?:\\s+-\\s+|\\b(?:episode|ep|epis[óo]dio)\\s*)(\\d{1,3})(?:v\\d+)?\\b");
    NSTextCheckingResult *marker = pair ?: season ?: episode;
    NSString *name = marker ? [title substringToIndex:marker.range.location] : title;
    NSTextCheckingResult *year = GroupMatch(name, @"(?<=\\s)[(\\[]?((?:19|20)\\d{2})\\b");
    NSString *yr = GroupPart(name,year,1);
    if (year) name = [name substringToIndex:year.range.location];
    NSTextCheckingResult *tag = GroupMatch(name, @"\\b(?:480p|720p|1080p|2160p|4k|web[ -]?(?:dl|rip)|blu[ -]?ray|bdrip|[hx] ?26[45]|hevc|av1)\\b");
    if (tag) name = [name substringToIndex:tag.range.location];
    name = [[AFWords(name) componentsJoinedByString:@" "] stringByTrimmingCharactersInSet:
            [NSCharacterSet characterSetWithCharactersInString:@" -()[]"]];
    NSString *base = [GroupClean(name.lowercaseString, @"[^\\p{L}\\p{N}]+", @" ") stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    g.season = g.episode = -1;
    // Do not attach a multi-episode pack or an uncertain title to a single episode.
    BOOL pack = marker && GroupMatch([title substringFromIndex:NSMaxRange(marker.range)],
        @"^(?:\\s*[-~+]\\s*(?:s\\d+)?e?\\d{1,3}\\b|[es]\\d+)");
    if (!base.length || pack || (!marker && !year && !tag)) {
        g.label = i.title ?: @"Untitled";
        g.key = [NSString stringWithFormat:@"single/%@",i.infoHash.length ? i.infoHash : [NSString stringWithFormat:@"%p",i]];
        return g.key;
    }
    if (pair || season) g.season = GroupPart(title,pair ?: season,1).integerValue;
    if (pair || episode) g.episode = GroupPart(title,pair ?: episode,pair ? 2 : 1).integerValue;
    NSString *family = [NSString stringWithFormat:@"%@/%@/%@",marker ? @"series" : @"film",base,yr ?: @""];
    g.key = [NSString stringWithFormat:@"%@/%@/%@",family,@(g.season),@(g.episode)];
    NSMutableString *label = [NSMutableString stringWithString:name];
    if (yr) [label appendFormat:@" (%@)",yr];
    g.seriesTitle = label;
    if (g.season >= 0) [label appendFormat:@" · S%02ld",(long)g.season];
    if (g.episode >= 0) [label appendFormat:@"%@E%02ld",g.season < 0 ? @" · " : @"",(long)g.episode];
    g.label = label;
    return family;
}

NSString *TFCleanQuery(NSString *text) {
    NSString *q = text ?: @"";
    if (![q containsString:@"\""] && ![q containsString:@"://"])
        q = GroupClean(q,@"_+|(?<!\\d)\\.+|\\.+(?!\\d)",@" ");
    return [AFWords(q) componentsJoinedByString:@" "];
}

static NSString *Aliases(NSString *s) {
    s = GroupClean(s,@"\\b(?:saison|staffel|stagione|temporada)\\s*(?=\\d)",@"Season ");
    s = GroupClean(s,@"\\b(?:[ée]pisode|epis[óo]dio|folge|cap[íi]tulo)\\s*(?=\\d)",@"Episode ");
    return GroupClean(s,@"\\b(\\d{1,2})x(\\d{1,3})\\b",@"S$1E$2");
}
static NSString *QueryKey(NSString *s) {
    s = Aliases(TFCleanQuery(s).lowercaseString);
    s = GroupClean(s,@"\\b(?:s|season)\\s*0*(\\d{1,2})(?=\\b|e)",@"s$1 ");
    s = GroupClean(s,@"\\b(?:e|ep|episode)\\s*0*(\\d+)\\b",@"e$1");
    return [AFWords(s.lowercaseString) componentsJoinedByString:@" "];
}
NSArray *TFRecentMatches(NSArray *history, NSString *input) {
    NSString *key = QueryKey(input);
    NSArray *words = AFWords(key);
    NSMutableArray *rows = [NSMutableArray array];
    for (NSString *q in history) {
        if (![q isKindOfClass:NSString.class] || !q.length) continue;
        NSString *candidate = words.count ? QueryKey(q) : @"";
        BOOL ok = YES;
        for (NSString *word in words) {
            if ([candidate rangeOfString:word options:NSDiacriticInsensitiveSearch].location==NSNotFound &&
                [q rangeOfString:word options:NSDiacriticInsensitiveSearch|NSCaseInsensitiveSearch].location==NSNotFound) { ok=NO; break; }
        }
        if (ok) [rows addObject:q];
        if (rows.count==25) break;
    }
    return rows;
}
NSArray *TFRecordQuery(NSArray *history, NSString *input) {
    NSString *key = QueryKey(input);
    if (!key.length) return history ?: @[];
    NSMutableArray *result = [NSMutableArray arrayWithObject:input];
    for (NSString *old in history) {
        if ([old isKindOfClass:NSString.class] && old.length && ![QueryKey(old) isEqual:key]) [result addObject:old];
        if (result.count==25) break;
    }
    return result;
}

// Work on a copy. Search releases, follow queries and the history records stay verbatim.
static TFReleaseGroup *DisplayGroup(NSString *raw) {
    AFItem *item = [AFItem new];
    NSString *s = Aliases(TFCleanQuery(raw));
    s = GroupClean(s,@"(^|\\s)E(\\d{1,3})\\b",@"$1Episode $2");
    item.title = s;
    TFReleaseGroup *g = [TFReleaseGroup new];
    Identify(item,g);
    if (g.episode>=0 && ![TFReleaseScope(s) isEqual:@"Episodes"]) {
        g.episode = -1;
        g.label = raw;
    }
    if ([g.key hasPrefix:@"single/"]) g.label = raw;
    return g;
}
NSString *TFVideoTitle(NSString *parent, NSString *filename, NSString **episodeKey) {
    TFReleaseGroup *g = DisplayGroup(parent);
    NSString *stem = filename.lastPathComponent.stringByDeletingPathExtension;
    if (stem.length) {
        NSString *name = Aliases(TFCleanQuery(stem));
        if (g.seriesTitle.length && GroupMatch(name,@"^(?:s\\d{1,2}\\s*e|season\\s*\\d+|e(?:p|pisode)?\\s*\\d+|\\d{1,3}$)")) {
            if (GroupMatch(name,@"^\\d{1,3}$")) name = [@"Episode " stringByAppendingString:name];
            name = [NSString stringWithFormat:@"%@ %@",g.seriesTitle,name];
        }
        // Some season packs number files as "Show 09 - Episode name".
        if (g.season>=0 && g.seriesTitle.length) {
            NSString *stripped = GroupClean(name,@"^(?:\\[[^\\]]+\\]\\s*)+",@"");
            NSTextCheckingResult *number = GroupMatch(stripped,@"^(.+?)\\s+(\\d{1,3})(?:v\\d+)?(?:\\s+-\\s+|$)");
            if (number && [QueryKey(GroupPart(stripped,number,1)) isEqual:QueryKey(g.seriesTitle)])
                name = [NSString stringWithFormat:@"%@ Episode %@",g.seriesTitle,GroupPart(stripped,number,2)];
        }
        TFReleaseGroup *file = DisplayGroup(name);
        if (file.episode>=0 && file.season<0 && g.season>=0 && g.seriesTitle.length)
            file = DisplayGroup([NSString stringWithFormat:@"%@ S%ldE%ld",g.seriesTitle,(long)g.season,(long)file.episode]);
        if (file.episode>=0 || (g.episode<0 && g.season<0 && file.season>=0)) g = file;
    }
    if (episodeKey) *episodeKey = g.episode>=0 ? g.key : nil;
    return g.label.length ? g.label : parent;
}
NSString *TFSearchDisplayName(NSString *name) {
    return name.length ? DisplayGroup(name).label : @"Saved search";
}
NSString *TFFollowTitle(AFItem *item) {
    return DisplayGroup(item.title).label ?: item.title;
}

BOOL TFFollowSeries(AFItem *item) {
    if (TFReleaseScope(item.title ?: @"")) return YES;
    if (GroupMatch(item.title ?: @"", @"(?<![a-z0-9])s[0-9]{1,2}e[0-9]{1,4}")) return YES;
    return [Identify(item,[TFReleaseGroup new]) hasPrefix:@"series/"];
}


static NSInteger EpisodeOrder(id x, id y, void *unused) {
    TFReleaseGroup *a = x, *b = y;
    if (a.season != b.season) return a.season < b.season ? NSOrderedAscending : NSOrderedDescending;
    if (a.episode != b.episode) return a.episode < b.episode ? NSOrderedAscending : NSOrderedDescending;
    return NSOrderedSame;
}
static NSInteger ReleaseOrder(id x, id y, void *context) {
    AFItem *a = x, *b = y;
    NSDictionary *scores = (__bridge NSDictionary *)context;
    NSInteger lhs = [[scores objectForKey:a.infoHash ?: @""] integerValue];
    NSInteger rhs = [[scores objectForKey:b.infoHash ?: @""] integerValue];
    if (lhs != rhs) return lhs > rhs ? NSOrderedAscending : NSOrderedDescending;
    if (a.seeders != b.seeders) return a.seeders > b.seeders ? NSOrderedAscending : NSOrderedDescending;
    return [(a.infoHash ?: @"") compare:b.infoHash ?: @""];
}

NSArray *TFReleaseGroups(NSArray *items, NSString *preferredLanguage) {
    NSMutableDictionary *families = [NSMutableDictionary dictionary], *rows = [NSMutableDictionary dictionary];
    NSMutableArray *order = [NSMutableArray array], *out = [NSMutableArray array];
    NSDictionary *language = preferredLanguage.length ? @{@"language":preferredLanguage} : nil;
    NSArray *langPatterns = TFPatterns(language);
    NSDictionary *safe = @{@"compatible":@"On"};
    NSArray *safePatterns = TFPatterns(safe);
    for (AFItem *i in items) {
        TFReleaseGroup *g = [TFReleaseGroup new];
        NSString *family = Identify(i,g);
        g.family = family;
        NSMutableArray *bucket = [rows objectForKey:g.key];
        if (!bucket) {
            bucket = [NSMutableArray array];
            [rows setObject:bucket forKey:g.key];
            if (![families objectForKey:family]) {
                [order addObject:family];
                [families setObject:[NSMutableArray array] forKey:family];
            }
            [[families objectForKey:family] addObject:g];
        }
        [bucket addObject:i];
    }
    for (NSString *family in order) {
        for (TFReleaseGroup *g in [[families objectForKey:family] sortedArrayUsingFunction:EpisodeOrder context:NULL]) {
            NSArray *bucket = [rows objectForKey:g.key];
            if (bucket.count > 1) {
                NSMutableDictionary *scores = [NSMutableDictionary dictionary];
                for (AFItem *item in bucket) {
                    NSInteger score = TFMatchesAdvanced(item,safe,safePatterns) ? 4 : 0;
                    if (item.seeders > 0) score += 2;
                    if (language && TFMatchesAdvanced(item,language,langPatterns)) score++;
                    [scores setObject:@(score) forKey:item.infoHash ?: @""];
                }
                bucket = [bucket sortedArrayUsingFunction:ReleaseOrder context:(__bridge void *)scores];
            }
            g.releases = bucket;
            [out addObject:g];
        }
    }
    return out;
}

NSString *TFReleaseDetails(AFItem *item) {
    NSString *t = item.title ?: @"";
    NSMutableArray *labels = [NSMutableArray array];
    NSTextCheckingResult *res = GroupMatch(t, @"\\b(?:480p|720p|1080p|2160p|4k|1280x720|1920x1080|3840x2160)\\b");
    if (res) [labels addObject:GroupPart(t,res,0)];
    if (GroupMatch(t,@"\\b(?:[hx][. ]?264|avc)\\b")) [labels addObject:@"H.264"];
    else if (GroupMatch(t,@"\\b(?:[hx][. ]?265|hevc)\\b")) [labels addObject:@"H.265"];
    else if (GroupMatch(t,@"\\bav0?1\\b")) [labels addObject:@"AV1"];
    // Use the same language markers as the Filter menu, including provider tags.
    static NSDictionary *languagePatterns;
    if (!languagePatterns) {
        NSMutableDictionary *map = [NSMutableDictionary dictionary];
        for (NSString *name in TFLanguageChoices())
            [map setObject:TFPatterns(@{@"language":name}) forKey:name];
        languagePatterns = map;
    }
    for (NSString *name in TFLanguageChoices()) {
        if ([name isEqual:@"Portuguese"] && [labels containsObject:@"PT-BR"]) continue;
        if (TFMatchesAdvanced(item,@{@"language":name},[languagePatterns objectForKey:name]))
            [labels addObject:name];
    }
    if (GroupMatch(t,@"\\bdual[ ._-]?[áa]udio\\b")) [labels addObject:@"Dual audio"];
    return [labels componentsJoinedByString:@" · "];
}

static AFItem *SampleRelease(NSString *title, NSInteger peers, NSString *key) {
    AFItem *i = [AFItem new];
    i.title = title; i.seeders = peers; i.infoHash = key;
    return i;
}
NSString *TFGroupingReport(void) {
    AFItem *a = SampleRelease(@"North.Star.S01E02.1080p.ENG.x264", 41, @"a");
    AFItem *b = SampleRelease(@"[Group] North Star 1x02 720p PT-BR H.264", 6, @"b");
    AFItem *c = SampleRelease(@"North Star Season 1 Episode 2 PT-BR HEVC", 99, @"c");
    AFItem *d = SampleRelease(@"North Star S01E02 PT-BR 720p", 0, @"d");
    NSArray *versions = @[c,d,b,a];
    NSArray *groups = TFReleaseGroups(versions,@"PT-BR");
    TFReleaseGroup *first = groups.firstObject;
    TFReleaseGroup *any = TFReleaseGroups(versions,nil).firstObject;
    NSArray *series = TFReleaseGroups(@[SampleRelease(@"North Star S10E02",3,@"e"),
        SampleRelease(@"North Star S01E10",3,@"f"),a,SampleRelease(@"North Star S02E02",3,@"g")],nil);
    NSArray *films = TFReleaseGroups(@[SampleRelease(@"Orbit.1980.1080p",1,@"h"),
        SampleRelease(@"Orbit (1980) [720p]",4,@"i"),SampleRelease(@"Orbit (2020) 4K",3,@"j")],nil);
    TFReleaseGroup *movie = films.firstObject;
    NSArray *packs = TFReleaseGroups(@[a,SampleRelease(@"North Star S01E02-E05",1,@"k"),
        SampleRelease(@"North Star S01 Complete",2,@"l")],nil);
    NSArray *anime = TFReleaseGroups(@[SampleRelease(@"[Team] Sky - 10 [720p]",3,@"m"),
        SampleRelease(@"Sky - 02 [1080p]",1,@"n")],nil);
    TFReleaseGroup *early = anime.firstObject;
    NSArray *checks = @[
        @(groups.count == 1 && first.releases.count == 4),
        @(first.season == 1 && first.episode == 2),
        @(first.releases.firstObject == b), @(any.releases.firstObject == a),
        @(first.releases.lastObject == c),
        @([[NSSet setWithArray:first.releases] isEqual:[NSSet setWithArray:versions]]),
        @([[series valueForKey:@"season"] isEqual:@[@1,@1,@2,@10]]),
        @([[series valueForKey:@"episode"] isEqual:@[@2,@10,@2,@2]]),
        @(films.count == 2 && movie.releases.count == 2),
        @([movie.label isEqual:@"Orbit (1980)"]), @(packs.count == 3),
        @(anime.count == 2 && early.episode == 2),
        @([TFReleaseDetails(b) rangeOfString:@"PT-BR"].location != NSNotFound)
    ];
    NSMutableArray *failed = [NSMutableArray array];
    for (NSUInteger n=0; n<checks.count; ++n)
        if (![[checks objectAtIndex:n] boolValue]) [failed addObject:@(n+1)];
    return [NSString stringWithFormat:@"Release grouping %@ | %@/%@ local checks%@\n",
        failed.count ? @"FAIL" : @"PASS", @(checks.count-failed.count), @(checks.count),
        failed.count ? [NSString stringWithFormat:@" | failed %@",failed] : @""];
}

NSString *TFIntelligentReport(void) {
    NSMutableArray *history = [NSMutableArray array];
    for (int i=0;i<25;i++) [history addObject:[NSString stringWithFormat:@"Query %d",i]];
    NSArray *recent = TFRecordQuery(history,@"Orbit.S01E02");
    NSArray *again = TFRecordQuery(recent,@"Orbit Season 1 Episode 2");
    AFItem *film = [AFItem new]; film.title = @"Orbit.2024.1080p";
    AFItem *show = [AFItem new]; show.title = @"Orbit Saison 1 Épisode 2";
    AFItemFilter *filter = [AFItemFilter new];
    filter.advanced = @{@"year":@2024};
    NSArray *years = AFFilterItems(@[film,show],filter,[NSDate date]);
    filter.advanced = @{@"season":@1,@"episode":@2,@"scope":@"Episodes"};
    NSArray *episodes = AFFilterItems(@[film,show],filter,[NSDate date]);
    NSString *first = nil, *second = nil, *third = nil, *pack = nil;
    NSString *title = TFVideoTitle(@"Orbit Season 1 Complete",@"S01E02.mkv",&first);
    TFVideoTitle(@"Orbit 1x02 720p",nil,&second);
    TFVideoTitle(@"Orbit S02E02",nil,&third);
    TFVideoTitle(@"Orbit S01E02-E03",nil,&pack);
    NSArray *tests = @[
        @([TFCleanQuery(@"  Orbit.S01E02_  5.1 ") isEqual:@"Orbit S01E02 5.1"]),
        @([TFCleanQuery(@"\"A.B\"") isEqual:@"\"A.B\""]),
        @(recent.count==25 && ![recent containsObject:@"Query 24"]),
        @(again.count==25 && ![again containsObject:@"Orbit.S01E02"] && [again containsObject:@"Query 23"]),
        @(TFRecentMatches(again,@"").count==25),
        @(TFRecentMatches(again,@"orbit 1x02").count==1),
        @(TFRecentMatches(again,@"orb").count==1),
        @(!TFRecentMatches(again,@"Moon").count),
        @([years isEqual:@[film]]), @([episodes isEqual:@[show]]),
        @([TFFollowTitle(film) isEqual:@"Orbit (2024)"]),
        @([film.title isEqual:@"Orbit.2024.1080p"]),
        @([TFSearchDisplayName(show.title) isEqual:@"Orbit · S01E02"]),
        @([title isEqual:@"Orbit · S01E02"]), @([first isEqual:second]),
        @(third && ![third isEqual:second]), @(!pack),
        @([TFVideoTitle(@"Orbit Temporada 3",@"09.mkv",NULL) isEqual:@"Orbit · S03E09"]),
        @([TFVideoTitle(@"Orbit Saison 3",@"[Group] Orbit 09 - Hello.mkv",NULL) isEqual:@"Orbit · S03E09"]),
        @([TFSearchDisplayName(@"Orbit S01E02 E03") isEqual:@"Orbit S01E02 E03"]),
        @([TFSearchDisplayName(@"Orbit Staffel 2 Folge 4") isEqual:@"Orbit · S02E04"])
    ];
    NSMutableArray *failed = [NSMutableArray array];
    for (NSUInteger i=0;i<tests.count;i++) if (![[tests objectAtIndex:i] boolValue]) [failed addObject:@(i+1)];
    return [NSString stringWithFormat:@"Intelligent search %@ | %@/%@ local checks%@\n",failed.count ? @"FAIL" : @"PASS",
        @(tests.count-failed.count),@(tests.count),failed.count ? [failed description] : @""];
}
