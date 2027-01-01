// Plays videos from magnet links while they download. One for the whole app: the screens come and go
// (a new theme rebuilds them all), and the download must not notice.
#import <Foundation/Foundation.h>
extern NSString *const AFStreamChanged;     // every second while something is open, and after each action

typedef NS_ENUM(NSInteger, AFStreamState) { AFStreamIdle, AFStreamLooking, AFStreamChoosing, AFStreamBuffering, AFStreamReady, AFStreamFailed };

@interface AFStream : NSObject
+ (AFStream *)shared;                       // cheap: the engine only starts with the first link
@property (nonatomic, readonly) AFStreamState state;
@property (nonatomic, readonly) NSString *infoHash, *title, *stateText, *detailText;
@property (nonatomic, readonly) float progress;
@property (nonatomic, readonly) BOOL severalVideos;
- (void)open:(NSString *)magnet title:(NSString *)title;    // asks first if it would delete a video that wasn't finished
- (void)open:(NSString *)link title:(NSString *)title file:(int)file;
- (void)play;
- (void)chooseVideo;
- (void)showFiles:(NSString *)magnet title:(NSString *)title;
- (void)stop;                               // and deletes the video
- (void)screenReturned;                     // the player may have been closed
- (void)appDidLeave;
- (void)appWillReturn;
- (void)appWillEnd;
@end

#ifdef __cplusplus
extern "C" {
#endif
NSInteger TFBufferMode(void);
NSInteger TFBufferSeconds(void);
NSInteger TFPieceLimit(void);
void TFConfigurePieces(void);
long long TFPieceUsage(void);
void TFClearPieces(void);
NSInteger TFCacheLimit(void);
BOOL TFCacheEnabled(NSString *key);
void TFConfigureCache(void);
long long TFCacheUsage(void);
void TFClearCache(void);
NSString *TFCacheReport(void);
#ifdef __cplusplus
}
#endif
