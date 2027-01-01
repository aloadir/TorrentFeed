#import "TFPlayerLogic.h"
#import "AFStream.h"
#import "AFPlayer.h"
#import "TFSubtitles.h"
#import "AFHistory.h"
#import "AFStore.h"
#include "../Engine/PieceStore.hpp"
#import "AFLog.h"
#import "AFPanels.h"
#import <AVFoundation/AVFoundation.h>
#include "../Engine/IndexCache.hpp"

NSInteger TFBufferMode(void) {
    NSInteger mode = [[NSUserDefaults standardUserDefaults] integerForKey:@"bufferMode"];
    return mode >= 0 && mode <= 3 ? mode : 0;
}
NSInteger TFBufferSeconds(void) {
    NSInteger value = [[NSUserDefaults standardUserDefaults] integerForKey:@"bufferSeconds"];
    return value >= 3 && value <= 60 ? value : 10;
}
static ts::startup::Policy bufferPolicy() {
    return {int(TFBufferMode()),int(TFBufferSeconds())};
}

NSInteger TFPieceLimit(void) {
    NSInteger n = [[NSUserDefaults standardUserDefaults] integerForKey:@"pieceLimitMB"];
    return n >= 25 && n <= 2000 ? n : 500;
}
void TFConfigurePieces(void) {
    NSString *root = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory,NSUserDomainMask,YES).firstObject stringByAppendingPathComponent:@"TorrentFeed/Pieces"];
    [[NSFileManager defaultManager] createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
    ts::PieceStore::Hashes hashes;
    for (NSString *hash in [[AFStore shared] followingHashes]) hashes.insert(hash.UTF8String);
    ts::pieceStore().configure(root.fileSystemRepresentation,TFPieceLimit()*1000000LL,std::move(hashes));
}
long long TFPieceUsage(void) { return ts::pieceStore().usage(); }
void TFClearPieces(void) { ts::pieceStore().clear(); }

NSInteger TFCacheLimit(void) {
    NSInteger value = [[NSUserDefaults standardUserDefaults] integerForKey:@"cacheLimitMB"];
    return value >= 25 && value <= 2000 ? value : 250;
}
BOOL TFCacheEnabled(NSString *key) {
    NSUserDefaults *u = [NSUserDefaults standardUserDefaults];
    return ![u objectForKey:key] || [u boolForKey:key];
}
void TFConfigureCache(void) {
    NSString *root = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory,NSUserDomainMask,YES).firstObject stringByAppendingPathComponent:@"TorrentFeed/Indexes"];
    [[NSFileManager defaultManager] createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
    ts::indexCache().configure(root.fileSystemRepresentation,TFCacheLimit()*1000000LL,
        TFCacheEnabled(@"cacheMetadata"),TFCacheEnabled(@"cacheIndexes"),TFCacheEnabled(@"cacheDiscovery"));
}
long long TFCacheUsage(void) { return ts::indexCache().usage(); }
void TFClearCache(void) { ts::indexCache().clear(); }
NSString *TFCacheReport(void) {
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSProcessInfo processInfo] globallyUniqueString]];
    NSString *temp = [dir stringByAppendingString:@"-startup"];
    NSString *pieces = [dir stringByAppendingString:@"-pieces"];
    return AFText(ts::cacheChecks(dir.fileSystemRepresentation)+ts::startupChecks(temp.fileSystemRepresentation)
        +ts::bufferChecks()+ts::pieceChecks(pieces.fileSystemRepresentation));
}

NSString *const AFStreamChanged = @"AFStreamChanged";

@implementation AFStream {
    ts::StreamCore *_core;                  // null while nothing is open
    ts::Status _status;
    AFPlayer *_player;
    NSString *_folder, *_playing;           // this engine's videos; the last video given to the player
    NSTimer *_timer;
    NSInteger _sinceSave, _storageAge;
    NSString *_storage;
    BOOL _asked, _opened;                   // the list of videos, and the player, opened by themselves once
    NSString *_activeMagnet;
    NSTimeInterval _startupBegan;
    int _requestedFile;
    BOOL _listed;
    AFStreamState _told;                    // the last thing said on another tab
}
+ (AFStream *)shared { static AFStream *s; static dispatch_once_t o; dispatch_once(&o, ^{ s = [AFStream new]; }); return s; }

