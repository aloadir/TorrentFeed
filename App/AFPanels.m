#import "AFHistory.h"
#import "TFSubtitles.h"
#import "AFPanels.h"

@implementation TFPlaybackPanel
- (instancetype)init { return [super initWithStyle:UITableViewStyleGrouped]; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return self.rows.count; }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s { return L(@"Playback options"); }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    return L(@"Swipe vertically on the left for brightness or on the right for video volume. Pinch to switch between Fit and Fill. Sleep pauses playback.");
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    AFStyleCell(cell);
    cell.textLabel.text = self.rows[p.row][0];
    cell.detailTextLabel.text = self.rows[p.row][1];
    cell.textLabel.textColor = AFInk(); cell.detailTextLabel.textColor = AFSoft();
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p {
    [t deselectRowAtIndexPath:p animated:YES];
    NSArray *row = self.rows[p.row];
    AFSheet(self,[t cellForRowAtIndexPath:p],row[0],row[2],^(NSInteger i) { self.picked(p.row,i); });
}
@end

#pragma mark Subtitles

static NSInteger const kMinSize = 50, kMaxSize = 250, kMaxPosition = 90, kMaxDelay = 6000;

@interface AFSubtitlePanel ()
@property (nonatomic, strong) UISegmentedControl *pages;
@property (nonatomic, strong) UILabel *sizeLabel, *positionLabel, *delayLabel;
@property (nonatomic, strong) NSTimer *holdTimer;
@property (nonatomic, strong) UITableViewCell *sizeCell, *positionCell, *delayCell;
@end

@implementation AFSubtitlePanel

- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStyleGrouped])) {
        _selected = -1;
        _size = 100;
    }
    return self;
}

- (UIButton *)button:(NSString *)title action:(SEL)action tag:(NSInteger)tag {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:17];
    b.backgroundColor = AFHead();
    b.layer.cornerRadius = 6;
    b.tag = tag;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    // Holding a button repeats it, so that small steps do not need many taps.
    UILongPressGestureRecognizer *hold = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(held:)];
    hold.minimumPressDuration = 0.4;
    [b addGestureRecognizer:hold];
    return b;
}

- (void)held:(UILongPressGestureRecognizer *)g {
    if (g.state == UIGestureRecognizerStateBegan) {
        [self.holdTimer invalidate];
        self.holdTimer = [NSTimer timerWithTimeInterval:0.09 target:self selector:@selector(repeatButton:) userInfo:g.view repeats:YES];
        [[NSRunLoop mainRunLoop] addTimer:self.holdTimer forMode:NSRunLoopCommonModes];
    } else if (g.state != UIGestureRecognizerStateChanged) {
        [self stopHolding];
    }
}

- (void)repeatButton:(NSTimer *)timer {
    [(UIButton *)timer.userInfo sendActionsForControlEvents:UIControlEventTouchUpInside];
}

- (void)stopHolding {
    [self.holdTimer invalidate];
    self.holdTimer = nil;
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self stopHolding];
}

