#import "AFCore.h"
extern NSString *const AFStoreChanged;

@interface AFSeries : NSObject
@property (nonatomic) BOOL favorite, pinned, customName;
@property (nonatomic, strong) NSDate *addedAt;
@property (nonatomic) NSInteger displayType; // 0 automatic, 1 movie, 2 series
- (NSString *)displayName;
- (NSString *)sectionName;
@property (nonatomic, copy) NSArray *sourceIDs;
@property (nonatomic, copy) NSDictionary *savedTorrent;
- (AFItem *)torrentItem;
@property (nonatomic, copy) NSString *ident, *name, *query, *exclude, *category, *filter, *sourceTitle, *lastError, *latestTitle;
@property (nonatomic) BOOL hideIncompatible;
@property (nonatomic, strong) NSArray *seen;
@property (nonatomic, strong) NSDate *baseline, *lastChecked, *latestDate;
@property (nonatomic) NSInteger newCount;
- (NSString *)fullQuery;
- (NSArray *)visible:(NSArray *)items;
@end

@interface AFStore : NSObject
+ (AFStore *)shared;
@property (nonatomic, readonly) NSArray *series;
@property (nonatomic, readonly) BOOL refreshing;
- (void)releaseCachedResults;
- (NSArray *)backupRows;
- (void)reloadBackupRows:(NSArray *)rows;
- (NSInteger)totalNew;
- (NSSet *)followingHashes;
- (BOOL)saveTorrent:(AFItem *)item;
- (void)rename:(AFSeries *)entry name:(NSString *)name;
+ (NSString *)followingReport;
+ (NSString *)homeReport;
- (void)add:(AFSeries *)s items:(NSArray *)items;      // what is already listed counts as seen
- (void)updated:(AFSeries *)s items:(NSArray *)items;  // after an edit: starts over
- (void)touched:(AFSeries *)s;                         // name or hide switch changed
- (void)remove:(AFSeries *)s;
- (void)setDisplayType:(NSInteger)type forEntry:(AFSeries *)entry;
- (void)removeEntries:(NSArray *)entries;
- (void)updateEntries:(NSArray *)entries favorite:(NSNumber *)favorite pinned:(NSNumber *)pinned;
- (NSArray *)followingSections:(NSString *)query favorites:(BOOL)favorites sort:(NSInteger)sort;
- (void)moveFrom:(NSInteger)a to:(NSInteger)b;
- (NSArray *)homeItemsFor:(AFSeries *)entry;
- (NSArray *)itemsFor:(AFSeries *)s;
- (void)markSeen:(AFSeries *)s items:(NSArray *)items;
- (void)refresh:(AFSeries *)s completion:(void (^)(NSArray *items, NSError *error))done;
- (void)refreshAll:(void (^)(NSInteger failed))done;
- (void)refreshIfOld;
@end