static NSString *Videos(void) {
    return [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject stringByAppendingPathComponent:@"TorrentFeed/videos"];
}
- (instancetype)init {
    if ((self = [super init])) {
        TFConfigureCache();
        TFConfigurePieces();
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(followingChanged:) name:AFStoreChanged object:[AFStore shared]];
        _player = [AFPlayer new];
        // Videos left behind when iOS closed the app. Each engine has its own folder, so this can't touch a new one.
        NSFileManager *f = [NSFileManager defaultManager];
        NSArray *old = [f contentsOfDirectoryAtPath:Videos() error:NULL];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            for (NSString *n in old) [[NSFileManager defaultManager] removeItemAtPath:[Videos() stringByAppendingPathComponent:n] error:NULL];
        });
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(memoryIsLow) name:UIApplicationDidReceiveMemoryWarningNotification object:nil];
    }
    return self;
}

#pragma mark For the screens

- (AFStreamState)state {
    switch (_status.state) {
        case ts::State::Idle: return AFStreamIdle;
        case ts::State::Metadata: return AFStreamLooking;
        case ts::State::ChooseFile: return AFStreamChoosing;
        case ts::State::Buffering: return AFStreamBuffering;
        case ts::State::Ready: return AFStreamReady;
        case ts::State::Error: return AFStreamFailed;
    }
}
- (NSString *)infoHash { return AFText(_status.hash); }
- (NSString *)title { return AFText(_status.title); }
- (float)progress { return _status.fileProgress; }
- (BOOL)severalVideos { return _status.videoCount > 1; }
- (AFWatch *)watch { return [[AFHistory shared] find:self.infoHash]; }
- (NSString *)stateText {
    switch (self.state) {
        case AFStreamIdle: return @"";
        case AFStreamLooking: return _status.peers > 0 ? L(@"Reading the torrent's details…") : L(@"Looking for people sharing this torrent…");
        case AFStreamChoosing: return L(@"This torrent has several videos. Tap Videos to choose one.");
        case AFStreamBuffering: return _status.buffer > 0 ? [NSString stringWithFormat:L(@"Buffering… %.0f%%"), _status.buffer * 100] : L(@"Reading the video's index…");
        case AFStreamReady: {
            NSString *spot = [self.watch spotText:_status.file];
            return spot ? [[L(@"Ready to play.") stringByAppendingString:@" "] stringByAppendingString:spot] : L(@"Ready to play.");
        }
        case AFStreamFailed: return AFText(_status.error);
    }
}
- (NSString *)detailText {
    if (!_core) return @"";
    NSString *rates = [NSString stringWithFormat:L(@"Peers: %d (%d complete)   Down: %.0f KB/s   Up: %.0f KB/s   Downloaded: %.0f%%"), _status.peers, _status.seeds,
        _status.downRate / 1024.0, _status.upRate / 1024.0, _status.fileProgress * 100];
    return [NSString stringWithFormat:@"%@\n%@\n%@",rates,AFText(_status.videoInfo),[self storage]];
}
// What the videos take on the iPad. Measured every 5 seconds.
- (NSString *)storage {
    if (_storage && ++_storageAge < 5) return _storage;
    _storageAge = 0;
    unsigned long long used = 0;
    for (NSURL *file in [[NSFileManager defaultManager] enumeratorAtURL:[NSURL fileURLWithPath:_folder] includingPropertiesForKeys:@[ NSURLTotalFileAllocatedSizeKey ] options:0 errorHandler:nil]) {
        NSNumber *size = nil;
        [file getResourceValue:&size forKey:NSURLTotalFileAllocatedSizeKey error:nil];
        used += size.unsignedLongLongValue;
    }
    NSDictionary *disk = [[NSFileManager defaultManager] attributesOfFileSystemForPath:_folder error:nil];
    _storage = [NSString stringWithFormat:L(@"Temporary video: %@ MB   Free on the iPad: %@ GB"), TFNumber(used / 1048576.0,0), TFNumber([disk[NSFileSystemFreeSize] unsignedLongLongValue] / 1073741824.0,1)];
    return _storage;
}

#pragma mark Opening a link

