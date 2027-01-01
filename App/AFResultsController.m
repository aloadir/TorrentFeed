#import "AFHistory.h"
#import "TFProvider.h"
#import "AFUI.h"

@implementation AFResultsController {
    AFSeries *_s; NSArray *_shown; NSMutableSet *_new; UISegmentedControl *_sort; UILabel *_status; BOOL _showHidden, _busy; NSInteger _hidden, _total; BOOL _full;
    UIBarButtonItem *_filterButton;
    UISegmentedControl *_mode;
    NSArray *_groups, *_rows;
    NSMutableSet *_collapsed, *_expanded;
    TFEpisodePlan *_plan, *_feed;
}
- (instancetype)initWithSeries:(AFSeries *)s {
    if ((self = [super initWithStyle:UITableViewStylePlain])) { _s = s; _new = [NSMutableSet set]; self.hidesBottomBarWhenPushed = NO; }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    [self.tableView registerClass:[AFItemCell class] forCellReuseIdentifier:@"i"];
    NSMutableArray *orders = [NSMutableArray array];
    for (NSInteger i = 0; i < AFOrderCount; i++) [orders addObject:AFOrderName(i)];
    _sort = [[UISegmentedControl alloc] initWithItems:orders];              // same choice as in the filter panel
    [_sort addTarget:self action:@selector(sorted) forControlEvents:UIControlEventValueChanged];
    UIView *h = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 108)];
    _collapsed = [NSMutableSet set]; _expanded = [NSMutableSet set];
    _mode = [[UISegmentedControl alloc] initWithItems:@[L(@"Releases"), L(@"Episodes")]];
    _mode.selectedSegmentIndex = ![[NSUserDefaults standardUserDefaults] boolForKey:@"followingFlat"];
    _mode.frame = CGRectMake(16, 12, h.bounds.size.width-32, 36);
    _mode.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [_mode addTarget:self action:@selector(changeMode) forControlEvents:UIControlEventValueChanged];
    [h addSubview:_mode];
    _sort.frame = CGRectMake(16, 60, h.bounds.size.width - 32, 36); _sort.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [h addSubview:_sort];
    self.tableView.tableHeaderView = h;
    _status = [UILabel new]; _status.numberOfLines = 0; _status.textAlignment = NSTextAlignmentCenter;
    _status.textColor = AFSoft(); _status.font = [UIFont systemFontOfSize:18];
    self.tableView.backgroundView = _status;
    _filterButton = [[UIBarButtonItem alloc] initWithTitle:L(@"Filter") style:UIBarButtonItemStylePlain target:self action:@selector(openFilter)];
    self.navigationItem.rightBarButtonItems = @[ [[UIBarButtonItem alloc] initWithTitle:L(@"Edit search") style:UIBarButtonItemStylePlain target:self action:@selector(edit)], _filterButton ];
    self.refreshControl = [UIRefreshControl new];
    [self.refreshControl addTarget:self action:@selector(refresh) forControlEvents:UIControlEventValueChanged];
    if (!_s.lastChecked || fabs([_s.lastChecked timeIntervalSinceNow]) > 5 * 60) [self refresh];
}
- (void)viewWillAppear:(BOOL)a { [super viewWillAppear:a]; self.title = _s.name; [self reload]; }
- (void)viewWillDisappear:(BOOL)a {
    [super viewWillDisappear:a];
    if (self.isMovingFromParentViewController && _s.newCount) [[AFStore shared] markSeen:_s items:[[AFStore shared] itemsFor:_s]];
}
- (void)openFilter {
    __weak AFResultsController *me = self;
    AFShowPanel(self, [[AFItemFilterController alloc] initWithName:@"series" changed:^{ [me reload]; }], _filterButton);
}
- (void)sorted {
    [AFItemFilterController filterNamed:@"series"].order = _sort.selectedSegmentIndex;
    [[NSUserDefaults standardUserDefaults] setInteger:_sort.selectedSegmentIndex forKey:@"seriesOrder"];
    [self reload];
}
- (void)edit { [self.navigationController pushViewController:[[AFBuilderController alloc] initWithSeries:_s] animated:YES]; }
- (void)refresh {
    _busy = YES;
    [[AFStore shared] refresh:_s completion:^(NSArray *items, NSError *error) {
        self->_busy = NO;
        [self.refreshControl endRefreshing];
        [self reload];
        if (error && self->_shown.count && self.view.window) AFToast(AFExplain(error));
    }];
}
- (void)reload {
    NSArray *all = [[AFStore shared] itemsFor:_s], *vis = _showHidden ? all : [_s visible:all];
    _hidden = all.count - [_s visible:all].count;
    [_new removeAllObjects];
    if (_s.newCount) for (AFItem *i in AFNewItems(all, _s.seen, _s.baseline)) [_new addObject:i.infoHash];
    AFItemFilter *f = [AFItemFilterController filterNamed:@"series"];
    _sort.selectedSegmentIndex = f.order;
    _filterButton.title = AFFilterTitle([f count]);
    _total = vis.count; _full = _s.sourceIDs.count == 1 && [_s.sourceIDs containsObject:@"nyaa"] && all.count >= 75;
    vis = AFFilterItems(vis, f, [NSDate date]);
    _shown = vis;
    _groups = nil; _plan = nil; _feed = nil;
    if (_mode.selectedSegmentIndex) {
        _groups = TFReleaseGroups(vis,[[NSUserDefaults standardUserDefaults] stringForKey:@"groupLanguage"]);
        _plan = [[TFEpisodePlan alloc] initWithGroups:_groups history:[AFHistory shared]];
        _feed = vis.count == all.count ? _plan : [[TFEpisodePlan alloc] initWithGroups:TFReleaseGroups(all,nil) history:nil];
    }
    _status.hidden = vis.count > 0;
    _status.text = ![TFProviderManager shared].sources.enabledIDs.count ? L(@"Enable a source in Settings to refresh.") : _busy ? L(@"Checking sources…") : _total ? L(@"Your filters hide every result. Change them in Filter.") : _s.lastError ? _s.lastError : _hidden ? L(@"Every result is in a format you chose to hide.")
        : L(@"No results yet. Pull down to check again, or tap Edit search.");
    [self rebuildRows];
    [self footer];
}
- (void)footer {
    if (!_hidden) { self.tableView.tableFooterView = [UIView new]; return; }
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = CGRectMake(0, 0, self.view.bounds.size.width, 60); b.titleLabel.font = [UIFont systemFontOfSize:16];
    [b setTitle:_showHidden ? L(@"Hide HEVC, 10-bit, AV1 and 4K again") : [NSString stringWithFormat:L(@"%ld hidden (HEVC, 10-bit, AV1 or 4K). Show them"), (long)_hidden] forState:UIControlStateNormal];
    [b setTitleColor:AFTint() forState:UIControlStateNormal];
    [b addTarget:self action:@selector(toggleHidden) forControlEvents:UIControlEventTouchUpInside];
    self.tableView.tableFooterView = b;
}
- (void)toggleHidden { _showHidden = !_showHidden; [self reload]; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return _rows.count; }
- (CGFloat)tableView:(UITableView *)t heightForHeaderInSection:(NSInteger)s { return _total ? 34 : 0; }
- (UIView *)tableView:(UITableView *)t viewForHeaderInSection:(NSInteger)s {
    return _total ? AFCountHeader(TFLocalizedCount(_total, _shown.count, _full), t.bounds.size.width) : nil;
}
- (void)changeMode {
    [[NSUserDefaults standardUserDefaults] setBool:!_mode.selectedSegmentIndex forKey:@"followingFlat"];
    [self reload];
    self.tableView.contentOffset = CGPointMake(0,-self.tableView.contentInset.top);
}
- (void)rebuildRows {
    NSMutableArray *rows = [NSMutableArray array];
    if (_plan.continuing) [rows addObject:@{@"action":L(@"Continue watching"), @"episode":_plan.continuing}];
    if (_plan.nextEpisode && _plan.nextEpisode != _plan.continuing)
        [rows addObject:@{@"action":L(@"Next episode"), @"episode":_plan.nextEpisode}];
    NSString *previous = nil;
    for (TFReleaseGroup *g in _groups) {
        if (g.episode >= 0) {
            NSString *key = [NSString stringWithFormat:@"%@/%ld",g.family,(long)g.season];
            if (![key isEqual:previous]) {
                NSString *season = g.season < 0 ? L(@"Episodes") : [NSString stringWithFormat:L(@"Season %ld"),(long)g.season];
                [rows addObject:@{@"season":key, @"title":[NSString stringWithFormat:@"%@  ·  %@",g.seriesTitle,season]}];
                previous = key;
            }
            if ([_collapsed containsObject:key]) continue;
        }
        [rows addObject:g];
        if ([_expanded containsObject:g.key]) [rows addObjectsFromArray:g.releases];
    }
    _rows = _groups ? rows : _shown;
    [self.tableView reloadData];
}
- (void)mark:(UIButton *)button {
    if ((NSUInteger)button.tag >= _rows.count) return;
    TFReleaseGroup *g = _rows[button.tag];
    if (![g isKindOfClass:[TFReleaseGroup class]] || g.episode < 0) return;
    [[AFHistory shared] markEpisode:g.key watched:![[_plan state:g] isEqual:@"Watched"]];
    [self reload];
}
- (CGFloat)tableView:(UITableView *)t heightForRowAtIndexPath:(NSIndexPath *)p {
    id row = _rows[p.row];
    return [row isKindOfClass:[AFItem class]] ? [AFItemCell heightFor:row width:t.bounds.size.width] + (_groups ? 22 : 0) : 70;
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    id row = _rows[p.row];
    if (![row isKindOfClass:[AFItem class]]) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        AFStyleCell(cell);
        cell.textLabel.font = [UIFont boldSystemFontOfSize:17];
        cell.detailTextLabel.textColor = AFTint();
        cell.detailTextLabel.numberOfLines = 2;
        if ([row isKindOfClass:[NSDictionary class]]) {
            NSDictionary *d = row;
            cell.backgroundColor = AFHead();
            if (d[@"season"]) {
                cell.textLabel.text = [NSString stringWithFormat:@"%@  %@",[_collapsed containsObject:d[@"season"]] ? @"▸" : @"▾",d[@"title"]];
            } else {
                TFReleaseGroup *g = d[@"episode"];
                AFWatch *w = [_plan resumeFor:g];
                cell.textLabel.text = d[@"action"];
                cell.detailTextLabel.text = w ? [NSString stringWithFormat:@"%@  ·  %@",g.label,AFClock([w resumeAt:w.file])] : g.label;
                cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            }
            return cell;
        }
        TFReleaseGroup *g = row;
        cell.textLabel.text = [NSString stringWithFormat:@"%@  %@",[_expanded containsObject:g.key] ? @"▾" : @"▸",g.label];
        NSMutableArray *parts = [NSMutableArray array];
        for (AFItem *i in g.releases) if ([_new containsObject:i.infoHash]) { [parts addObject:@"NEW"]; break; }
        if (g.episode >= 0) {
            NSString *state = [_plan state:g];
            [parts addObject:L(state)];
            AFWatch *w = [_plan resumeFor:g];
            if (w) [parts addObject:AFClock([w resumeAt:w.file])];
            NSString *gap = [_feed gapBefore:g];
            if (gap) [parts addObject:[[L(@"Missing from feed") stringByAppendingString:@" "] stringByAppendingString:gap]];
            UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
            [button setTitle:[state isEqual:@"Watched"] ? L(@"Mark unwatched") : L(@"Mark watched") forState:UIControlStateNormal];
            [button sizeToFit]; button.tag = p.row;
            [button addTarget:self action:@selector(mark:) forControlEvents:UIControlEventTouchUpInside];
            cell.accessoryView = button;
        }
        [parts addObject:[NSString stringWithFormat:@"%@ %@",@(g.releases.count),g.releases.count == 1 ? @"release" : @"releases"]];
        cell.detailTextLabel.text = [parts componentsJoinedByString:@"  ·  "];
        return cell;
    }
    AFItemCell *c = [t dequeueReusableCellWithIdentifier:@"i" forIndexPath:p];
    AFItem *i = row;
    [c show:i isNew:[_new containsObject:i.infoHash]];
    if (_groups) [c showVersion:i preferred:p.row > 0 && [_rows[p.row-1] isKindOfClass:[TFReleaseGroup class]]];
    c.onPlay = ^{ AFPlay(i); }; c.onCopy = ^{ AFCopyMagnet(i); };
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p {
    [t deselectRowAtIndexPath:p animated:YES];
    id row = _rows[p.row];
    if (![row isKindOfClass:[AFItem class]]) {
        BOOL group = [row isKindOfClass:[TFReleaseGroup class]];
        NSDictionary *d = group ? nil : row;
        TFReleaseGroup *g = d[@"episode"];
        if (g) {
            AFWatch *w = [_plan resumeFor:g];
            AFItem *item = g.releases.firstObject;
            if (w) {
                item = [AFItem new]; item.title = w.title;
                item.originalMagnet = w.magnet; item.infoHash = w.infoHash;
            }
            AFPlay(item);
            return;
        }
        NSMutableSet *set = group ? _expanded : _collapsed;
        NSString *key = group ? [(TFReleaseGroup *)row key] : d[@"season"];
        if ([set containsObject:key]) [set removeObject:key]; else [set addObject:key];
        [self rebuildRows];
        return;
    }
    AFItem *i = row;
    NSURL *magnet = [NSURL URLWithString:[i magnet] ?: @""];
    BOOL app = magnet && [[UIApplication sharedApplication] canOpenURL:magnet];
    NSMutableArray *n = [NSMutableArray arrayWithObjects:@"Play", @"Copy magnet link", @"Add to Following", nil];
    if (i.torrentURL.length) [n addObject:@"Copy .torrent address"];
    if (i.pageURL.length) [n addObject:@"Open source page in Safari"];
    [n addObject:@"Follow another search from this title"];
    if (app) [n addObject:@"Open magnet in another app"];
    AFSheet(self, [t cellForRowAtIndexPath:p], i.title, n, ^(NSInteger k) {
        NSString *action = n[k];
        if (k == 0) AFPlay(i);
        else if (k == 1) AFCopyMagnet(i);
        else if ([action isEqual:@"Add to Following"]) {
            if (!i.infoHash.length || !i.magnet.length) { AFToast(L(@"No magnet available")); return; }
            AFToast([[AFStore shared] saveTorrent:i] ? L(@"Torrent added to Following") : L(@"Torrent already in Following"));
        }
        else if ([action isEqual:@"Copy .torrent address"]) { [UIPasteboard generalPasteboard].string = i.torrentURL; AFToast(L(@"Address copied")); }
        else if ([action isEqual:@"Open source page in Safari"]) {
            NSURL *u = [NSURL URLWithString:i.pageURL];
            if ([u.scheme.lowercaseString isEqual:@"https"]) [[UIApplication sharedApplication] openURL:u];
        }
        else if ([action isEqual:@"Follow another search from this title"]) [self.navigationController pushViewController:[[AFBuilderController alloc] initWithTitle:i.title query:nil category:self->_s.category filter:self->_s.filter sourceIDs:self->_s.sourceIDs] animated:YES];
        else [[UIApplication sharedApplication] openURL:magnet];
    });
}
- (void)viewWillTransitionToSize:(CGSize)s withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)c {
    [super viewWillTransitionToSize:s withTransitionCoordinator:c];
    [c animateAlongsideTransition:nil completion:^(id x) { [self reload]; }];
}
@end