- (UITableViewCell *)cellWithViews:(NSArray<UIView *> *)views label:(UILabel *)label {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    AFStyleCell(cell);
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    label.textColor = AFInk();
    label.textAlignment = NSTextAlignmentCenter;
    label.font = [UIFont systemFontOfSize:17];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:views];
    row.spacing = 8;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    for (UIView *v in views) if (v != label) [v.widthAnchor constraintEqualToConstant:52].active = YES;
    [cell.contentView addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
        [row.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:12],
        [row.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-12],
        [row.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:6],
        [row.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-6],
    ]];
    return cell;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.pages = [[UISegmentedControl alloc] initWithItems:@[L(@"Track"),L(@"Appearance"),L(@"Sync")]];
    self.pages.selectedSegmentIndex = 0;
    self.pages.tintColor = AFTint();
    [self.pages addTarget:self action:@selector(switchPage) forControlEvents:UIControlEventValueChanged];
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0,0,360,52)];
    self.pages.frame = CGRectMake(10,10,340,34);
    self.pages.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [header addSubview:self.pages];
    self.tableView.tableHeaderView = header;
    self.sizeLabel = [[UILabel alloc] init];
    self.positionLabel = [[UILabel alloc] init];
    self.delayLabel = [[UILabel alloc] init];
    self.sizeCell = [self cellWithViews:@[
        [self button:@"A−" action:@selector(sizeTapped:) tag:-10], self.sizeLabel,
        [self button:@"A+" action:@selector(sizeTapped:) tag:10]] label:self.sizeLabel];
    self.positionCell = [self cellWithViews:@[
        [self button:@"−" action:@selector(positionTapped:) tag:-1], self.positionLabel,
        [self button:@"+" action:@selector(positionTapped:) tag:1]] label:self.positionLabel];
    self.delayCell = [self cellWithViews:@[
        [self button:@"−1" action:@selector(delayTapped:) tag:-10],
        [self button:@"−0.1" action:@selector(delayTapped:) tag:-1], self.delayLabel,
        [self button:@"+0.1" action:@selector(delayTapped:) tag:1],
        [self button:@"+1" action:@selector(delayTapped:) tag:10]] label:self.delayLabel];
    [self showValues];
}

- (void)showValues {
    self.sizeLabel.text = [NSString stringWithFormat:@"%ld%%", (long)self.size];
    self.positionLabel.text = [NSString stringWithFormat:@"%ld%%", (long)self.position];
    self.delayLabel.text = [NSString stringWithFormat:@"%@%@ s", self.delay > 0 ? @"+" : @"", TFNumber(self.delay / 10.0,1)];
}

- (void)sizeTapped:(UIButton *)b {
    self.size = MAX(kMinSize, MIN(kMaxSize, self.size + b.tag));
    [self showValues];
    [self.delegate subtitlePanelDidChange:self];
}

- (void)positionTapped:(UIButton *)b {
    self.position = MAX(0, MIN(kMaxPosition, self.position + b.tag));
    [self showValues];
    [self.delegate subtitlePanelDidChange:self];
}

- (void)delayTapped:(UIButton *)b {
    self.delay = MAX(-kMaxDelay, MIN(kMaxDelay, self.delay + b.tag));
    [self showValues];
    [self.delegate subtitlePanelDidChange:self];
}

#pragma mark - Table

- (BOOL)previewAppearance { return self.pages.selectedSegmentIndex==1; }
- (void)switchPage {
    [self stopHolding];
    [self.tableView reloadData];
    [self.tableView layoutIfNeeded];
    CGFloat height = self.tableView.contentSize.height+10;
    self.preferredContentSize = CGSizeMake(360,MIN(600,MAX(230,height)));
    self.tableView.contentOffset = CGPointMake(0,-self.tableView.contentInset.top);
}
- (NSInteger)sectionID:(NSInteger)section {
    // Map the visible page to the original track, layout and timing controls.
    static const NSInteger sections[][3] = {{0,4,6},{1,2,5},{3,3,3}};
    return sections[MAX(0,MIN(2,self.pages.selectedSegmentIndex))][MAX(0,MIN(2,section))];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return self.pages.selectedSegmentIndex==2 ? 1 : 3; }

- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {
    s = [self sectionID:s];
    if (s == 0) return self.tracks.count + 1;
    if (s==4) return 3;
    if (s==5) return 5;
    if (s==6) return self.external ? 2 : 1;
    return s == 3 ? 2 : 1;
}

- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s {
    s = [self sectionID:s];
    return @[L(@"Subtitles"), L(@"Size"), L(@"Position"), L(@"Delay"), L(@"Automatic selection"), L(@"Appearance"), L(@"External subtitles")][s];
}

- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    s = [self sectionID:s];
    if (s == 0 && self.tracks.count == 0) return L(@"No selectable tracks. Scroll down to attach an external file. Text embedded in the picture cannot be changed.");
    if (s==4) return L(@"Choose a preferred language for automatic selection. A manual track overrides it for this playback. Local settings include size and position.");
    if (s==6) return L(@"Open an SRT or VTT file in TorrentFeed or put it in Documents/Subtitles. Attach it here for this video only. Maximum 2 MiB.");
    if (s == 2) return L(@"+ moves the text up, − moves it down. 0% is the bottom of the screen.");
    if (s == 3) return L(@"+ shows text later, − earlier. Delay is saved for this video.");
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    NSInteger section = [self sectionID:p.section];
    if (section>=4) {
        UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
        AFStyleCell(c);
        c.textLabel.textColor = AFInk(); c.detailTextLabel.textColor = AFSoft();
        c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        if (section==5 && p.row==4) {
            c.textLabel.text = L(@"Reset appearance");
            c.textLabel.textColor = AFTint();
            c.accessoryType = UITableViewCellAccessoryNone;
        } else if (section==6) {
            c.textLabel.text = p.row ? L(@"Detach subtitle file") : L(@"Choose file");
            if (!p.row) c.detailTextLabel.text = self.external;
        } else if (section==4 && p.row==2) {
            c.textLabel.text = self.scopeName;
            c.accessoryType = self.local ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        } else {
            NSUInteger i = section==4 ? p.row : p.row+2;
            c.textLabel.text = @[L(@"Preferred"),L(@"Fallback"),L(@"Text color"),L(@"Background"),L(@"Outline"),L(@"Font")][i];
            c.detailTextLabel.text = L(self.prefs[@[@"primary",@"fallback",@"color",@"back",@"stroke",@"font"][i]]);
        }
        return c;
    }
    if (section == 1) return self.sizeCell;
    if (section == 2) return self.positionCell;
    if (section == 3 && p.row == 0) return self.delayCell;
    UITableViewCell *cell = [t dequeueReusableCellWithIdentifier:@"c"]
        ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"c"];
    cell.accessoryType = UITableViewCellAccessoryNone;
    AFStyleCell(cell);
    cell.tintColor = AFTint();
    if (section == 3) {
        cell.textLabel.text = L(@"Reset delay");
        cell.textLabel.textColor = AFTint();
        return cell;
    }
    NSString *track = p.row == 0 ? L(@"Off") : self.tracks[p.row - 1];
    if (p.row && [track hasPrefix:@"Subtitle "]) {
        int number = [track substringFromIndex:9].intValue;
        if ([track isEqual:[NSString stringWithFormat:@"Subtitle %d",number]]) track = [NSString stringWithFormat:L(@"Subtitle %d"),number];
    }
    cell.textLabel.text = track;
    if (p.row - 1 == self.selected) cell.accessoryType = UITableViewCellAccessoryCheckmark;
    return cell;
}

- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p {
    NSInteger section = [self sectionID:p.section];
    [t deselectRowAtIndexPath:p animated:YES];
    if (section>=4) {
        if (section==5 && p.row==4) { self.option(@"reset",nil); return; }
        if (section==4 && p.row==2) { self.option(@"scope",nil); return; }
        if (section==6 && p.row) { self.option(@"detach",nil); return; }
        NSString *key;
        NSArray *choices;
        if (section==6) {
            key = @"file";
            NSMutableArray *files = [NSMutableArray array];
            NSString *folder = TFSubtitleFolder();
            // File sharing clients generally transfer to the Documents root.
            NSFileManager *fm = NSFileManager.defaultManager;
            NSString *root = folder.stringByDeletingLastPathComponent;
            for (NSString *name in [fm contentsOfDirectoryAtPath:root error:NULL]) {
                if (![@[@"srt",@"vtt"] containsObject:name.pathExtension.lowercaseString]) continue;
                NSString *to = [folder stringByAppendingPathComponent:name];
                NSString *from = [root stringByAppendingPathComponent:name];
                NSDictionary *attrs = [fm attributesOfItemAtPath:from error:NULL];
                if ([attrs.fileType isEqual:NSFileTypeRegular] && attrs.fileSize<=2*1024*1024 && ![fm fileExistsAtPath:to])
                    [fm copyItemAtPath:from toPath:to error:NULL];
            }
            for (NSString *name in [fm contentsOfDirectoryAtPath:folder error:NULL])
                if ([@[@"srt",@"vtt"] containsObject:name.pathExtension.lowercaseString]) [files addObject:name];
            if (!files.count) {
                AFAlert(self,L(@"No subtitle files"),L(@"Open an SRT or VTT file in TorrentFeed first, or copy it into Documents/Subtitles."));
                return;
            }
            choices = [files sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
        } else {
            NSInteger i = section==4 ? p.row : p.row+2;
            key = @[@"primary",@"fallback",@"color",@"back",@"stroke",@"font"][i];
            choices = @[
                [@[@"Last choice",@"Off"] arrayByAddingObjectsFromArray:TFSubtitleLanguages()],
                [@[@"None"] arrayByAddingObjectsFromArray:TFSubtitleLanguages()],
                @[@"White",@"Yellow",@"Cyan",@"Green"],
                @[@"Transparent",@"Dim black",@"Black",@"Navy"],
                @[@"None",@"Thin",@"Normal",@"Thick"],
                @[@"Regular",@"Bold",@"Italic"]][i];
        }
        UITableViewCell *cell = [t cellForRowAtIndexPath:p];
        AFSheet(self,cell,cell.textLabel.text,choices,^(NSInteger i) { self.option(key,choices[i]); });
        return;
    }
    if (section == 0) {
        self.selected = p.row - 1;
        self.option(@"track",nil); return;
    } else if (section == 3 && p.row == 1) {
        self.delay = 0;
        [self showValues];
    } else return;
    [self.delegate subtitlePanelDidChange:self];
}

@end

#pragma mark One choice

@implementation AFChoicePanel

- (instancetype)init { return [super initWithStyle:UITableViewStyleGrouped]; }

- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return (NSInteger)self.titles.count; }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s { return self.header; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s { return self.footer; }

- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    UITableViewCell *cell = [t dequeueReusableCellWithIdentifier:@"c"]
        ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"c"];
    AFStyleCell(cell);
    cell.tintColor = AFTint();
    NSString *name = self.titles[(NSUInteger)p.row];
    if ([name hasPrefix:@"Track "]) {
        int number = [name substringFromIndex:6].intValue;
        if (number>0) name = [name stringByReplacingOccurrencesOfString:[NSString stringWithFormat:@"Track %d",number] withString:[NSString stringWithFormat:L(@"Track %d"),number]];
    }
    cell.textLabel.text = name;
    cell.accessoryType = p.row == self.selected ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p {
    [t deselectRowAtIndexPath:p animated:YES];
    if (p.row == self.selected) return;
    self.selected = p.row;
    [t reloadData];
    if (self.picked) self.picked(p.row);
}

@end

#pragma mark Videos of a torrent

@implementation AFFileRow
@end

// Name over details, with a height that follows the length of the name.
@interface AFFileCell : UITableViewCell
@property (nonatomic, strong) UILabel *nameLabel, *infoLabel;
@end

