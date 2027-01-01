#import "TFSubtitles.h"
#import "AFCore.h"

NSString *TFSubtitleProfile(NSString *title, NSString *file, NSString *hash) {
    NSString *name = TFVideoTitle(title,file,NULL);
    NSRange r = [name rangeOfString:@" · (S[0-9]+(E[0-9]+)?|E[0-9]+)$" options:NSRegularExpressionSearch];
    if (r.location != NSNotFound && r.location>0)
        return [@"series/" stringByAppendingString:[name substringToIndex:r.location].lowercaseString];
    return [@"torrent/" stringByAppendingString:hash.lowercaseString ?: @""];
}

NSArray *TFSubtitleLanguages(void) {
    return @[@"PT-BR",@"Portuguese",@"English",@"Spanish",@"French",@"Italian",@"Japanese",@"German",@"Russian",@"Chinese",@"Korean"];
}

static BOOL Has(NSString *s, NSString *pattern) {
    return [s rangeOfString:pattern options:NSRegularExpressionSearch|NSCaseInsensitiveSearch].location!=NSNotFound;
}

NSInteger TFSubtitleChoice(NSArray *tracks, NSDictionary *prefs) {
    NSString *primary = [prefs objectForKey:@"primary"] ?: @"Last choice";
    if ([primary isEqual:@"Off"]) return -1;
    if ([primary isEqual:@"Last choice"]) {
        NSString *last = [prefs objectForKey:@"last"];
        NSUInteger i = last.length ? [tracks indexOfObject:last] : NSNotFound;
        return i==NSNotFound ? -1 : (NSInteger)i;
    }
    NSArray *patterns = @[@"pt[-_ ]?br|por[-_ ]?br|brazil(ian)?|brasil(eiro)?",
        @"pt|por|portugu[eê]se?|pt[-_ ]?br|brazilian", @"en|eng|english", @"es|spa|spanish|español",
        @"fr|fra|fre|french|français", @"it|ita|italian|italiano", @"ja|jpn|japanese",
        @"de|deu|ger|german|deutsch", @"ru|rus|russian", @"zh|chi|zho|chinese", @"ko|kor|korean"];
    for (NSString *lang in @[primary,[prefs objectForKey:@"fallback"] ?: @"None"]) {
        NSUInteger n = [TFSubtitleLanguages() indexOfObject:lang];
        if (n==NSNotFound) continue;
        NSString *pattern = [NSString stringWithFormat:@"(?<![a-z])(?:%@)(?![a-z])",[patterns objectAtIndex:n]];
        NSInteger best = -1, score = -1;
        for (NSUInteger i=0;i<tracks.count;i++) {
            NSString *title = [tracks objectAtIndex:i];
            if (!Has(title,pattern)) continue;
            NSInteger rank = Has(title,@"forced|signs|songs|commentary") ? 0 : Has(title,@"\\b(sdh|cc)\\b|hearing") ? 1 : 2;
            if (rank>score) { best = i; score = rank; }
        }
        if (best>=0) return best;
    }
    return -1;
}

static double Seconds(NSString *stamp) {
    NSArray *fields = [[stamp stringByReplacingOccurrencesOfString:@"," withString:@"."] componentsSeparatedByString:@":"];
    double time = 0;
    for (NSString *field in fields) time = time*60 + field.doubleValue;
    return time;
}

