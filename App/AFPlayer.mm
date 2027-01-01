#import "TFPlayerControls.h"
#import "TFPlayerLogic.h"
#import "AFPlayer.h"
#import <mach/mach.h>
#import "AFLog.h"
#import "AFPanels.h"
#import "TFSubtitles.h"
#import <AVFoundation/AVFoundation.h>
#import <AVKit/AVKit.h>

void TFLogMemory(NSString *event) {
    mach_task_basic_info_data_t info = {};
    mach_msg_type_number_t count = MACH_TASK_BASIC_INFO_COUNT;
    if (task_info(mach_task_self(), MACH_TASK_BASIC_INFO, (task_info_t)&info, &count) == KERN_SUCCESS)
        AFLogAdd([NSString stringWithFormat:@"%@ | resident %.1f MiB",event,info.resident_size / 1048576.0]);
    else AFLogAdd(event);
}

NSString *AFText(std::string const &s) {
    return [[NSString alloc] initWithBytes:s.data() length:s.size() encoding:NSUTF8StringEncoding]
        ?: [[NSString alloc] initWithBytes:s.data() length:s.size() encoding:NSISOLatin1StringEncoding] ?: @"";
}

static NSString *const kSizeKey = @"subtitleSize";         // percent
static NSString *const kPositionKey = @"subtitlePosition"; // percent of the screen height
static NSString *const kSoundKey = @"soundTrack";          // last choice
static NSString *const kLanguageKey = @"subtitleLanguage"; // last choice, "" = off

@interface AFPlayer () <AFSubtitlePanelDelegate, UIGestureRecognizerDelegate>
@property (nonatomic, weak) UIViewController *presenter;
@property (nonatomic, strong) UIAlertController *nextDialog;
@property (nonatomic, copy) void (^advance)(void);
@property (nonatomic) NSTimeInterval deadline, preparedAt;
@property (nonatomic, strong) AVPlayerViewController *playerVC;
@property (nonatomic, readwrite) BOOL shown;
@property (nonatomic) NSInteger waiting;   // seconds without appearing on screen
@property (nonatomic, strong) AVPlayerItem *item;
@property (nonatomic) BOOL stalled;
@property (nonatomic) BOOL itemReady;      // iOS repeats "ready" for MKV; only the first one counts
@property (nonatomic) BOOL positionKnown;  // the item is where it should be, so its time can be trusted
@property (nonatomic) BOOL playWhenReady;
@property (nonatomic, strong) TFPlayerControls *controls;
@property (nonatomic, strong) NSLayoutConstraint *subtitleClearance;
@property (nonatomic) BOOL scrubbing, seeking;
@property (nonatomic) NSInteger seekNumber;
@property (nonatomic, strong) UIView *playerButtons;
@property (nonatomic, strong) UIButton *soundButton;
@property (nonatomic) NSInteger retries;
@property (nonatomic) CMTime lastTime;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UIButton *subtitleButton;
@property (nonatomic, strong) NSTimer *subtitleTimer;
@property (nonatomic, copy) NSString *subtitleText;
@property (nonatomic) NSInteger subtitleTrack;    // -1 = off
@property (nonatomic) NSInteger subtitleSize;     // percent
@property (nonatomic) NSInteger subtitlePosition; // percent, 0 = bottom
@property (nonatomic, strong) NSLayoutConstraint *subtitleHeight;
@property (nonatomic) NSInteger subtitleDelay;    // tenths of a second
@property (nonatomic, strong) NSMutableDictionary *captionPrefs;
@property (nonatomic, copy) NSString *captionFile;
@property (nonatomic, strong) NSArray *cues;
@property (nonatomic) BOOL localPrefs, usingFile;
@property (nonatomic) BOOL subtitleChosen;        // a track was picked for this video
@end

@implementation AFPlayer

- (instancetype)init {
    if ((self = [super init])) [self forgetVideo];
    return self;
}

// Nothing from the previous video (position, subtitle, delay) applies to the next one.
- (void)forgetVideo {
    self.cues = nil;
    self.captionFile = nil;
    self.usingFile = NO;
    self.subtitleChosen = NO;
    self.subtitleTrack = -1;
    self.subtitleDelay = 0;
    self.retries = 0;
    self.lastTime = kCMTimeZero;
}

- (BOOL)isOpen { return self.playerVC != nil; }
- (double)stoppedAt { return CMTimeGetSeconds(self.lastTime); }

- (void)openFrom:(UIViewController *)vc at:(double)seconds {
    if (self.playerVC || !_core || vc.presentedViewController) return;
    if (!self.subtitleChosen) { // first time for this video: the same sound as last time, if it has it
        NSString *last = [[NSUserDefaults standardUserDefaults] stringForKey:kSoundKey];
        NSUInteger found = last.length ? [[self soundTitles] indexOfObject:last] : NSNotFound;
        if (found != NSNotFound) _core->selectAudio((int)found);
    }
    std::string url = _core->url();
    if (url.empty()) return;
    self.lastTime = CMTimeMakeWithSeconds(seconds, 600);
    self.retries = 0;
    self.playWhenReady = YES;
    self.shown = NO;
    self.waiting = 0;
    self.presenter = vc;
    AFLogAdd(seconds > 3 ? [NSString stringWithFormat:@"opening the player at %.0f s", seconds] : @"opening the player");
    self.playerVC = [[AVPlayerViewController alloc] init];
    self.playerVC.showsPlaybackControls = [[NSUserDefaults standardUserDefaults] boolForKey:@"nativePlayerControls"];
    AFLogAdd(self.playerVC.showsPlaybackControls ? @"controls: native" : @"controls: custom");
    [self loadItem:[NSURL URLWithString:AFText(url)]];
    __weak AFPlayer *weakSelf = self;
    [vc presentViewController:self.playerVC animated:YES completion:^{
        weakSelf.shown = YES;
        weakSelf.playerVC.view.tintColor = [UIColor colorWithRed:0 green:0.478 blue:1 alpha:1]; // iOS's own blue, not the theme's
        [weakSelf addSubtitleViews];
    }];
}