@implementation AFFileCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if (!(self = [super initWithStyle:style reuseIdentifier:identifier])) return nil;
    _nameLabel = [[UILabel alloc] init];
    _nameLabel.font = [UIFont systemFontOfSize:17];
    _nameLabel.numberOfLines = 0; // the episode number is often near the end of a long name
    _infoLabel = [[UILabel alloc] init];
    _infoLabel.font = [UIFont systemFontOfSize:14];
    _infoLabel.numberOfLines = 0;
    UIView *v = self.contentView;
    for (UILabel *l in @[_nameLabel, _infoLabel]) {
        l.translatesAutoresizingMaskIntoConstraints = NO;
        [v addSubview:l];
        [l.leadingAnchor constraintEqualToAnchor:v.leadingAnchor constant:16].active = YES;
        [l.trailingAnchor constraintEqualToAnchor:v.trailingAnchor constant:-12].active = YES;
    }
    [_nameLabel.topAnchor constraintEqualToAnchor:v.topAnchor constant:11].active = YES;
    [_infoLabel.topAnchor constraintEqualToAnchor:_nameLabel.bottomAnchor constant:4].active = YES;
    [_infoLabel.bottomAnchor constraintEqualToAnchor:v.bottomAnchor constant:-11].active = YES;
    return self;
}
@end

@implementation AFFilePicker

- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStylePlain])) _current = -1;
    return self;
}

- (void)refreshFiles {
    if (!_torrentHash) return;
    AFHistory *h = [AFHistory shared];
    NSArray *files = [h filesFor:_torrentHash];
    AFWatch *watch = [h progressFor:_torrentHash];
    NSMutableArray *rows = [NSMutableArray array];
    NSInteger target = [h continueFile:_torrentHash];
    NSString *next = nil;
    for (NSDictionary *file in files) {
        AFFileRow *row = [AFFileRow new];
        row.index = [file[@"index"] intValue]; row.playable = YES;
        row.name = file[@"name"];
        if (row.index == target) next = row.name;
        NSString *status = [watch spotText:row.index] ?: L(@"Unwatched");
        double length = [watch lengthOf:row.index];
        if (length > 0 && [watch resumeAt:row.index] > 0)
            status = [NSString stringWithFormat:L(@"In progress · %ld%% · %@"),(long)(100 * [watch resumeAt:row.index]/length),status];
        row.detail = [NSString stringWithFormat:@"%@  ·  %@",status,file[@"detail"]];
        [rows addObject:row];
    }
    self.rows = rows;
    self.title = [NSString stringWithFormat:L(@"%@ of %@ watched"),@([h watchedCount:_torrentHash]),@(files.count)];
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.frame = CGRectMake(0,0,self.tableView.bounds.size.width,60);
    button.contentEdgeInsets = UIEdgeInsetsMake(0,16,0,16);
    button.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    button.titleLabel.font = [UIFont boldSystemFontOfSize:17];
    [button setTitle:next ? [[L(@"Continue watching  ·") stringByAppendingString:@"  "] stringByAppendingString:next] : L(@"All videos watched") forState:UIControlStateNormal];
    button.enabled = next != nil;
    [button addTarget:self action:@selector(continueTapped) forControlEvents:UIControlEventTouchUpInside];
    NSInteger following = target < 0 || [watch resumeAt:target] <= 0 ? -1 : [h nextFile:_torrentHash after:target];
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0,0,self.tableView.bounds.size.width,following < 0 ? 60 : 106)];
    button.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [header addSubview:button];
    if (following >= 0) {
        UIButton *skip = [UIButton buttonWithType:UIButtonTypeSystem];
        skip.frame = CGRectMake(16,56,header.bounds.size.width-32,44);
        skip.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        skip.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        for (AFFileRow *row in rows) if (row.index == following)
            [skip setTitle:[[L(@"Play next episode  ·") stringByAppendingString:@"  "] stringByAppendingString:row.name] forState:UIControlStateNormal];
        skip.tag = following;
        [skip addTarget:self action:@selector(nextTapped:) forControlEvents:UIControlEventTouchUpInside];
        [header addSubview:skip];
    }
    self.tableView.tableHeaderView = header;
    [self.tableView reloadData];
}
- (void)nextTapped:(UIButton *)button {
    int index = (int)button.tag;
    void (^picked)(int) = self.picked;
    [self dismissViewControllerAnimated:YES completion:^{ if (picked) picked(index); }];
}
- (void)continueTapped {
    NSInteger target = [[AFHistory shared] continueFile:_torrentHash];
    if (target < 0) return;
    void (^picked)(int) = self.picked;
    [self dismissViewControllerAnimated:YES completion:^{ if (picked) picked((int)target); }];
}
- (void)markTapped:(UIButton *)sender {
    NSArray *files = [[AFHistory shared] filesFor:_torrentHash];
    NSDictionary *file = files[sender.tag];
    BOOL watched = [[[AFHistory shared] progressFor:_torrentHash] watched:[file[@"index"] integerValue]];
    [[AFHistory shared] markFiles:@[file] hash:_torrentHash watched:!watched];
    [self refreshFiles];
}
- (void)markAll {
    UIAlertController *menu = [UIAlertController alertControllerWithTitle:L(@"Update all videos?") message:L(@"This resets individual resume points.") preferredStyle:UIAlertControllerStyleAlert];
    for (NSNumber *choice in @[@(YES),@(NO)]) {
        [menu addAction:[UIAlertAction actionWithTitle:choice.boolValue ? L(@"Mark all watched") : L(@"Mark all unwatched") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            AFHistory *h = [AFHistory shared];
            [h markFiles:[h filesFor:self.torrentHash] hash:self.torrentHash watched:choice.boolValue];
            [self refreshFiles];
        }]];
    }
    [menu addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    AFPresent(self,menu);
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = L(@"Choose a video");
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 72;
    self.tableView.tableFooterView = [[UIView alloc] init];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(cancelTapped)];
    if (_torrentHash) {
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:L(@"Mark all") style:UIBarButtonItemStylePlain target:self action:@selector(markAll)];
        [self refreshFiles];
    }
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    for (NSUInteger i = 0; i < self.rows.count; i++) {
        if (self.rows[i].index != self.current) continue;
        [self.tableView scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:(NSInteger)i inSection:0]
            atScrollPosition:UITableViewScrollPositionNone animated:YES];
    }
}

