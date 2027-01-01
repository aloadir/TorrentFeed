// The torrents opened in the Stream tab, and where each of their videos stopped. Foundation only.
#import <Foundation/Foundation.h>
#ifdef __cplusplus
extern "C" {
#endif
extern NSString *const AFHistoryChanged;
#define AFHistoryMax 50

@interface AFWatch : NSObject
@property (nonatomic, copy) NSString *infoHash, *title, *magnet, *fileName;
@property (nonatomic, strong) NSDate *date;             // last time it was opened
@property (nonatomic) NSInteger file, videos;           // the last video, -1 = none yet; how many the torrent has
@property (nonatomic, strong) NSMutableDictionary *spots;   // video number -> seconds watched and length
- (double)positionOf:(NSInteger)file;
- (double)lengthOf:(NSInteger)file;
- (BOOL)watched:(NSInteger)file;
- (double)resumeAt:(NSInteger)file;                     // 0 = from the beginning
- (NSDictionary *)resumes;                              // every video that should not start from the beginning
- (NSString *)spotText:(NSInteger)file;                 // "Stopped at 12:34 of 23:40", "Watched" or nil
@end

@interface AFHistory : NSObject { NSMutableArray *_list; NSString *_path; NSMutableDictionary *_episodes; NSString *_episodePath; AFWatch *_updated; NSMutableDictionary *_packs; NSString *_packPath; BOOL _dirty; }
+ (AFHistory *)shared;
- (instancetype)initWithPath:(NSString *)path;
- (NSDictionary *)backupHistory;
- (void)reloadBackupHistory:(NSDictionary *)data;
- (NSArray *)list;                                      // newest first
- (AFWatch *)find:(NSString *)infoHash;
- (AFWatch *)opened:(NSString *)magnet title:(NSString *)title at:(NSDate *)date;   // adds it, or moves it to the top
- (void)torrent:(NSString *)infoHash title:(NSString *)title videos:(NSInteger)videos;   // known once the details arrive
- (void)torrent:(NSString *)infoHash file:(NSInteger)file name:(NSString *)name;    // this video was chosen
- (void)torrent:(NSString *)infoHash file:(NSInteger)file position:(double)p length:(double)l;    // call save afterwards
- (NSDictionary *)episodeRecord:(NSString *)key;
- (void)markEpisode:(NSString *)key watched:(BOOL)watched;
- (NSArray *)filesFor:(NSString *)hash;
- (void)registerFiles:(NSArray *)files hash:(NSString *)hash;
- (AFWatch *)progressFor:(NSString *)hash;
- (void)markFiles:(NSArray *)files hash:(NSString *)hash watched:(BOOL)watched;
- (NSInteger)nextFile:(NSString *)hash after:(NSInteger)index;
- (NSInteger)continueFile:(NSString *)hash;
- (NSInteger)watchedCount:(NSString *)hash;
+ (NSString *)packReport;
- (void)remove:(AFWatch *)w;
- (void)clear;
- (void)save;
@end

BOOL AFValidSpot(NSString *key, NSArray *spot);
NSString *AFMagnetHash(NSString *magnet);               // 40 small letters and digits, or nil
NSString *AFMagnetName(NSString *magnet);
NSString *AFClock(double seconds);                      // 12:34 or 1:02:03
#ifdef __cplusplus
}
#endif

@class TFReleaseGroup;
@interface TFEpisodePlan : NSObject {
    NSMutableDictionary *_states, *_gaps, *_resumes;
    TFReleaseGroup *_nextEpisode, *_continuing;
}
- (instancetype)initWithGroups:(NSArray *)groups history:(AFHistory *)history;
- (NSString *)state:(TFReleaseGroup *)group;
- (NSString *)gapBefore:(TFReleaseGroup *)group;
- (AFWatch *)resumeFor:(TFReleaseGroup *)group;
- (TFReleaseGroup *)continuing;
- (TFReleaseGroup *)nextEpisode;
@end
NSString *TFEpisodeReport(void);
