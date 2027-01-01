// Foundation-only logic: title pieces, search addresses, feed parsing, magnets.
#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, AFPieceKind) {
    AFPieceGroup, AFPieceName, AFPieceSeason, AFPieceEpisode, AFPieceResolution, AFPieceTech, AFPieceOther
};

@interface AFPiece : NSObject
@property (nonatomic, copy) NSString *text;     // what the button shows
@property (nonatomic, copy) NSString *term;     // what goes in the search
@property (nonatomic) AFPieceKind kind;
@property (nonatomic) BOOL selected;
@end

// Common result for every source. sourceID is stable across app versions.
@interface AFItem : NSObject
@property (nonatomic, copy) NSString *languageTag;
@property (nonatomic, copy) NSArray *sourceIDs;
- (NSArray *)providersForItem;
@property (nonatomic, copy) NSString *sourceID, *originalMagnet;
@property (nonatomic, copy) NSString *title, *infoHash, *torrentURL, *pageURL, *sizeText, *category;
@property (nonatomic, strong) NSDate *date;
@property (nonatomic) NSInteger seeders, leechers;
@property (nonatomic) BOOL trusted, remake;
- (NSDictionary *)dictionary;
+ (AFItem *)itemWithDictionary:(NSDictionary *)d;
- (double)sizeBytes;
- (NSString *)magnet;
- (NSString *)incompatibility;                  // nil, or "HEVC", "10-bit", "AV1", "4K"
@end

NSArray  *AFPiecesFromTitle(NSString *title);
NSString *AFQueryFromPieces(NSArray *pieces);
NSString *AFNameFromPieces(NSArray *pieces);
NSArray  *AFWords(NSString *s);
BOOL      AFQueryHasTerm(NSString *query, NSString *term);
NSString *AFQueryRemovingTerm(NSString *query, NSString *term);
NSString *AFFullQuery(NSString *query, NSString *exclude);
NSString *AFEncode(NSString *s);
// Items not seen before. Old uploads that slide back into the 75-item window don't count.
NSArray  *AFNewItems(NSArray *items, NSArray *seenHashes, NSDate *baseline);

typedef NS_ENUM(NSInteger, AFOrder) { AFOrderNewest, AFOrderOldest, AFOrderSeeders, AFOrderLargest, AFOrderSmallest };
#define AFOrderCount 5
#define AFSpanCount 6
@interface AFItemFilter : NSObject
@property (nonatomic, copy) NSDictionary *advanced;
@property (nonatomic) NSInteger order;      // AFOrder
@property (nonatomic) NSInteger span;       // 0 any time, 1 day, 2 week, 3 thirty days, 4 three months, 5 a year
@property (nonatomic) BOOL hideDead;        // results with 0 seeders
- (NSInteger)count;                         // options switched on, for the button
@end
NSString *TFAdvancedReport(void);
NSString *AFOrderName(NSInteger order), *AFSpanName(NSInteger span);
NSArray  *AFFilterItems(NSArray *items, AFItemFilter *f, NSDate *now);
NSString *AFCountText(NSInteger total, NSInteger shown, BOOL full);     // full: the feed reached Nyaa's limit

// Correct obsolete Brazilian daylight saving rules on iOS 9.
NSTimeZone *AFFixedZone(NSTimeZone *z, NSDate *d);
NSInteger AFFixedOffset(NSString *name, NSInteger offset, NSInteger dst, NSDate *d);

// Derived display model. The underlying releases retain their original hashes.
@interface TFReleaseGroup : NSObject
@property (nonatomic, copy) NSString *family, *seriesTitle;
@property (nonatomic, copy) NSString *key, *label;
@property (nonatomic, copy) NSArray *releases;
@property (nonatomic) NSInteger season, episode;
@end
NSArray *TFReleaseGroups(NSArray *items, NSString *preferredLanguage);
NSArray *TFLanguageChoices(void);
NSString *TFReleaseDetails(AFItem *item);
NSString *TFGroupingReport(void);
NSString *TFCleanQuery(NSString *text);
NSArray *TFRecentMatches(NSArray *history, NSString *input);
NSArray *TFRecordQuery(NSArray *history, NSString *input);
NSString *TFVideoTitle(NSString *parent, NSString *filename, NSString **episodeKey);
NSString *TFIntelligentReport(void);
NSString *TFSearchDisplayName(NSString *name);
NSString *TFFollowTitle(AFItem *item);
BOOL TFFollowSeries(AFItem *item);