- (void)cancelTapped { [self dismissViewControllerAnimated:YES completion:nil]; }

- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return (NSInteger)self.rows.count; }

- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    AFFileCell *cell = [t dequeueReusableCellWithIdentifier:@"file"]
        ?: [[AFFileCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"file"];
    AFFileRow *r = self.rows[(NSUInteger)p.row];
    AFStyleCell(cell);
    cell.tintColor = AFTint();
    cell.nameLabel.text = r.name;
    cell.infoLabel.text = r.detail;
    cell.nameLabel.textColor = r.playable ? AFInk() : AFSoft();
    cell.infoLabel.textColor = AFSoft();
    cell.contentView.alpha = r.playable ? 1 : 0.5;
    cell.selectionStyle = r.playable ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    if (_torrentHash) {
        BOOL watched = [[[AFHistory shared] progressFor:_torrentHash] watched:r.index];
        UIButton *toggle = [UIButton buttonWithType:UIButtonTypeSystem];
        [toggle setTitle:watched ? L(@"Mark unwatched") : L(@"Mark watched") forState:UIControlStateNormal];
        [toggle sizeToFit]; toggle.tag = p.row;
        [toggle addTarget:self action:@selector(markTapped:) forControlEvents:UIControlEventTouchUpInside];
        cell.accessoryView = toggle;
        cell.infoLabel.textColor = watched ? AFGreen() : AFSoft();
        return cell;
    }
    cell.accessoryType = r.index == self.current ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (NSIndexPath *)tableView:(UITableView *)t willSelectRowAtIndexPath:(NSIndexPath *)p {
    return self.rows[(NSUInteger)p.row].playable ? p : nil;
}

- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p {
    int index = self.rows[(NSUInteger)p.row].index;
    void (^picked)(int) = self.picked;
    [self dismissViewControllerAnimated:YES completion:^{ if (picked) picked(index); }];
}

@end