- (BOOL)startEngine {
    if (_core) return YES;
    _folder = [Videos() stringByAppendingPathComponent:[NSUUID UUID].UUIDString];
    NSError *error = nil;
    if (![[NSFileManager defaultManager] createDirectoryAtPath:_folder withIntermediateDirectories:YES attributes:nil error:&error])
        AFLogAdd([NSString stringWithFormat:@"cannot create %@: %@", _folder, error.localizedDescription]);
    AFLogAdd([NSString stringWithFormat:@"TorrentFeed %@, iOS %@", [NSBundle mainBundle].infoDictionary[@"CFBundleShortVersionString"], [UIDevice currentDevice].systemVersion]);
    [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryPlayback error:nil];
    try {
        _core = new ts::StreamCore(_folder.fileSystemRepresentation, [](std::string const &line) {
            NSString *text = AFText(line);
            dispatch_async(dispatch_get_main_queue(), ^{ AFLogAdd(text); });
        });
    } catch (std::exception const &e) { AFLogAdd([NSString stringWithFormat:@"engine failed: %s", e.what()]); }
    _player.core = _core;
    return _core != nullptr;
}
- (void)open:(NSString *)link title:(NSString *)title {
    [self open:link title:title file:-1];
}
- (void)open:(NSString *)link title:(NSString *)title file:(int)file {
    NSString *magnet = [link stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!magnet.length) { AFAlert(AFTabs(), L(@"No link"), L(@"Paste a magnet link first.")); return; }
    AFStreamState now = self.state;
    if (now != AFStreamIdle && now != AFStreamFailed && [AFMagnetHash(magnet) isEqualToString:self.infoHash]) {
        AFSelectTab(AFTabStream);           // already open: starting again would delete what was downloaded
        if (file >= 0) {
            if (now == AFStreamLooking) _requestedFile = file;
            else if ([self canPlay:file]) { _asked = YES; [self pick:file]; }
            else [self chooseVideo];
        }
        else if (now == AFStreamReady) [self play];
        else if (now == AFStreamChoosing) [self chooseVideo];
        return;
    }
    BOOL loses = (now == AFStreamBuffering || now == AFStreamReady) && _status.fileProgress > 0.02 && ![self.watch watched:_status.file];
    if (!loses) { [self begin:magnet title:title file:file]; return; }
    UIAlertController *a = [UIAlertController alertControllerWithTitle:L(@"Open this video instead?")
        message:[NSString stringWithFormat:L(@"The temporary download for “%@” will be deleted. Saved cache entries and your progress are kept."), self.title] preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:L(@"Open") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self begin:magnet title:title file:file]; }]];
    AFPresent(AFTabs(), a);
}
- (void)begin:(NSString *)magnet title:(NSString *)title file:(int)file {
    _startupBegan = [NSProcessInfo processInfo].systemUptime;
    BOOL fresh = !_core;
    [self savePosition];
    if (![self startEngine]) { AFAlert(AFTabs(), L(@"The video engine didn't start"), L(@"See the log in Settings.")); return; }
    [_player close];
    std::map<int, double> resume;
    NSDictionary *spots = [[[AFHistory shared] progressFor:AFMagnetHash(magnet)] resumes];
    for (NSNumber *file in spots) resume[file.intValue] = [spots[file] doubleValue];
    std::string error;
    try { error = _core->start(magnet.UTF8String, resume, bufferPolicy()); }
    catch (std::exception const &e) { error = e.what(); }
    if (!error.empty()) {
        if (fresh) [self stop];
        AFAlert(AFTabs(), L(@"Can't open this link"), AFText(error));
        return;
    }
    _activeMagnet = [magnet copy];
    [[AFHistory shared] opened:magnet title:title at:[NSDate date]];
    [self newVideo];
    _requestedFile = file; _listed = NO; _asked = NO;
    if (!_timer) _timer = [NSTimer scheduledTimerWithTimeInterval:1 target:self selector:@selector(tick) userInfo:nil repeats:YES];
    AFSelectTab(AFTabStream);
    [self tick];
}
- (void)newVideo { _opened = NO; _told = AFStreamIdle; _storage = nil; _playing = nil; }

- (void)stop {
    if (!_core) return;
    [self savePosition];
    [_player close];
    [_timer invalidate]; _timer = nil;
    ts::StreamCore *old = _core;
    NSString *folder = _folder;
    _activeMagnet = nil;
    _core = nullptr; _player.core = nullptr; _status = ts::Status();
    [self newVideo];
    [UIApplication sharedApplication].idleTimerDisabled = NO;
    AFLogAdd(@"stopped");
    // Saying goodbye to the trackers takes the engine a few seconds. Then nothing of it stays in memory.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        delete old;
        [[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
    });
    [self changed];
}

#pragma mark Every second