- (BOOL)position:(double *)p length:(double *)l {
    if (!self.item || !self.positionKnown) return NO;
    *p = CMTimeGetSeconds(self.item.currentTime);
    *l = CMTimeGetSeconds(self.item.duration);
    return isfinite(*p) && isfinite(*l) && *l > 0;
}

- (void)tick {
    // Closed, or never appeared: don't leave the sound playing without a picture.
    if (self.playerVC && !self.playerVC.presentingViewController && (self.shown || ++self.waiting > 3)) { [self close]; return; }
    if (self.nextDialog) {
        NSInteger remaining = (NSInteger)ceil(self.deadline - [NSProcessInfo processInfo].systemUptime);
        if ([UIApplication sharedApplication].applicationState != UIApplicationStateActive) [self cancelNext];
        else if (remaining <= 0) [self playNext];
        else self.nextDialog.title = [NSString stringWithFormat:@"Next episode in %ld s",(long)remaining];
    }
    if (!self.item || !self.positionKnown) return;
    CMTime t = self.item.currentTime;
    CMTime left = CMTimeSubtract(self.item.duration, t);
    BOOL atEnd = CMTIME_IS_NUMERIC(left) && CMTimeGetSeconds(left) < 3;
    if (atEnd) self.lastTime = kCMTimeZero;
    else if (CMTIME_IS_NUMERIC(t)) self.lastTime = t; // to continue from here next time or after a failure
}

#pragma mark - Subtitles

- (NSString *)titleWithLanguage:(NSString *)language name:(NSString *)name {
    if (language.length == 0) return name;
    NSString *title = [[NSLocale localeWithLocaleIdentifier:@"en"] displayNameForKey:NSLocaleIdentifier value:language] ?: language;
    if (name.length && [name caseInsensitiveCompare:title] != NSOrderedSame) return [NSString stringWithFormat:@"%@ (%@)", title, name];
    return title;
}

// The sound tracks of an MP4, which iOS itself can switch.
- (AVMediaSelectionGroup *)soundGroup {
    if (!self.itemReady || (_core && !_core->audioTracks().empty())) return nil;
    return [self.item.asset mediaSelectionGroupForMediaCharacteristic:AVMediaCharacteristicAudible];
}

- (NSArray<NSString *> *)soundTitles {
    NSMutableArray *titles = [NSMutableArray array];
    for (ts::AudioInfo const &a : _core->audioTracks()) { // MKV
        NSString *title = [self titleWithLanguage:AFText(a.language) name:AFText(a.name)];
        if (title.length == 0) title = [NSString stringWithFormat:@"Track %d", (int)titles.count + 1];
        [titles addObject:[NSString stringWithFormat:@"%@ · %@", title, AFText(a.codec)]];
    }
    if (titles.count) return titles;
    for (AVMediaSelectionOption *o in [self soundGroup].options) { // MP4
        NSString *language = o.extendedLanguageTag;
        if ([language isEqualToString:@"und"]) language = nil;
        NSString *title = language.length ? [self titleWithLanguage:language name:@""] : @"";
        title = title.length ? [NSString stringWithFormat:@"%d · %@", (int)titles.count + 1, title]
            : [NSString stringWithFormat:@"Track %d", (int)titles.count + 1];
        [titles addObject:title];
    }
    if (titles.count == 0) for (AVPlayerItemTrack *t in self.item.tracks)
        if ([t.assetTrack.mediaType isEqualToString:AVMediaTypeAudio] && titles.count == 0) [titles addObject:@"Track 1"];
    return titles;
}

- (NSInteger)currentSound {
    if (!_core->audioTracks().empty()) return _core->audioTrack();
    AVMediaSelectionGroup *g = [self soundGroup];
    AVMediaSelectionOption *o = g ? [self.item selectedMediaOptionInMediaSelectionGroup:g] : nil;
    NSUInteger i = o ? [g.options indexOfObject:o] : NSNotFound;
    return i == NSNotFound ? 0 : (NSInteger)i;
}

// Same sound as last time, if this MP4 has it. (An MKV is handled before the player opens.)
- (void)useSavedSoundOfItem {
    AVMediaSelectionGroup *g = [self soundGroup];
    if (g.options.count < 2) return;
    NSString *last = [[NSUserDefaults standardUserDefaults] stringForKey:kSoundKey];
    NSUInteger i = last.length ? [[self soundTitles] indexOfObject:last] : NSNotFound;
    if (i < g.options.count) [self.item selectMediaOption:g.options[i] inMediaSelectionGroup:g];
}

- (void)soundButtonTapped {
    if (!self.playerVC || self.playerVC.presentedViewController || !_core) return;
    NSArray<NSString *> *titles = [self soundTitles];
    AFChoicePanel *panel = [[AFChoicePanel alloc] init];
    panel.header = @"Sound track";
    panel.titles = titles;
    panel.selected = [self currentSound];
    panel.footer = titles.count == 0 ? (self.itemReady ? @"This video has no sound that the app can play." : @"The video is still opening.")
        : titles.count == 1 ? @"This video has only one sound track." : nil;
    __weak AFPlayer *weakSelf = self;
    panel.picked = ^(NSInteger index) { [weakSelf useSound:index title:titles[(NSUInteger)index]]; };
    [self showPanel:panel from:self.soundButton height:130 + 44 * (CGFloat)titles.count];
}

