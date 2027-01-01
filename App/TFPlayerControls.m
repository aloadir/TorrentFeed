#import "TFPlayerControls.h"
#import "AFHistory.h"
#import "AFUI.h"

static UIColor *Accent(void) { return TFPlayerTint(NO); }

// Draw transport icons at the screen scale, including on iOS 9 without system symbols.
static UIImage *Transport(BOOL pause, BOOL previous, BOOL next) {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(28,28), NO, 0);
    CGContextRef c = UIGraphicsGetCurrentContext();
    [[UIColor whiteColor] setFill];
    if (pause) {
        UIRectFill(CGRectMake(6,4,6,20)); UIRectFill(CGRectMake(16,4,6,20));
    } else {
        if (previous) { CGContextTranslateCTM(c,28,0); CGContextScaleCTM(c,-1,1); }
        if (previous || next) UIRectFill(CGRectMake(21,5,3,18));
        CGFloat x = previous || next ? 5 : 7;
        CGContextMoveToPoint(c,x,4); CGContextAddLineToPoint(c,x+16,14);
        CGContextAddLineToPoint(c,x,24); CGContextClosePath(c); CGContextFillPath(c);
    }
    UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

@implementation TFPlayerControls {
    UIView *_top, *_bottom;
    UILabel *_title, *_elapsed, *_remaining, *_preview;
    UIActivityIndicatorView *_spinner;
    UIImage *_playIcon, *_pauseIcon;
    BOOL _playing;
    NSInteger _lastSecond, _lastRemaining;
}
- (UILabel *)labelIn:(UIView *)parent {
    UILabel *label = [UILabel new];
    label.textColor = UIColor.whiteColor;
    label.textAlignment = NSTextAlignmentCenter;
    label.font = [UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightMedium];
    [parent addSubview:label];
    return label;
}
- (UIButton *)button:(NSString *)name text:(NSString *)text image:(UIImage *)image in:(UIView *)parent {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.accessibilityLabel = name;
    button.titleLabel.adjustsFontSizeToFitWidth = YES; button.titleLabel.minimumScaleFactor = 0.65; button.titleLabel.font = [UIFont boldSystemFontOfSize:18];
    [button setTitle:text forState:UIControlStateNormal];
    [button setImage:image forState:UIControlStateNormal];
    [button setTitleColor:Accent() forState:UIControlStateHighlighted];
    [parent addSubview:button];
    return button;
}
- (instancetype)initWithTitle:(NSString *)title {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _top = [UIView new]; _bottom = [UIView new];
    for (UIView *bar in @[_top,_bottom]) {
        bar.backgroundColor = [UIColor colorWithWhite:0.035 alpha:0.85];
        [self addSubview:bar];
    }
    _title = [self labelIn:_top]; _title.text = title;
    _title.font = [UIFont boldSystemFontOfSize:17]; _title.lineBreakMode = NSLineBreakByTruncatingMiddle;
    _done = [self button:L(@"Close player") text:L(@"Done") image:nil in:_top];
    [_done setTitleColor:Accent() forState:UIControlStateNormal];
    _lock = [self button:L(@"Lock player") text:L(@"Lock") image:nil in:_bottom];
    _options = [self button:L(@"Playback options") text:L(@"Options") image:nil in:_bottom];
    for (UIButton *b in @[_lock,_options]) {
        b.titleLabel.adjustsFontSizeToFitWidth = YES; b.titleLabel.minimumScaleFactor = 0.65; b.titleLabel.font = [UIFont boldSystemFontOfSize:16];
        [b setTitleColor:Accent() forState:UIControlStateNormal];
    }
    _previous = [self button:L(@"Previous episode") text:nil image:Transport(NO,YES,NO) in:_bottom];
    _back = [self button:L(@"Rewind") text:@"−10 s" image:nil in:_bottom];
    _playIcon = Transport(NO,NO,NO); _pauseIcon = Transport(YES,NO,NO);
    _toggle = [self button:L(@"Play") text:nil image:_playIcon in:_bottom];
    _toggle.backgroundColor = TFPlayerTint(YES);
    _toggle.layer.cornerRadius = 26;
    _forward = [self button:L(@"Advance") text:@"+10 s" image:nil in:_bottom];
    _next = [self button:L(@"Next episode") text:nil image:Transport(NO,NO,YES) in:_bottom];
    _elapsed = [self labelIn:_bottom]; _remaining = [self labelIn:_bottom];
    _slider = [UISlider new]; _slider.accessibilityLabel = L(@"Video position");
    _slider.minimumTrackTintColor = Accent();
    _slider.maximumTrackTintColor = [UIColor colorWithWhite:1 alpha:0.35];
    [_bottom addSubview:_slider];
    _preview = [self labelIn:self]; _preview.hidden = YES;
    _preview.backgroundColor = [UIColor colorWithWhite:0 alpha:0.9];
    _preview.layer.cornerRadius = 7; _preview.clipsToBounds = YES;
    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhiteLarge];
    _spinner.userInteractionEnabled = NO; _spinner.hidesWhenStopped = YES;
    [self addSubview:_spinner];
    _lastSecond = _lastRemaining = -2;
    [self displayTime:0 duration:0 preview:NO];
    [self setVisible:YES];
    return self;
}
// Keep the video surface and AVKit gestures accessible outside the two bars.
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *target = [super hitTest:point withEvent:event];
    return target == self ? nil : target;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds), h = CGRectGetHeight(self.bounds);
    _top.frame = CGRectMake(0,0,w,80);
    _done.frame = CGRectMake(12,24,72,44);
    _title.frame = CGRectMake(94,24,MAX(0,w-340),44);
    _bottom.frame = CGRectMake(0,h-124,w,124);
    _lock.frame = CGRectMake(12,12,80,48);
    _options.frame = CGRectMake(w-108,12,96,48);
    CGFloat step = MIN(104,(w-224)/5);
    NSInteger offset = -2;
    for (UIButton *b in @[_previous,_back,_toggle,_forward,_next]) {
        CGFloat width = b == _toggle ? 52 : MIN(step,80);
        b.frame = CGRectMake(round(w/2+step*offset-width/2),10,width,52);
        offset++;
    }
    _elapsed.frame = CGRectMake(10,68,82,44);
    _remaining.frame = CGRectMake(w-99,68,90,44);
    _slider.frame = CGRectMake(98,68,MAX(0,w-202),44);
    _spinner.center = CGPointMake(w/2,h/2);
    _preview.frame = CGRectMake(98+_slider.bounds.size.width*_slider.value-52,h-176,104,40);
}
- (void)setVisible:(BOOL)visible {
    _visible = visible;
    _top.alpha = _bottom.alpha = visible ? 1 : 0;
}
- (void)playing:(BOOL)playing buffering:(BOOL)buffering {
    if (_playing != playing) {
        _playing = playing;
        [_toggle setImage:playing ? _pauseIcon : _playIcon forState:UIControlStateNormal];
        _toggle.accessibilityLabel = playing ? L(@"Pause") : L(@"Play");
    }
    if (buffering && !_spinner.isAnimating) [_spinner startAnimating];
    else if (!buffering && _spinner.isAnimating) [_spinner stopAnimating];
}
- (void)displayTime:(double)time duration:(double)duration preview:(BOOL)preview {
    BOOL valid = duration > 0 && isfinite(duration) && isfinite(time);
    _slider.enabled = _back.enabled = _forward.enabled = valid;
    _back.alpha = _forward.alpha = valid ? 1 : 0.4;
    if (!preview && !_slider.tracking) _slider.value = valid ? time/duration : 0;
    NSInteger elapsed = valid ? (NSInteger)time : -1;
    NSInteger remaining = valid ? (NSInteger)ceil(MAX(0,duration-time)) : -1;
    if (elapsed != _lastSecond || remaining != _lastRemaining) {
        _lastSecond = elapsed; _lastRemaining = remaining;
        _elapsed.text = valid ? AFClock(elapsed) : @"–:––";
        _remaining.text = valid ? [@"−" stringByAppendingString:AFClock(remaining)] : @"–:––";
        _slider.accessibilityValue = valid ? [NSString stringWithFormat:L(@"%@ of %@"),_elapsed.text,AFClock(duration)] : L(@"Loading");
    }
    _preview.hidden = !preview;
    if (preview) { _preview.text = _elapsed.text; [self setNeedsLayout]; }
}
@end
