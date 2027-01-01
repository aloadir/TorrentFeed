#ifdef GNUSTEP
#define L(x) (x)
#else
#import "TFStrings.h"
#endif
#import "TFHome.h"

static NSString *const Continue = @"Continue watching";
static NSString *const Next = @"Next episodes";
static NSString *const Recent = @"Recently added";
static NSString *const Releases = @"New releases";
static NSString *const Favorites = @"Favorites";

NSArray *TFHomeOrder(NSArray *saved) {
    NSArray *known = @[Continue,Next,Recent,Releases,Favorites];
    NSMutableArray *order = [NSMutableArray array];
    for (NSString *name in saved)
        if ([known containsObject:name] && ![order containsObject:name]) [order addObject:name];
    for (NSString *name in known) if (![order containsObject:name]) [order addObject:name];
    return order;
}

static NSComparisonResult Newest(NSDate *a, NSDate *b) {
    return [(b ?: NSDate.distantPast) compare:(a ?: NSDate.distantPast)];
}
static NSString *FileName(AFHistory *history, NSString *hash, NSInteger index) {
    for (NSDictionary *file in [history filesFor:hash])
        if ([[file objectForKey:@"index"] integerValue] == index) return [file objectForKey:@"name"];
    AFWatch *watch = [history find:hash];
    return watch.file==index ? watch.fileName : nil;
}

// Keep the winning card intact, including its own magnet, file index and progress.
NSArray *TFVisibleResume(NSArray *cards, NSDictionary *removed) {
    NSArray *sorted = [cards sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) {
        return Newest([a objectForKey:@"date"],[b objectForKey:@"date"]);
    }];
    NSMutableSet *seen = [NSMutableSet set];
    NSMutableArray *visible = [NSMutableArray array];
    for (NSDictionary *card in sorted) {
        NSString *key = [card objectForKey:@"identity"];
        if ([seen containsObject:key]) continue;
        [seen addObject:key];
        NSDate *cutoff = [removed objectForKey:key];
        if (cutoff && [[card objectForKey:@"date"] compare:cutoff]!=NSOrderedDescending) continue;
        [visible addObject:card];
    }
    return visible;
}
static NSDictionary *EntryCard(AFSeries *entry, AFHistory *history) {
    NSString *hash = entry.torrentItem.infoHash.lowercaseString;
    NSInteger count = hash ? [history filesFor:hash].count : 0;
    NSString *detail = entry.savedTorrent ? L(@"Open video") : L(@"Open saved search");
    if (count>1) detail = [NSString stringWithFormat:L(@"%ld of %ld watched"),(long)[history watchedCount:hash],(long)count];
    else if (entry.newCount) detail = [NSString stringWithFormat:L(@"%ld new releases"),(long)entry.newCount];
    else if (hash) {
        AFWatch *w = [history find:hash];
        if (w.file>=0) detail = [w spotText:w.file] ?: detail;
    }
    return @{@"entry":entry,@"title":entry.displayName ?: @"Untitled",@"tag":entry.sectionName,@"detail":detail};
}