- (void)useSound:(NSInteger)index title:(NSString *)title {
    if (!self.item || !_core) return;
    [[NSUserDefaults standardUserDefaults] setObject:title forKey:kSoundKey];
    AFLogAdd([@"sound: " stringByAppendingString:title]);
    if (_core->audioTracks().empty()) {
        AVMediaSelectionGroup *g = [self soundGroup];
        if (index < (NSInteger)g.options.count) [self.item selectMediaOption:g.options[(NSUInteger)index] inMediaSelectionGroup:g];
        return;
    }
    if (index == _core->audioTrack()) return;
    _core->selectAudio((int)index);
    CMTime now = self.item.currentTime;
    if (self.positionKnown && CMTIME_IS_NUMERIC(now)) self.lastTime = now;
    if (!self.controls) self.playWhenReady = self.playerVC.player.rate != 0 || self.stalled || !self.itemReady;
    [self loadItem:[NSURL URLWithString:AFText(_core->url())]]; // continues from the same moment
}

- (void)showPanel:(UIViewController *)panel from:(UIView *)button height:(CGFloat)height {
    panel.modalPresentationStyle = UIModalPresentationPopover;
    panel.preferredContentSize = CGSizeMake(360, MIN(600, height));
    panel.popoverPresentationController.sourceView = button;
    panel.popoverPresentationController.sourceRect = button.bounds;
    panel.popoverPresentationController.backgroundColor = AFGroupBack();
    panel.popoverPresentationController.permittedArrowDirections = UIPopoverArrowDirectionUp | UIPopoverArrowDirectionRight;
    [self.playerVC presentViewController:panel animated:YES completion:nil];
}

- (UIButton *)playerButton:(NSString *)title action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:17];
    b.backgroundColor = [UIColor colorWithWhite:0 alpha:0.65];
    b.layer.cornerRadius = 8;
    b.layer.borderWidth = 1;
    b.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.35].CGColor;
    b.translatesAutoresizingMaskIntoConstraints = NO;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (NSArray<NSString *> *)subtitleTitles {
    NSMutableArray *titles = [NSMutableArray array];
    for (ts::SubtitleInfo const &i : _core->subtitles()) {
        NSString *title = [self titleWithLanguage:AFText(i.language) name:AFText(i.name)];
        if (title.length == 0) title = [NSString stringWithFormat:@"Subtitle %d", i.id + 1];
        [titles addObject:title];
    }
    return titles;
}