// Sorted plain-text cues with a prefix maximum end time for seeking across overlaps.
NSArray *TFParseCaptions(NSData *data) {
    if (!data.length || data.length>2*1024*1024) return nil;
    const unsigned char *b = data.bytes;
    BOOL utf16 = data.length>1 && ((b[0]==255 && b[1]==254)||(b[0]==254 && b[1]==255));
    NSString *s = [[NSString alloc] initWithData:data encoding:utf16 ? NSUnicodeStringEncoding : NSUTF8StringEncoding];
    if (!s && !utf16) s = [[NSString alloc] initWithData:data encoding:NSWindowsCP1252StringEncoding];
    if (!s.length) return nil;
    s = [[s stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"] stringByReplacingOccurrencesOfString:@"\r" withString:@"\n"];
    NSString *stamp = @"((?:[0-9]{1,3}:)?[0-5][0-9]:[0-5][0-9][.,][0-9]{3})";
    NSRegularExpression *timing = [NSRegularExpression regularExpressionWithPattern:
        [NSString stringWithFormat:@"^%@\\s*-->\\s*%@(?:\\s|$)",stamp,stamp] options:0 error:NULL];
    NSMutableArray *rows = [NSMutableArray array];
    NSRegularExpression *markup = [NSRegularExpression regularExpressionWithPattern:@"<[^<>\\n]{1,100}>" options:0 error:NULL];
    __block double start = 0, end = 0;
    NSMutableString *buffer = [NSMutableString string];
    __block NSMutableString *body = nil;
    __block BOOL overflow = NO;
    [[s stringByAppendingString:@"\n\n"] enumerateLinesUsingBlock:^(NSString *line, BOOL *stop) {
        @autoreleasepool {
            if (line.length>8192) { overflow = *stop = YES; return; }
            line = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            if (!line.length) {
                if (body.length && end>start) {
                    if (rows.count>=15000) { overflow = *stop = YES; return; }
                    NSString *plain = [markup stringByReplacingMatchesInString:body options:0 range:NSMakeRange(0,body.length) withTemplate:@""];
                    plain = [[[plain stringByReplacingOccurrencesOfString:@"&lt;" withString:@"<"] stringByReplacingOccurrencesOfString:@"&gt;" withString:@">"] stringByReplacingOccurrencesOfString:@"&amp;" withString:@"&"];
                    [rows addObject:[NSMutableArray arrayWithObjects:@(start),@(end),[NSString stringWithString:plain],nil]];
                }
                body = nil;
            } else if (body) {
                if (body.length+line.length>4096) { overflow = *stop = YES; return; }
                if (body.length) [body appendString:@"\n"];
                [body appendString:line];
            } else {
                NSTextCheckingResult *m = [timing firstMatchInString:line options:0 range:NSMakeRange(0,line.length)];
                if (!m) return;
                start = Seconds([line substringWithRange:[m rangeAtIndex:1]]);
                end = Seconds([line substringWithRange:[m rangeAtIndex:2]]);
                [buffer setString:@""]; body = buffer;
            }
        }
    }];
    if (overflow || !rows.count) return nil;
    [rows sortUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) { return [a.firstObject compare:b.firstObject]; }];
    double maximum = 0;
    for (NSMutableArray *row in rows) {
        maximum = MAX(maximum,[[row objectAtIndex:1] doubleValue]);
        [row addObject:@(maximum)];
    }
    return rows;
}

NSString *TFCaption(NSArray *cues, double time) {
    NSInteger lo=0, hi=cues.count;
    while (lo<hi) {
        NSInteger mid = (lo+hi)/2;
        if ([[[cues objectAtIndex:mid] firstObject] doubleValue]<=time) lo=mid+1;
        else hi=mid;
    }
    NSString *text = @"";
    for (NSInteger i=lo-1;i>=0;i--) {
        NSArray *row = [cues objectAtIndex:i];
        if ([row.lastObject doubleValue]<=time) break;
        if ([[row objectAtIndex:1] doubleValue]<=time) continue;
        NSString *line = [row objectAtIndex:2];
        text = text.length ? [NSString stringWithFormat:@"%@\n%@",line,text] : line;
        if (text.length>=4096) break;
    }
    return text;
}

NSString *TFSubtitleFolder(void) {
    NSString *folder = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES).firstObject stringByAppendingPathComponent:@"Subtitles"];
    [NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
    return folder;
}
NSArray *TFReadCaptions(NSString *path) {
    NSDictionary *attrs = [NSFileManager.defaultManager attributesOfItemAtPath:path error:NULL];
    if (![attrs.fileType isEqual:NSFileTypeRegular] || attrs.fileSize>2*1024*1024) return nil;
    return TFParseCaptions([NSData dataWithContentsOfFile:path]);
}

NSString *TFSubtitleReport(void) {
    NSArray *tracks = @[@"English (SDH)",@"en - Forced",@"Portuguese",@"English",@"Portuguese (Brazil)"];
    NSDictionary *prefs = @{@"primary":@"PT-BR",@"fallback":@"English"};
    NSString *srt = @"1\r\n00:00:01,200 --> 00:00:04,000\r\n<i>Olá</i>\r\nWorld\r\n\r\n2\r\n00:00:02,000 --> 00:00:03,000\r\nB";
    NSArray *s = TFParseCaptions([srt dataUsingEncoding:NSUTF8StringEncoding]);
    NSString *vtt = @"WEBVTT\n\n00:05.000 --> 00:07.400 align:start\nLater\n\ncue\n00:00.000 --> 00:01.000\nA &amp; B";
    NSArray *v = TFParseCaptions([vtt dataUsingEncoding:NSUTF8StringEncoding]);
    NSString *a = TFSubtitleProfile(@"Example Season 1",@"S01E01.mkv",@"a");
    NSArray *tests = @[
        @(TFSubtitleChoice(tracks,prefs)==4),@(TFSubtitleChoice([tracks subarrayWithRange:NSMakeRange(0,4)],prefs)==3),
        @(TFSubtitleChoice(@[@"Portuguese"],prefs)==-1),@(TFSubtitleChoice(@[@"pt_BR"],prefs)==0),
        @(TFSubtitleChoice(@[@"eng"],prefs)==0),@(TFSubtitleChoice(@[],prefs)==-1),
        @(TFSubtitleChoice(tracks,@{@"last":@"English"})==3),@(TFSubtitleChoice(tracks,@{@"primary":@"Off",@"last":@"English"})==-1),
        @(s.count==2),@([TFCaption(s,1.19) isEqual:@""]),@([TFCaption(s,1.2) isEqual:@"Olá\nWorld"]),
        @([TFCaption(s,2.5) isEqual:@"Olá\nWorld\nB"]),@([TFCaption(s,3) isEqual:@"Olá\nWorld"]),
        @(!TFCaption(s,4).length),@([TFCaption(v,6) isEqual:@"Later"]),@([TFCaption(v,0) isEqual:@"A & B"]),
        @(!TFParseCaptions([@"00:05.000 --> 00:02.000\nbad" dataUsingEncoding:NSUTF8StringEncoding])),
        @(!TFParseCaptions([@"invalid" dataUsingEncoding:NSUTF8StringEncoding])),
        @([a isEqual:TFSubtitleProfile(@"Example S02E04",nil,@"b")]),
        @(![a isEqual:TFSubtitleProfile(@"Another S01E01",nil,@"a")]),
        @(![TFSubtitleProfile(@"Movie",nil,@"a") isEqual:TFSubtitleProfile(@"Movie",nil,@"b")])
    ];
    NSMutableArray *failed = [NSMutableArray array];
    for (NSUInteger i=0;i<tests.count;i++) if (![[tests objectAtIndex:i] boolValue]) [failed addObject:@(i+1)];
    return [NSString stringWithFormat:@"Subtitles %@ | %@/%@ local checks%@\n",failed.count ? @"FAIL" : @"PASS",
        @(tests.count-failed.count),@(tests.count),failed.count ? [failed description] : @""];
}