- (void)changed {
    AFTabs().viewControllers[AFTabStream].tabBarItem.badgeValue = self.state == AFStreamReady && !_playing ? L(@"Ready") : nil;
    [[NSNotificationCenter defaultCenter] postNotificationName:AFStreamChanged object:self];
}
- (void)tick {
    if (!_core) return;
    _status = _core->status();
    AFHistory *h = [AFHistory shared];
    if (_status.videoCount > 0) [h torrent:self.infoHash title:AFText(_status.torrentName) videos:_status.videoCount];
    if (!_listed && _status.videoCount > 1) {
        NSMutableArray *files = [NSMutableArray array];
        for (ts::FileItem const &f : _core->videoFiles()) {
            if (!f.playable) continue;
            NSString *detail = [NSString stringWithFormat:@"%@ MiB", TFNumber(f.size / 1048576.0,1)];
            if (!f.folder.empty()) detail = [detail stringByAppendingFormat:@" · %@",AFText(f.folder)];
            [files addObject:@{@"index":@(f.index),@"name":AFText(f.name),@"detail":detail}];
        }
        if (files.count > 1) {
            [h registerFiles:files hash:self.infoHash]; _listed = YES;
            [[NSNotificationCenter defaultCenter] postNotificationName:AFHistoryChanged object:h];
        }
    }
    if (_status.file >= 0) [h torrent:self.infoHash file:_status.file name:self.title];
    [self notePosition];
    BOOL open = _player.isOpen;
    [_player tick];
    if (open && !_player.isOpen) [h save];                  // it noticed that the player was closed
    if (_player.isOpen && ++_sinceSave >= 15) [self savePosition];
    // Sleep would stop the download. Once it is complete, the iPad may sleep as usual.
    [UIApplication sharedApplication].idleTimerDisabled = self.state != AFStreamFailed && _status.fileProgress < 1;
    [self react];
    [self changed];
}
- (void)followingChanged:(NSNotification *)note { TFConfigurePieces(); }
- (void)notePosition {
    double p = 0, l = 0;
    if ([_player position:&p length:&l]) {
        if (_core) _core->playhead(p);
        [[AFHistory shared] torrent:self.infoHash file:_status.file position:p length:l];
    }
}
- (void)savePosition {
    if (!_core || !_player.isOpen) return;
    _sinceSave = 0;
    [self notePosition];
    [[AFHistory shared] save];
}
// Opens what can be opened on the Stream tab. On another tab it only says so, and never interrupts.
- (void)react {
    UITabBarController *tabs = AFTabs();
    if ([UIApplication sharedApplication].applicationState != UIApplicationStateActive || tabs.presentedViewController) return;
    BOOL here = tabs.selectedIndex == AFTabStream;
    AFStreamState now = self.state;
    if (now == AFStreamChoosing && !_asked) {
        AFWatch *w = self.watch;
        if (_requestedFile >= 0) {
            int file = _requestedFile; _requestedFile = -1;
            if ([self canPlay:file]) { _asked = YES; [self pick:file]; return; }
        }
        BOOL saved = NO;
        for (AFSeries *entry in [AFStore shared].series)
            if (entry.savedTorrent && [entry.torrentItem.infoHash.lowercaseString isEqual:self.infoHash.lowercaseString]) { saved = YES; break; }
        if (!saved && w.file >= 0 && [w resumeAt:w.file] > 0 && [self canPlay:(int)w.file]) { _asked = YES; [self pick:(int)w.file]; return; }    // from History
        if (here) { _asked = YES; [self chooseVideo]; return; }
    }
    if (now == AFStreamReady && !_opened) {
        _opened = YES;
        if (here) { [self play]; return; }
    } else if (now == AFStreamReady) return;
    if (here || _told == now) return;
    _told = now;
    if (now == AFStreamReady) AFToastAction([[L(@"Ready to play:") stringByAppendingString:@" "] stringByAppendingString:self.title], L(@"Play"), ^{ AFSelectTab(AFTabStream); [self play]; });
    if (now == AFStreamChoosing) AFToastAction([[L(@"Several videos in") stringByAppendingString:@" "] stringByAppendingString:self.title], L(@"Choose"), ^{ AFSelectTab(AFTabStream); [self react]; });
    if (now == AFStreamFailed) AFToastAction([[L(@"The video didn't open:") stringByAppendingString:@" "] stringByAppendingString:self.stateText], L(@"Show"), ^{ AFSelectTab(AFTabStream); });
}

#pragma mark The player