- (NSString *)profileKey {
    return [@"TFSubProfile." stringByAppendingString:self.subtitleProfile];
}
- (void)loadCaptionPreferences {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    NSDictionary *local = [d dictionaryForKey:self.profileKey];
    self.localPrefs = local!=nil;
    self.captionPrefs = [@{@"primary":@"Last choice",@"fallback":@"None",@"last":[d stringForKey:kLanguageKey] ?: @"",
        @"color":@"White",@"font":@"Bold",@"stroke":@"Normal",@"back":@"Transparent",
        @"size":[d objectForKey:kSizeKey] ?: @100,@"position":[d objectForKey:kPositionKey] ?: @8} mutableCopy];
    [self.captionPrefs addEntriesFromDictionary:local ?: [d dictionaryForKey:@"TFSubDefaults"] ?: @{}];
    self.subtitleSize = MAX(50,MIN(250,[self.captionPrefs[@"size"] integerValue]));
    self.subtitlePosition = MAX(0,MIN(90,[self.captionPrefs[@"position"] integerValue]));
}
- (void)saveCaptionPreferences {
    [NSUserDefaults.standardUserDefaults setObject:self.captionPrefs forKey:self.localPrefs ? self.profileKey : @"TFSubDefaults"];
}
- (void)saveFilePreferences {
    NSMutableDictionary *file = [@{@"delay":@(self.subtitleDelay),@"active":@(self.usingFile)} mutableCopy];
    if (self.captionFile) file[@"name"] = self.captionFile;
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    if (self.captionFile || self.subtitleDelay) [d setObject:file forKey:self.subtitleFileKey];
    else [d removeObjectForKey:self.subtitleFileKey];
}
- (void)addSubtitleViews {
    if (!self.playerVC || !_core) return;
    if (!self.subtitleChosen) {
        self.subtitleChosen = YES;
        [self loadCaptionPreferences];
        NSDictionary *file = [NSUserDefaults.standardUserDefaults dictionaryForKey:self.subtitleFileKey];
        self.subtitleDelay = MAX(-6000,MIN(6000,[file[@"delay"] integerValue]));
        self.captionFile = [file[@"name"] lastPathComponent];
        if (self.captionFile.length)
            self.cues = TFReadCaptions([TFSubtitleFolder() stringByAppendingPathComponent:self.captionFile]);
        self.usingFile = self.cues.count && [file[@"active"] boolValue];
        self.subtitleTrack = TFSubtitleChoice([self subtitleTitles],self.captionPrefs);
    }
    _core->selectSubtitle(self.usingFile ? -1 : (int)self.subtitleTrack);

    // The text goes between the video and the player's own controls.
    UIView *overlay = self.playerVC.contentOverlayView;
    UILabel *label = [[UILabel alloc] init];
    label.numberOfLines = 0;
    label.textAlignment = NSTextAlignmentCenter;
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.layer.shadowColor = [UIColor blackColor].CGColor;
    label.layer.shadowOpacity = 1;
    label.layer.shadowRadius = 2;
    label.layer.shadowOffset = CGSizeMake(0, 1);
    label.layer.shouldRasterize = YES;
    label.layer.rasterizationScale = [UIScreen mainScreen].scale;
    [overlay addSubview:label];
    [NSLayoutConstraint activateConstraints:@[
        [label.centerXAnchor constraintEqualToAnchor:overlay.centerXAnchor],
        [label.widthAnchor constraintLessThanOrEqualToAnchor:overlay.widthAnchor multiplier:0.9],
        [label.topAnchor constraintGreaterThanOrEqualToAnchor:overlay.topAnchor], // never leaves the screen
    ]];
    self.subtitleLabel = label;
    [self placeSubtitle];
    self.subtitleText = nil;

    UIView *view = self.playerVC.view;
    if (!self.playerVC.showsPlaybackControls) {
        [self installControls:view];
        self.subtitleClearance = [label.bottomAnchor constraintLessThanOrEqualToAnchor:overlay.bottomAnchor];
        self.subtitleClearance.priority = 950;
        self.subtitleClearance.active = YES;
    }
    UIView *buttons = [[UIView alloc] init];
    buttons.translatesAutoresizingMaskIntoConstraints = NO;
    self.soundButton = [self playerButton:@"Sound" action:@selector(soundButtonTapped)];
    self.subtitleButton = [self playerButton:@"Subtitles" action:@selector(subtitleButtonTapped)];
    [buttons addSubview:self.soundButton];
    [buttons addSubview:self.subtitleButton];
    [view addSubview:buttons];
    [NSLayoutConstraint activateConstraints:@[
        [buttons.topAnchor constraintEqualToAnchor:view.topAnchor constant:self.controls ? 24 : 84],
        [buttons.trailingAnchor constraintEqualToAnchor:view.trailingAnchor constant:-20],
        [buttons.heightAnchor constraintEqualToConstant:44],
        [self.soundButton.leadingAnchor constraintEqualToAnchor:buttons.leadingAnchor],
        [self.soundButton.topAnchor constraintEqualToAnchor:buttons.topAnchor],
        [self.soundButton.bottomAnchor constraintEqualToAnchor:buttons.bottomAnchor],
        [self.soundButton.widthAnchor constraintEqualToConstant:90],
        [self.subtitleButton.leadingAnchor constraintEqualToAnchor:self.soundButton.trailingAnchor constant:12],
        [self.subtitleButton.trailingAnchor constraintEqualToAnchor:buttons.trailingAnchor],
        [self.subtitleButton.topAnchor constraintEqualToAnchor:buttons.topAnchor],
        [self.subtitleButton.bottomAnchor constraintEqualToAnchor:buttons.bottomAnchor],
        [self.subtitleButton.widthAnchor constraintEqualToConstant:112],
    ]];
    self.playerButtons = buttons;

    // A tap anywhere brings the button back, together with the player's controls.
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapSurface)];
    tap.cancelsTouchesInView = NO;
    tap.delegate = self;
    UITapGestureRecognizer *skip = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(skipVideo:)];
    skip.numberOfTapsRequired = 2;
    skip.cancelsTouchesInView = NO;
    skip.delegate = self;
    [view addGestureRecognizer:skip];
    [tap requireGestureRecognizerToFail:skip];
    [view addGestureRecognizer:tap];
    [self showSubtitleButton];

    [self.subtitleTimer invalidate];
    self.subtitleTimer = [NSTimer timerWithTimeInterval:0.1 target:self selector:@selector(updateSubtitle) userInfo:nil repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:self.subtitleTimer forMode:NSRunLoopCommonModes];
}

- (void)removeSubtitleViews {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideSubtitleButton) object:nil];
    [self.subtitleTimer invalidate];
    self.subtitleTimer = nil;
    [self.subtitleLabel removeFromSuperview];
    [self.controls removeFromSuperview]; self.controls = nil;
    self.subtitleClearance = nil; self.subtitleHeight = nil;
    [self.playerButtons removeFromSuperview];
    self.playerButtons = nil;
    self.soundButton = nil;
    self.subtitleLabel = nil;
    self.subtitleButton = nil;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    if (!self.controls && [(UITapGestureRecognizer *)gesture numberOfTapsRequired] != 2) return YES;
    for (UIView *v = touch.view; v; v = v.superview)
        if ([v isKindOfClass:[UIControl class]] || v == self.playerButtons || v == self.controls) return NO;
    return !self.playerVC.presentedViewController;
}

- (void)skipVideo:(UITapGestureRecognizer *)gesture {
    double now, duration;
    if (gesture.state != UIGestureRecognizerStateRecognized || ![self position:&now length:&duration]) return;
    UIView *view = gesture.view;
    BOOL forward = [gesture locationInView:view].x >= CGRectGetMidX(view.bounds);
    double target = MAX(0.0, MIN(duration, now + (forward ? 10.0 : -10.0)));
    if (target == now) return;
    [self seekSeconds:target];
    UILabel *hint = [[UILabel alloc] initWithFrame:CGRectMake(0,0,104,48)];
    hint.center = CGPointMake(view.bounds.size.width * (forward ? 0.75 : 0.25), CGRectGetMidY(view.bounds));
    hint.text = forward ? @"+10 s" : @"−10 s";
    hint.textAlignment = NSTextAlignmentCenter;
    hint.textColor = UIColor.whiteColor;
    hint.backgroundColor = [UIColor colorWithWhite:0 alpha:0.65];
    hint.layer.cornerRadius = 12; hint.clipsToBounds = YES; hint.userInteractionEnabled = NO;
    [view addSubview:hint];
    [UIView animateWithDuration:0.25 delay:0.45 options:0 animations:^{ hint.alpha = 0; }
                     completion:^(BOOL finished) { [hint removeFromSuperview]; }];
}

