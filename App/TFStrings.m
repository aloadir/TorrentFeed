#import "TFStrings.h"
NSArray *TFInterfaceCodes(void) { return @[@"en",@"pt-BR",@"es",@"fr",@"it",@"de",@"ja"]; }
NSArray *TFInterfaceNames(void) { return @[@"English",@"Português (Brasil)",@"Español",@"Français",@"Italiano",@"Deutsch",@"日本語"]; }
static NSInteger active = -1;
void TFResetLanguage(void) { active = -1; TFInterfaceIndex(); }
void TFSetLanguage(NSInteger index) {
    active = index>=0 && index<7 ? index : 0;
    [NSUserDefaults.standardUserDefaults setObject:TFInterfaceCodes()[active] forKey:@"TFInterfaceLanguage"];
}
NSInteger TFInterfaceIndex(void) {
    if (active<0) {
        NSString *tag = [NSUserDefaults.standardUserDefaults stringForKey:@"TFInterfaceLanguage"] ?: NSLocale.preferredLanguages.firstObject;
        NSString *base = [[tag.lowercaseString componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"-_"]] firstObject];
        NSUInteger i = [TFInterfaceCodes() indexOfObject:[base isEqual:@"pt"] ? @"pt-BR" : base ?: @"en"];
        TFSetLanguage(i==NSNotFound ? 0 : (NSInteger)i);
    }
    return active;
}
static NSDictionary *Catalog(void) {
    static NSDictionary *catalog;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        NSMutableDictionary *rows = [NSMutableDictionary dictionary];
        NSString *path = [NSBundle.mainBundle pathForResource:@"Interface" ofType:@"txt"];
        NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
        [text enumerateLinesUsingBlock:^(NSString *line,BOOL *stop) {
            NSArray *columns = [[line stringByReplacingOccurrencesOfString:@"\\n" withString:@"\n"] componentsSeparatedByString:@"|"];
            if (columns.count==7) rows[columns.firstObject] = columns;
        }];
        catalog = rows.copy;
    });
    return catalog;
}
NSString *L(NSString *key) {
    if (!key.length || !TFInterfaceIndex()) return key;
    NSArray *row = Catalog()[key];
    return row ? row[active] : key;
}
NSLocale *TFLocale(void) {
    static NSLocale *locale;
    static NSInteger last = -1;
    if (last!=TFInterfaceIndex()) {
        last = active;
        locale = [NSLocale localeWithLocaleIdentifier:@[@"en_US",@"pt_BR",@"es_MX",@"fr_FR",@"it_IT",@"de_DE",@"ja_JP"][last]];
    }
    return locale;
}
NSString *TFNumber(double value, NSInteger places) {
    static NSNumberFormatter *formatter;
    if (!formatter) { formatter = [NSNumberFormatter new]; formatter.numberStyle = NSNumberFormatterDecimalStyle; }
    formatter.locale = TFLocale();
    formatter.minimumFractionDigits = places; formatter.maximumFractionDigits = places;
    return [formatter stringFromNumber:@(value)];
}
NSString *TFSize(NSString *value) {
    if (!value.length) return value;
    NSScanner *s = [NSScanner scannerWithString:value];
    double number;
    if (![s scanDouble:&number] || !isfinite(number)) return value;
    NSString *prefix = [value substringToIndex:s.scanLocation];
    NSString *suffix = [value substringFromIndex:s.scanLocation];
    if (![suffix hasPrefix:@" "]) return value;
    return [TFNumber(number,[prefix containsString:@"."] ? MIN(2,(NSInteger)[[prefix componentsSeparatedByString:@"."].lastObject length]) : 0) stringByAppendingString:suffix];
}
NSString *TFTranslationReport(void) {
    NSInteger good = 0;
    for (NSArray *row in Catalog().allValues) {
        BOOL complete = YES;
        for (NSString *text in row) if (!text.length) complete = NO;
        if (complete) good++;
    }
    return [NSString stringWithFormat:@"Localization %@ | %ld/%ld entries | 7 languages\n",good>0 && good==(NSInteger)Catalog().count ? @"PASS" : @"FAIL",(long)good,(long)Catalog().count];
}
