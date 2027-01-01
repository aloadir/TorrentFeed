// The video player: AVPlayerViewController plus subtitles, sound tracks and recovery from errors. Objective-C++ only.
#import <UIKit/UIKit.h>
#include "../Engine/StreamCore.hpp"

NSString *AFText(std::string const &s);

@interface AFPlayer : NSObject
@property (nonatomic) ts::StreamCore *core;             // set to null before the engine is deleted
@property (nonatomic, readonly) BOOL isOpen, shown;     // shown: the opening animation ended
@property (nonatomic, readonly) double stoppedAt;       // seconds, for opening the same video again
@property (nonatomic, copy) NSString *videoTitle, *subtitleProfile, *subtitleFileKey;
@property (nonatomic) NSTimeInterval startupBegan;
@property (nonatomic) NSInteger previousFile, nextFile;
@property (nonatomic, copy) void (^leave)(NSInteger file);
@property (nonatomic, copy) void (^ended)(void);
- (void)cancelNext;
- (void)offerNext:(NSString *)name play:(void (^)(void))play;
- (void)forgetVideo;                                    // the next one is another video
- (void)openFrom:(UIViewController *)vc at:(double)seconds;
- (void)close;
- (void)tick;                                           // every second
- (BOOL)position:(double *)p length:(double *)l;        // NO while they can't be trusted
@end

void TFLogMemory(NSString *event);