// Give skipping priority over a competing double tap on the video surface.
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)a shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)b {
    return [a isKindOfClass:[UITapGestureRecognizer class]] && [(UITapGestureRecognizer *)a numberOfTapsRequired] == 2 &&
           [b isKindOfClass:[UITapGestureRecognizer class]] && [(UITapGestureRecognizer *)b numberOfTapsRequired] == 2;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)a shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)b {
    if ([self gestureRecognizer:a shouldBeRequiredToFailByGestureRecognizer:b]) return NO;
    return YES;
}

- (void)installControls:(UIView *)view {
    TFPlayerControls *c = [[TFPlayerControls alloc] initWithTitle:self.videoTitle];
    self.controls = c;
    c.frame = view.bounds;
    c.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [view addSubview:c];
    [c.done addTarget:self action:@selector(exitPlayer:) forControlEvents:UIControlEventTouchUpInside];
    [c.previous addTarget:self action:@selector(exitPlayer:) forControlEvents:UIControlEventTouchUpInside];
    [c.next addTarget:self action:@selector(exitPlayer:) forControlEvents:UIControlEventTouchUpInside];
    c.previous.enabled = self.previousFile >= 0;
    c.next.enabled = self.nextFile >= 0;
    c.previous.alpha = c.previous.enabled ? 1 : 0.28;
    c.next.alpha = c.next.enabled ? 1 : 0.28;
    [c.toggle addTarget:self action:@selector(togglePlay) forControlEvents:UIControlEventTouchUpInside];
    [c.back addTarget:self action:@selector(skipButton:) forControlEvents:UIControlEventTouchUpInside];
    [c.forward addTarget:self action:@selector(skipButton:) forControlEvents:UIControlEventTouchUpInside];
    [c.slider addTarget:self action:@selector(beginScrub:) forControlEvents:UIControlEventTouchDown];
    [c.slider addTarget:self action:@selector(previewTime:) forControlEvents:UIControlEventValueChanged];
    [c.slider addTarget:self action:@selector(commitTime:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
    [c.slider addTarget:self action:@selector(cancelScrub) forControlEvents:UIControlEventTouchCancel];
    [self syncControls];
}
- (void)exitPlayer:(UIButton *)button {
    if (!self.playerVC.presentingViewController || self.playerVC.isBeingDismissed || self.playerVC.presentedViewController) return;
    NSInteger file = button == self.controls.previous ? self.previousFile : button == self.controls.next ? self.nextFile : -1;
    double now, duration;
    if ([self position:&now length:&duration]) self.lastTime = now < duration-3 ? self.item.currentTime : kCMTimeZero;
    if (self.leave) self.leave(-1);
    [self.playerVC.player pause];
    self.playWhenReady = NO;
    self.stalled = NO;
    void (^leave)(NSInteger) = self.leave;
    UIViewController *host = self.playerVC.presentingViewController;
    [self close];
    [host dismissViewControllerAnimated:YES completion:^{
        if (file >= 0 && leave) leave(file);
    }];
}
- (void)syncControls {
    if (!self.controls || !self.item) return;
    BOOL ready = self.positionKnown && self.itemReady;
    BOOL busy = TFNeedsSpinner(ready,self.playWhenReady,self.stalled,self.item.playbackBufferEmpty,self.seeking);
    [self.controls playing:self.playWhenReady buffering:busy];
    if (self.scrubbing || self.seeking) return;
    double now, duration;
    if ([self position:&now length:&duration]) [self.controls displayTime:now duration:duration preview:NO];
    else [self.controls displayTime:0 duration:0 preview:NO];
}
- (void)togglePlay {
    self.playWhenReady = !self.playWhenReady;
    self.stalled = NO;
    if (!self.playWhenReady) [self.playerVC.player pause];
    else if (self.itemReady) {
        double now, duration;
        if ([self position:&now length:&duration] && now >= duration - 0.1) [self seekSeconds:0];
        [self.playerVC.player play];
    }
    [self showSubtitleButton];
    [self syncControls];
}
- (void)seekSeconds:(double)target {
    double now, duration;
    if (![self position:&now length:&duration]) return;
    target = TFSeekTarget(target,duration);
    self.seeking = YES;
    NSInteger run = ++self.seekNumber;
    AVPlayerItem *item = self.item;
    __weak AFPlayer *weak = self;
    [item seekToTime:CMTimeMakeWithSeconds(target,600) toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero completionHandler:^(BOOL finished) {
        dispatch_async(dispatch_get_main_queue(), ^{
            AFPlayer *owner = weak;
            if (!owner || owner.item != item || owner.seekNumber != run) return;
            owner.seeking = NO;
            if (finished && owner.controls && owner.playWhenReady && !owner.stalled) [owner.playerVC.player play];
            [owner syncControls];
        });
    }];
    [self.controls displayTime:target duration:duration preview:NO];
    if (self.controls.visible) [self showSubtitleButton];
    AFLogAdd([NSString stringWithFormat:@"seek %.1f to %.1f s",now,target]);
}
- (void)skipButton:(UIButton *)sender {
    double now, duration;
    if ([self position:&now length:&duration]) [self seekSeconds:now + (sender == self.controls.forward ? 10 : -10)];
    [self showSubtitleButton];
}
- (void)beginScrub:(UISlider *)slider {
    self.scrubbing = YES;
    [self previewTime:slider];
}
- (void)previewTime:(UISlider *)slider {
    double now, duration;
    if (![self position:&now length:&duration]) return;
    // Accessibility adjustments can send ValueChanged without a touch sequence.
    [self.controls displayTime:slider.value*duration duration:duration preview:self.scrubbing];
    if (!self.scrubbing) [self commitTime:slider];
}
- (void)cancelScrub {
    self.scrubbing = NO;
    [self syncControls];
    [self showSubtitleButton];
}
- (void)commitTime:(UISlider *)slider {
    self.scrubbing = NO;
    double now, duration;
    if ([self position:&now length:&duration]) [self seekSeconds:slider.value*duration];
    [self showSubtitleButton];
}
- (void)tapSurface {
    if (self.controls.visible) [self setBars:NO];
    else [self showSubtitleButton];
}
- (void)setBars:(BOOL)visible {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideSubtitleButton) object:nil];
    if (visible) {
        [self.controls.superview bringSubviewToFront:self.controls];
        [self.playerButtons.superview bringSubviewToFront:self.playerButtons];
    }
    [UIView animateWithDuration:0.2 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:^{
        self.playerButtons.alpha = visible ? 1 : 0;
        [self.controls setVisible:visible];
        self.subtitleClearance.constant = visible && self.controls ? -132 : 0;
        [self.subtitleLabel.superview layoutIfNeeded];
    } completion:nil];
    if (visible) [self performSelector:@selector(hideSubtitleButton) withObject:nil afterDelay:5];
}
- (void)showSubtitleButton { [self setBars:YES]; }
- (void)hideSubtitleButton {
    if (self.playerVC.presentedViewController || self.scrubbing || (self.controls && (!self.playWhenReady || UIAccessibilityIsVoiceOverRunning()))) {
        [self performSelector:@selector(hideSubtitleButton) withObject:nil afterDelay:2];
        return;
    }
    [self setBars:NO];
}