- (void)play {
    UITabBarController *tabs = AFTabs();
    if (self.state != AFStreamReady || _player.isOpen || tabs.presentedViewController) return;
    NSString *video = [NSString stringWithFormat:@"%@/%d", self.infoHash, _status.file];
    BOOL again = [video isEqualToString:_playing];
    if (!again) [_player forgetVideo];
    _playing = video; _opened = YES;
    __weak AFStream *weak = self;
    NSArray *files = [[AFHistory shared] filesFor:self.infoHash];
    _player.startupBegan = again ? [NSProcessInfo processInfo].systemUptime : _startupBegan;
    _player.videoTitle = self.title;
    _player.subtitleProfile = TFSubtitleProfile(self.watch.title,self.title,self.infoHash);
    _player.subtitleFileKey = [NSString stringWithFormat:@"TFSubFile.%@.%ld",self.infoHash,(long)_status.file];
    _player.previousFile = TFAdjacentFile(files,_status.file,-1);
    _player.nextFile = TFAdjacentFile(files,_status.file,1);
    _player.leave = ^(NSInteger file) {
        AFStream *stream = weak;
        if (!stream || ![stream->_playing isEqual:video]) return;
        if (file < 0) [stream savePosition];
        else if ([stream canPlay:(int)file]) [stream pick:(int)file];
    };
    _player.ended = ^{
        AFStream *stream = weak;
        if (!stream || ![stream->_playing isEqual:video]) return;
        [stream savePosition];
        AFHistory *history = [AFHistory shared];
        NSString *hash = stream.infoHash;
        NSInteger next = [history nextFile:hash after:stream->_status.file];
        if (next < 0) return;
        for (NSDictionary *file in [history filesFor:hash]) {
            if ([file[@"index"] integerValue] != next) continue;
            [stream->_player offerNext:file[@"name"] play:^{
                AFStream *active = weak;
                if (active && [active->_playing isEqual:video] && [active canPlay:(int)next]) [active pick:(int)next];
            }];
            break;
        }
    };
    [_player openFrom:tabs at:again ? _player.stoppedAt : [self.watch resumeAt:_status.file]];
    [self changed];
}
- (void)screenReturned {
    if (!_player.shown || AFTabs().presentedViewController) return;
    [self savePosition];
    [_player close];
    [self changed];
}

#pragma mark Several videos

- (BOOL)canPlay:(int)file {
    if (_core) for (ts::FileItem const &f : _core->videoFiles()) if (f.index == file) return f.playable;
    return NO;
}
- (void)chooseVideo {
    UITabBarController *tabs = AFTabs();
    if (!_core || tabs.presentedViewController) return;
    [self showFiles:_activeMagnet title:self.watch.title ?: AFText(_status.torrentName)];
}
- (void)showFiles:(NSString *)magnet title:(NSString *)title {
    UITabBarController *tabs = AFTabs();
    NSString *hash = AFMagnetHash(magnet);
    if (!hash || tabs.presentedViewController || ![[AFHistory shared] filesFor:hash].count) return;
    AFFilePicker *p = [AFFilePicker new];
    p.torrentHash = hash;
    p.picked = ^(int index) { [self open:magnet title:title file:index]; };
    UINavigationController *n = [[UINavigationController alloc] initWithRootViewController:p];
    n.navigationBar.barStyle = AFBarStyle();
    n.modalPresentationStyle = UIModalPresentationFormSheet;
    [tabs presentViewController:n animated:YES completion:nil];
}
- (void)pick:(int)index {
    if (!_core) return;
    _status = _core->status();
    if (!self.watch && _activeMagnet)
        [[AFHistory shared] opened:_activeMagnet title:AFText(_status.torrentName) at:[NSDate date]];
    if (_status.file == index && self.state != AFStreamFailed) {
        if (!_player.isOpen) { _playing = nil; _startupBegan = [NSProcessInfo processInfo].systemUptime; }
        [self play]; return;
    }
    [self newVideo];
    if (_status.file >= 0) _startupBegan = [NSProcessInfo processInfo].systemUptime;
    _core->selectFile(index, [self.watch resumeAt:index], bufferPolicy());
    [self tick];
}

#pragma mark Leaving and returning

- (void)memoryIsLow {
    [[AFStore shared] releaseCachedResults];
    if (!_core) return;
    TFLogMemory(@"iOS says that memory is low");
    [self savePosition];
    _core->freeMemory();
    TFLogMemory(@"after cache release");
}
- (void)appDidLeave {
    [_player cancelNext];
    if (!_core) return;
    [self savePosition];
    AFLogAdd(@"the app left the screen");
    UIApplication *app = [UIApplication sharedApplication];
    __block UIBackgroundTaskIdentifier task = [app beginBackgroundTaskWithExpirationHandler:^{ [app endBackgroundTask:task]; task = UIBackgroundTaskInvalid; }];
    _core->setBackground(true);
    // The storage needs a moment to receive the last data; then free that memory too.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (app.applicationState == UIApplicationStateBackground && self->_core) self->_core->freeMemory();
        if (task == UIBackgroundTaskInvalid) return;
        [app endBackgroundTask:task]; task = UIBackgroundTaskInvalid;
    });
}
- (void)appWillReturn {
    if (!_core) return;
    AFLogAdd(@"the app is back");
    _core->setBackground(false);
    _core->restartServer();
}
- (void)appWillEnd { if (_core) { [self savePosition]; AFLogAdd(@"the app was closed"); } }
@end
