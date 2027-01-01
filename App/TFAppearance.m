#import "AFUI.h"

@interface TFPalette : UIViewController
@end
@implementation TFPalette {
    UIScrollView *_scroll;
    UIView *_page, *_sample;
    UILabel *_title, *_detail, *_hex, *_player;
    UISegmentedControl *_themes;
    UISwitch *_teal;
    NSMutableArray *_swatches, *_sliders, *_channels;
    NSInteger _rgb;
}
- (UILabel *)label:(NSString *)name y:(CGFloat)y {
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(16,y,488,34)];
    label.text = name; label.textColor = AFInk(); label.font = [UIFont boldSystemFontOfSize:17];
    [_page addSubview:label]; return label;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = L(@"Theme and accent");
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:L(@"Cancel") style:UIBarButtonItemStylePlain target:self action:@selector(cancel)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:L(@"Apply") style:UIBarButtonItemStyleDone target:self action:@selector(apply)];
    _scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    _scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    _scroll.backgroundColor = AFGroupBack();
    [self.view addSubview:_scroll];
    _page = [[UIView alloc] initWithFrame:CGRectMake(0,0,520,640)];
    [_scroll addSubview:_page];
    _themes = [[UISegmentedControl alloc] initWithItems:@[L(@"Light"),L(@"Dark gray"),L(@"Black")]];
    _themes.frame = CGRectMake(16,18,488,40); _themes.selectedSegmentIndex = AFCurrentTheme();
    [_themes addTarget:self action:@selector(refresh) forControlEvents:UIControlEventValueChanged];
    [_page addSubview:_themes];
    _sample = [[UIView alloc] initWithFrame:CGRectMake(16,76,488,108)];
    _sample.layer.cornerRadius = 12; [_page addSubview:_sample];
    _title = [self label:L(@"Continue watching") y:89]; _title.frame = CGRectOffset(_title.frame,18,0);
    _detail = [self label:@"TorrentFeed   ·   S01E01" y:132]; _detail.frame = CGRectOffset(_detail.frame,18,0);
    _hex = [self label:nil y:197];
    _swatches = [NSMutableArray array]; _sliders = [NSMutableArray array]; _channels = [NSMutableArray array];
    NSArray *colors = @[@0x3949AB,@0x147BCB,@0x029EB7,@0x00897B,@0x2E984B,@0x89A32F,@0xE7AB16,@0xE56B19,@0xDC4248,@0xD23680,@0x9A44BA,@0x7064E0];
    for (NSInteger i=0;i<12;i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.frame = CGRectMake(22+82*(i%6),240+58*(i/6),66,46);
        b.tag = [colors[i] integerValue];
        b.accessibilityLabel = [NSString stringWithFormat:@"#%06lX",(long)b.tag];
        b.backgroundColor = [UIColor colorWithRed:(b.tag>>16)/255.0 green:((b.tag>>8)&255)/255.0 blue:(b.tag&255)/255.0 alpha:1];
        b.layer.cornerRadius = 9; b.layer.borderColor = AFInk().CGColor;
        [b addTarget:self action:@selector(choose:) forControlEvents:UIControlEventTouchUpInside];
        [_page addSubview:b]; [_swatches addObject:b];
    }
    for (NSInteger i=0;i<3;i++) {
        UILabel *label = [self label:nil y:366+i*46]; [_channels addObject:label];
        UISlider *s = [[UISlider alloc] initWithFrame:CGRectMake(112,362+i*46,390,42)];
        s.maximumValue = 255; s.accessibilityLabel = @[L(@"Red"),L(@"Green"),L(@"Blue")][i];
        [s addTarget:self action:@selector(adjust) forControlEvents:UIControlEventValueChanged];
        [_sliders addObject:s]; [_page addSubview:s];
    }
    [self label:L(@"Keep original player teal") y:514];
    _teal = [[UISwitch alloc] initWithFrame:CGRectMake(450,515,52,32)];
    _teal.on = [NSUserDefaults.standardUserDefaults boolForKey:@"TFPlayerTeal"];
    [_teal addTarget:self action:@selector(refresh) forControlEvents:UIControlEventValueChanged];
    [_page addSubview:_teal];
    _player = [self label:@"−10 s        ▶︎        +10 s" y:566];
    _player.backgroundColor = UIColor.blackColor; _player.textAlignment = NSTextAlignmentCenter;
    _player.layer.cornerRadius = 8; _player.clipsToBounds = YES;
    _rgb = TFCurrentRGB(); [self refresh];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    _page.frame = CGRectMake(MAX(0,(_scroll.bounds.size.width-520)/2),0,520,640);
    _scroll.contentSize = CGSizeMake(520,640);
}
- (void)choose:(UIButton *)sender { _rgb = sender.tag; [self refresh]; }
- (void)adjust {
    _rgb = 0;
    for (UISlider *s in _sliders) _rgb = (_rgb<<8) | (NSInteger)round(s.value);
    [self refresh];
}
- (void)refresh {
    NSInteger theme = _themes.selectedSegmentIndex;
    _sample.backgroundColor = @[UIColor.whiteColor,[UIColor colorWithWhite:0.16 alpha:1],UIColor.blackColor][theme];
    _title.textColor = TFAccent(theme,_rgb,NO);
    _detail.textColor = theme ? UIColor.whiteColor : UIColor.blackColor;
    _hex.text = [NSString stringWithFormat:@"%@   ·   #%06lX",L(@"Accent color"),(long)_rgb];
    _player.textColor = _teal.on ? [UIColor colorWithRed:0.25 green:0.88 blue:0.79 alpha:1] : TFAccent(2,_rgb,NO);
    for (UIButton *b in _swatches) b.layer.borderWidth = b.tag==_rgb ? 3 : 0;
    for (NSInteger i=0;i<3;i++) {
        UISlider *s = _sliders[i]; s.value = (_rgb>>(16-8*i))&255;
        UILabel *label = _channels[i]; label.text = [NSString stringWithFormat:@"%@   %.0f",@[@"R",@"G",@"B"][i],s.value];
    }
}
- (void)cancel { [self.navigationController popViewControllerAnimated:YES]; }
- (void)apply {
    [NSUserDefaults.standardUserDefaults setInteger:_rgb forKey:@"TFAccentRGB"];
    [NSUserDefaults.standardUserDefaults setBool:_teal.on forKey:@"TFPlayerTeal"];
    AFSetTheme((AFTheme)_themes.selectedSegmentIndex);
}
@end
UIViewController *TFAppearance(void) { return [TFPalette new]; }