- (void)refreshPanel:(AFSubtitlePanel *)panel {
    NSArray *tracks = [self subtitleTitles];
    panel.selected = self.usingFile ? (NSInteger)tracks.count : self.subtitleTrack;
    panel.tracks = self.cues.count ? [tracks arrayByAddingObject:[@"File · " stringByAppendingString:self.captionFile]] : tracks;
    panel.external = self.captionFile;
    panel.prefs = self.captionPrefs;
    panel.local = self.localPrefs;
    panel.scopeName = [self.subtitleProfile hasPrefix:@"series/"] ? @"Customize this series" : @"Customize this torrent";
    panel.size = self.subtitleSize;
    panel.position = self.subtitlePosition;
    panel.delay = self.subtitleDelay;
    if (panel.isViewLoaded) { [panel showValues]; [panel.tableView reloadData]; }
}
- (void)subtitleButtonTapped {
    if (!self.playerVC || self.playerVC.presentedViewController || !_core) return;
    AFSubtitlePanel *panel = [[AFSubtitlePanel alloc] init];
    panel.delegate = self;
    [self refreshPanel:panel];
    __weak AFPlayer *owner = self;
    __weak AFSubtitlePanel *weakPanel = panel;
    panel.option = ^(NSString *key, NSString *value) {
        [owner changeCaption:key value:value panel:weakPanel];
    };
    [self showPanel:panel from:self.subtitleButton height:600];
}
- (void)changeCaption:(NSString *)key value:(NSString *)value panel:(AFSubtitlePanel *)panel {
    if (!_core || !panel || !self.playerVC) return;
    NSArray *tracks = [self subtitleTitles];
    BOOL automatic = NO;
    if ([key isEqual:@"scope"]) {
        if (self.localPrefs) {
            [NSUserDefaults.standardUserDefaults removeObjectForKey:self.profileKey];
            [self loadCaptionPreferences];
            automatic = YES;
        } else self.localPrefs = YES;
    } else if ([key isEqual:@"file"]) {
        NSArray *cues = TFReadCaptions([TFSubtitleFolder() stringByAppendingPathComponent:value.lastPathComponent]);
        if (!cues.count) {
            AFAlert(panel,@"Cannot read subtitles",@"Choose a valid SRT or WebVTT file up to 2 MiB.");
            return;
        }
        self.cues = cues;
        self.captionFile = value;
        self.usingFile = YES;
    } else if ([key isEqual:@"detach"]) {
        self.cues = nil; self.captionFile = nil; self.usingFile = NO;
        automatic = YES;
    } else if ([key isEqual:@"track"]) {
        self.usingFile = self.cues.count && panel.selected==(NSInteger)tracks.count;
        if (!self.usingFile) {
            self.subtitleTrack = panel.selected;
            self.captionPrefs[@"last"] = panel.selected<0 ? @"" : tracks[panel.selected];
        }
    } else {
        self.captionPrefs[key] = value;
        automatic = [key isEqual:@"primary"] || [key isEqual:@"fallback"];
        if (automatic) self.usingFile = NO;
    }
    if (automatic) self.subtitleTrack = TFSubtitleChoice(tracks,self.captionPrefs);
    [self saveCaptionPreferences];
    [self saveFilePreferences];
    _core->selectSubtitle(self.usingFile ? -1 : (int)self.subtitleTrack);
    [self refreshPanel:panel];
    [self placeSubtitle];
    self.subtitleText = nil;
    [self updateSubtitle];
}
- (void)subtitlePanelDidChange:(AFSubtitlePanel *)panel {
    if (self.subtitleDelay!=panel.delay) {
        self.subtitleDelay = panel.delay;
        [self saveFilePreferences];
    }
    if (self.subtitleSize!=panel.size || self.subtitlePosition!=panel.position) {
        self.subtitleSize = panel.size;
        self.subtitlePosition = panel.position;
        self.captionPrefs[@"size"] = @(panel.size);
        self.captionPrefs[@"position"] = @(panel.position);
        [self saveCaptionPreferences];
        [self placeSubtitle];
    }
    self.subtitleText = nil;
    [self updateSubtitle];
}