NSArray *TFHomeRows(AFStore *store, AFHistory *history, NSArray *order, NSArray *hidden) {
    if ([hidden count] && [[NSSet setWithArray:TFHomeOrder(nil)] isSubsetOfSet:[NSSet setWithArray:hidden]]) return @[];
    NSMutableArray *resume = [NSMutableArray array], *next = [NSMutableArray array];
    NSMutableArray *recent = [NSMutableArray array], *favorites = [NSMutableArray array], *news = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set], *suggested = [NSMutableSet set];
    if (![hidden containsObject:Continue]) for (AFWatch *w in history.list) {
        NSInteger index = w.file;
        if ([history filesFor:w.infoHash].count>1) index = [history continueFile:w.infoHash];
        double p = [w resumeAt:index], length = [w lengthOf:index];
        if (index<0 || p<=0 || length<=0 || !w.magnet.length) continue;
        AFItem *item = [AFItem new]; item.title = w.title; item.infoHash = w.infoHash; item.originalMagnet = w.magnet;
        NSString *identity = nil;
        NSString *title = TFVideoTitle(w.title,FileName(history,w.infoHash,index),&identity);
        if (!identity) identity = [NSString stringWithFormat:@"%@/%ld",w.infoHash.lowercaseString,(long)index];
        NSArray *spot = [w.spots objectForKey:[@(index) stringValue]];
        NSDate *date = spot.count>3 ? spot.lastObject : w.date;
        [resume addObject:@{@"identity":identity,@"title":title,@"item":item,@"file":@(index),@"progress":@(MIN(1,p/length)),
            @"date":date ?: NSDate.distantPast,@"tag":@"Resume",@"detail":[NSString stringWithFormat:L(@"%@ of %@"),AFClock(p),AFClock(length)]}];
    }
    NSArray *visible = TFVisibleResume(resume,[[NSUserDefaults standardUserDefaults] dictionaryForKey:@"TFHiddenContinue"]);
    NSArray *entries = [store.series sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(AFSeries *a, AFSeries *b) {
        return Newest(a.addedAt,b.addedAt);
    }];
    NSString *language = [[NSUserDefaults standardUserDefaults] stringForKey:@"groupLanguage"];
    for (AFSeries *entry in entries) @autoreleasepool {
        if ((recent.count<20 && ![hidden containsObject:Recent]) || entry.favorite) {
            NSDictionary *card = EntryCard(entry,history);
            if (recent.count<20) [recent addObject:card];
            if (entry.favorite) [favorites addObject:card];
        }
        AFItem *item = entry.torrentItem;
        BOOL includeNext = ![hidden containsObject:Next];
        if (item) {
            NSString *hash = item.infoHash.lowercaseString;
            if (!includeNext || [history filesFor:hash].count<2) continue;
            NSInteger current = [history continueFile:hash];
            AFWatch *watch = [history progressFor:hash];
            NSInteger index = current>=0 && [watch resumeAt:current]>0 ? [history nextFile:hash after:current] : current;
            if (index<0) continue;
            [next addObject:@{@"item":item,@"file":@(index),@"title":TFVideoTitle(item.title,FileName(history,hash,index),NULL),
                @"tag":@"Play episode",@"detail":entry.displayName}];
            continue;
        }
        BOOL includeNews = entry.newCount>0 && ![hidden containsObject:Releases];
        if (!includeNext && !includeNews) continue;
        NSArray *items = [store homeItemsFor:entry];
        if (includeNews) for (AFItem *release in AFNewItems(items,entry.seen,entry.baseline)) {
            NSString *key = release.infoHash.lowercaseString;
            if (!key.length || [seen containsObject:key]) continue;
            [seen addObject:key];
            [news addObject:release];
        }
        if (includeNext) {
            NSArray *groups = TFReleaseGroups(items,language);
            TFEpisodePlan *plan = [[TFEpisodePlan alloc] initWithGroups:groups history:history];
            TFReleaseGroup *g = plan.nextEpisode;
            AFItem *pick = g.releases.firstObject;
            if (!pick || [suggested containsObject:g.key] || [plan resumeFor:g]) continue;
            [suggested addObject:g.key];
            [next addObject:@{@"item":pick,@"title":g.label ?: pick.title,@"tag":@"Play episode",@"detail":entry.displayName}];
        }
    }
    [news sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(AFItem *a, AFItem *b) { return Newest(a.date,b.date); }];
    NSMutableArray *releases = [NSMutableArray array];
    for (AFItem *item in news)
        [releases addObject:@{@"item":item,@"title":TFFollowTitle(item),@"tag":@"New release",@"detail":item.sizeText ?: @""}];
    NSDictionary *all = @{Continue:visible,Next:next,Recent:recent,Releases:releases,Favorites:favorites};
    NSMutableArray *rows = [NSMutableArray array];
    for (NSString *name in TFHomeOrder(order)) {
        NSArray *cards = [all objectForKey:name];
        if (cards.count && ![hidden containsObject:name]) [rows addObject:@{@"name":name,@"cards":cards}];
    }
    return rows;
}