// The bottom of the text goes at this percentage of the height, with the iPad upright or on its side.
- (void)placeSubtitle {
    UIView *overlay = self.subtitleLabel.superview;
    if (!overlay) return;
    self.subtitleHeight.active = NO;
    self.subtitleHeight = [NSLayoutConstraint constraintWithItem:self.subtitleLabel attribute:NSLayoutAttributeBottom
        relatedBy:NSLayoutRelationEqual toItem:overlay attribute:NSLayoutAttributeBottom
        multiplier:1 - self.subtitlePosition / 100.0 constant:0];
    self.subtitleHeight.priority = 900;
    self.subtitleHeight.active = YES;
}

- (void)updateSubtitle {
    [self syncControls];
    if (!self.subtitleLabel || !self.item || !_core) return;
    double now = CMTimeGetSeconds(self.item.currentTime);
    if (!isfinite(now)) return;
    double time = now - self.subtitleDelay / 10.0;
    NSString *text = self.usingFile ? TFCaption(self.cues,time) : AFText(_core->subtitleAt(time));
    if (!self.usingFile && text.length == 0 && self.subtitleTrack >= 0 && _core->subtitleLoading()) text = @"…";
    if (self.subtitleText && [text isEqualToString:self.subtitleText]) return;
    self.subtitleText = text;
    NSDictionary *prefs = self.captionPrefs;
    CGFloat size = 34*self.subtitleSize/100.0;
    UIFont *font = [prefs[@"font"] isEqual:@"Regular"] ? [UIFont systemFontOfSize:size] :
        [prefs[@"font"] isEqual:@"Italic"] ? [UIFont italicSystemFontOfSize:size] : [UIFont boldSystemFontOfSize:size];
    UIColor *ink = @{@"Yellow":UIColor.yellowColor,@"Cyan":UIColor.cyanColor,@"Green":UIColor.greenColor}[prefs[@"color"]] ?: UIColor.whiteColor;
    UIColor *back = @{@"Dim black":[UIColor colorWithWhite:0 alpha:0.6],@"Black":UIColor.blackColor,
        @"Navy":[UIColor colorWithRed:0.04 green:0.09 blue:0.2 alpha:0.85]}[prefs[@"back"]] ?: UIColor.clearColor;
    NSNumber *stroke = @{@"None":@0,@"Thin":@(-1.5),@"Thick":@(-5)}[prefs[@"stroke"]] ?: @(-3);
    self.subtitleLabel.layer.shadowOpacity = stroke.doubleValue==0 ? 0 : 1;
    self.subtitleLabel.attributedText = [[NSAttributedString alloc] initWithString:text attributes:@{
        NSFontAttributeName:font, NSForegroundColorAttributeName:ink, NSBackgroundColorAttributeName:back,
        NSStrokeColorAttributeName:UIColor.blackColor, NSStrokeWidthAttributeName:stroke
    }];
    self.subtitleLabel.textAlignment = NSTextAlignmentCenter;
}

#pragma mark - Player item

- (void)loadItem:(NSURL *)url {
    [self dropItem];
    self.stalled = NO;
    self.preparedAt = [NSProcessInfo processInfo].systemUptime;
    self.itemReady = NO;
    self.positionKnown = NO; self.seeking = NO; self.scrubbing = NO;
    self.item = [AVPlayerItem playerItemWithURL:url];
    [self.item addObserver:self forKeyPath:@"status" options:0 context:NULL];
    [self.item addObserver:self forKeyPath:@"playbackLikelyToKeepUp" options:0 context:NULL];
    NSNotificationCenter *c = [NSNotificationCenter defaultCenter];
    [c addObserver:self selector:@selector(playbackStalled:) name:AVPlayerItemPlaybackStalledNotification object:self.item];
    [c addObserver:self selector:@selector(playerNote:) name:AVPlayerItemNewErrorLogEntryNotification object:self.item];
    [c addObserver:self selector:@selector(playbackEnded:) name:AVPlayerItemDidPlayToEndTimeNotification object:self.item];
    [c addObserver:self selector:@selector(playbackBroke:) name:AVPlayerItemFailedToPlayToEndTimeNotification object:self.item];
    if (self.playerVC.player) [self.playerVC.player replaceCurrentItemWithPlayerItem:self.item];
    else self.playerVC.player = [AVPlayer playerWithPlayerItem:self.item];
}

- (void)dropItem {
    if (!self.item) return;
    [self.item removeObserver:self forKeyPath:@"status"];
    [self.item removeObserver:self forKeyPath:@"playbackLikelyToKeepUp"];
    NSNotificationCenter *c = [NSNotificationCenter defaultCenter];
    [c removeObserver:self name:AVPlayerItemPlaybackStalledNotification object:self.item];
    [c removeObserver:self name:AVPlayerItemNewErrorLogEntryNotification object:self.item];
    [c removeObserver:self name:AVPlayerItemDidPlayToEndTimeNotification object:self.item];
    [c removeObserver:self name:AVPlayerItemFailedToPlayToEndTimeNotification object:self.item];
    self.item = nil;
}

- (void)close {
    [self cancelNext];
    if (!self.playerVC) return;
    [self removeSubtitleViews];
    [self.playerVC.player pause];
    [self dropItem];
    [self.playerVC.player replaceCurrentItemWithPlayerItem:nil];
    self.playerVC.player = nil;
    self.playerVC = nil;
    self.shown = NO;
    AFLogAdd(@"player closed");
    if (_core) _core->freeMemory();
}

- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    NSString *what = [key copy];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (object != self.item) return;
        if ([what isEqualToString:@"status"]) [self itemStatusChanged];
        else if (self.stalled && (!self.controls || self.playWhenReady) && self.item.playbackLikelyToKeepUp) {
            // iOS 9 does not resume by itself after waiting for data.
            self.stalled = NO;
            AFLogAdd(@"enough data again, resuming");
            [self.playerVC.player play];
        }
    });
}

- (void)itemStatusChanged {
    if (self.item.status == AVPlayerItemStatusReadyToPlay) {
        // For an MKV, iOS says "ready" again and again after a jump. Going back to the last position
        // and pressing play every time made the video loop and the pause button useless.
        if (self.itemReady) return;
        self.itemReady = YES;
        NSTimeInterval now = [NSProcessInfo processInfo].systemUptime;
        if (self.startupBegan > 0) {
            TFLogMemory([NSString stringWithFormat:@"player ready | preparation %.2f s | startup total %.2f s",
                now-self.preparedAt, now-self.startupBegan]);
            self.startupBegan = 0;
        } else TFLogMemory(@"player ready");
        [self useSavedSoundOfItem];
        if (CMTimeGetSeconds(self.lastTime) > 3) {
            __weak AFPlayer *weakSelf = self;
            AVPlayerItem *item = self.item;
            [item seekToTime:self.lastTime completionHandler:^(BOOL finished) {
                dispatch_async(dispatch_get_main_queue(), ^{ if (weakSelf.item == item) weakSelf.positionKnown = YES; });
            }];
        } else {
            self.positionKnown = YES;
        }
        if (self.playWhenReady) [self.playerVC.player play];
    } else if (self.item.status == AVPlayerItemStatusFailed) {
        [self playerFailed:self.item.error];
    }
}

- (void)playbackStalled:(NSNotification *)n {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (n.object != self.item || (self.controls && !self.playWhenReady)) return;
        self.stalled = YES;
        TFLogMemory(@"playback is waiting for data");
    });
}

// Small problems that the iOS player reports about the parts of an MKV.
- (void)playerNote:(NSNotification *)n {
    dispatch_async(dispatch_get_main_queue(), ^{
        AVPlayerItemErrorLogEvent *e = self.item.errorLog.events.lastObject;
        if (e) AFLogAdd([NSString stringWithFormat:@"player note: %@ %ld %@", e.errorDomain, (long)e.errorStatusCode, e.errorComment ?: @""]);
    });
}

- (void)cancelNext {
    UIAlertController *dialog = self.nextDialog;
    self.nextDialog = nil; self.advance = nil;
    if (dialog.presentingViewController && !dialog.isBeingDismissed) [dialog dismissViewControllerAnimated:NO completion:nil];
}
- (void)playNext {
    if (!self.advance || !self.playerVC.presentingViewController) return;
    void (^advance)(void) = self.advance;
    self.advance = nil; self.nextDialog = nil;
    UIViewController *presenter = self.playerVC.presentingViewController;
    [self close];
    [presenter dismissViewControllerAnimated:YES completion:^{
        if ([UIApplication sharedApplication].applicationState == UIApplicationStateActive) advance();
    }];
}
- (void)offerNext:(NSString *)name play:(void (^)(void))play {
    if (!self.playerVC.presentingViewController || self.playerVC.presentedViewController ||
        [UIApplication sharedApplication].applicationState != UIApplicationStateActive) return;
    self.advance = play;
    self.deadline = [NSProcessInfo processInfo].systemUptime + 10;
    UIAlertController *dialog = [UIAlertController alertControllerWithTitle:@"Next episode in 10 s" message:name preferredStyle:UIAlertControllerStyleAlert];
    self.nextDialog = dialog;
    __weak AFPlayer *weak = self;
    [dialog addAction:[UIAlertAction actionWithTitle:@"Play now" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        dispatch_async(dispatch_get_main_queue(), ^{ [weak playNext]; });
    }]];
    [dialog addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
        weak.advance = nil; weak.nextDialog = nil;
    }]];
    [self.playerVC presentViewController:dialog animated:YES completion:nil];
}

- (void)playbackEnded:(NSNotification *)n {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (n.object != self.item) return;
        self.lastTime = kCMTimeZero;
        self.playWhenReady = NO; self.stalled = NO;
        [self showSubtitleButton];
        AFLogAdd(@"end of the video");
        if (self.ended) self.ended();
    });
}

- (void)playbackBroke:(NSNotification *)n {
    NSError *error = n.userInfo[AVPlayerItemFailedToPlayToEndTimeErrorKey];
    dispatch_async(dispatch_get_main_queue(), ^{ if (n.object == self.item) [self playerFailed:error]; });
}

- (void)playerFailed:(NSError *)error {
    if (!self.playerVC) return;
    NSError *cause = error.userInfo[NSUnderlyingErrorKey];
    AFLogAdd([NSString stringWithFormat:@"player error: %@ (%@ %ld) %@", error.localizedDescription, error.domain,
        (long)error.code, cause ? [NSString stringWithFormat:@"/ %@ %ld", cause.domain, (long)cause.code] : @""]);
    if (self.retries < 3 && _core) {
        self.retries++;
        AFLogAdd(@"trying again");
        if (!self.controls) self.playWhenReady = YES;
        [self loadItem:[NSURL URLWithString:AFText(_core->url())]];
        return;
    }
    NSString *message = error.localizedDescription ?: @"Unknown error";
    UIViewController *vc = self.presenter;
    __weak AFPlayer *weakSelf = self;
    [vc dismissViewControllerAnimated:YES completion:^{
        [weakSelf close];
        AFAlert(vc, @"The iPad couldn't play this video", message);
    }];
}

@end
