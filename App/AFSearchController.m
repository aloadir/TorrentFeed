#import "TFProvider.h"
#import "AFUI.h"

static NSString *const RecentKey = @"TFRecentSearches";

@interface AFSearchController () <UISearchBarDelegate>
@end
@implementation AFSearchController {
    UISegmentedControl *_mode;
    UIButton *_language;
    NSString *_preferred;
    NSMutableSet *_expanded;
    NSArray *_groups, *_rows, *_suggestions;
    UISearchBar *_bar; UILabel *_status; NSArray *_items, *_all; TFSearchCoordinator *_task; NSInteger _run;
    NSString *_failed, *_progress; BOOL _usesAll; NSArray *_ids; NSString *_category, *_searched, *_resultTitle; UIBarButtonItem *_follow, *_filterButton;
}
- (void)dealloc { [_task cancel]; }
- (instancetype)init { if ((self = [super initWithStyle:UITableViewStylePlain])) { self.title = L(@"Search"); _category = TFSearchCategory(); } return self; }
- (void)viewDidLoad {
    [super viewDidLoad];
    _bar = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 52)];
    _bar.placeholder = L(@"Search movies and series"); _bar.delegate = self; _bar.autocorrectionType = UITextAutocorrectionTypeNo;
    _bar.autocapitalizationType = UITextAutocapitalizationTypeNone; _bar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    AFStyleSearchBar(_bar);
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0,0,self.view.bounds.size.width,98)];
    header.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    header.backgroundColor = AFBar();
    [header addSubview:_bar];
    NSUserDefaults *prefs = [NSUserDefaults standardUserDefaults];
    _expanded = [NSMutableSet set];
    _mode = [[UISegmentedControl alloc] initWithItems:@[L(@"Flat list"),L(@"Grouped")]];
    _mode.selectedSegmentIndex = [prefs boolForKey:@"groupSearchResults"] ? 1 : 0;
    _mode.frame = CGRectMake(16,56,235,32);
    _mode.tintColor = AFTint();
    [_mode addTarget:self action:@selector(switchMode) forControlEvents:UIControlEventValueChanged];
    [header addSubview:_mode];
    _language = [UIButton buttonWithType:UIButtonTypeSystem];
    _language.frame = CGRectMake(264,50,header.bounds.size.width-280,44);
    _language.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    _language.contentHorizontalAlignment = UIControlContentHorizontalAlignmentRight;
    _language.tintColor = AFTint();
    [_language addTarget:self action:@selector(chooseLanguage) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:_language];
    _preferred = [prefs stringForKey:@"groupLanguage"];
    if (!_preferred.length || ![TFLanguageChoices() containsObject:_preferred]) _preferred = nil;
    [self updateLanguage];
    self.tableView.tableHeaderView = header;
    self.tableView.tableFooterView = [UIView new];
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self.tableView registerClass:[AFItemCell class] forCellReuseIdentifier:@"i"];
    _status = [UILabel new]; _status.numberOfLines = 0; _status.textAlignment = NSTextAlignmentCenter;
    _status.textColor = AFSoft(); _status.font = [UIFont systemFontOfSize:18];
    self.tableView.backgroundView = _status;
    _follow = [[UIBarButtonItem alloc] initWithTitle:L(@"Follow this search") style:UIBarButtonItemStylePlain target:self action:@selector(followSearch)];
    _follow.enabled = NO;
    _filterButton = [[UIBarButtonItem alloc] initWithTitle:L(@"Filter") style:UIBarButtonItemStylePlain target:self action:@selector(openFilter)];
    self.navigationItem.rightBarButtonItems = @[ _follow, _filterButton ];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:L(@"Sources") style:UIBarButtonItemStylePlain target:self action:@selector(pickSources)];
    [self updateSources];
    [self apply];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self updateSources];
}
- (void)updateLanguage {
    _language.hidden = !_mode.selectedSegmentIndex;
    [_language setTitle:[NSString stringWithFormat:L(@"Prefer language · %@ ▾"), L(_preferred) ?: L(@"Any")] forState:UIControlStateNormal];
}
- (void)buildRows {
    if (!_mode.selectedSegmentIndex) { _rows = _items; return; }
    NSMutableArray *list = [NSMutableArray array];
    for (TFReleaseGroup *group in _groups) {
        [list addObject:group];
        if ([_expanded containsObject:group.key]) [list addObjectsFromArray:group.releases];
    }
    _rows = list;
}
- (void)regroup {
    _groups = _mode.selectedSegmentIndex ? TFReleaseGroups(_items,_preferred) : nil;
    [self buildRows];
}
- (void)switchMode {
    [_bar resignFirstResponder];
    [[NSUserDefaults standardUserDefaults] setBool:_mode.selectedSegmentIndex == 1 forKey:@"groupSearchResults"];
    [self updateLanguage];
    [self regroup];
    [self.tableView reloadData];
    [self.tableView setContentOffset:CGPointMake(0,-self.tableView.contentInset.top) animated:NO];
}
- (void)chooseLanguage {
    [_bar resignFirstResponder];
    NSArray *languages = TFLanguageChoices();
    AFSheet(self,_language,L(@"Prefer in each group"),[@[L(@"Any")] arrayByAddingObjectsFromArray:languages],^(NSInteger i) {
        self->_preferred = i ? languages[i-1] : nil;
        [[NSUserDefaults standardUserDefaults] setObject:self->_preferred ?: @"" forKey:@"groupLanguage"];
        [self updateLanguage];
        [self applyKeepingPosition:YES];
    });
}
- (NSString *)rowKey:(id)row {
    return [row isKindOfClass:[TFReleaseGroup class]] ? [(TFReleaseGroup *)row key] : [(AFItem *)row infoHash];
}
- (void)resetRows {
    _items = nil; _rows = nil; _groups = nil;
    [_expanded removeAllObjects];
}
- (void)pickSources {
    [_bar resignFirstResponder];
    __weak AFSearchController *me = self;
    AFShowPanel(self, [[TFSourcesController alloc] initWithApplied:^{ [me updateSources]; }], self.navigationItem.leftBarButtonItem);
}
- (void)updateSources {
    TFProviderManager *manager = [TFProviderManager shared];
    NSArray *ids = manager.sources.selectedIDs;
    NSString *label = manager.sources.usesAll && ids.count ? nil :
        ids.count == 1 ? [manager providerWithID:ids.firstObject].name :
        [NSString stringWithFormat:@"%lu", (unsigned long)ids.count];
    self.navigationItem.leftBarButtonItem.title = label ? [NSString stringWithFormat:L(@"Sources (%@)"), label] : L(@"Sources (All)");
    if ([_ids isEqualToArray:ids] && _usesAll == manager.sources.usesAll) return;
    _usesAll = manager.sources.usesAll;
    _ids = ids;
    if (!_ids.count) {
        [_task cancel]; ++_run; _progress = nil; _failed = nil;
        _all = nil; [self resetRows]; _follow.enabled = NO;
        [self.tableView reloadData];
        [self status:manager.sources.enabledIDs.count ? L(@"Choose a source in Sources.") : L(@"No sources enabled. Turn on a source in Settings.")];
    } else if (_searched) [self search:_searched];
    else [self status:L(@"Search for a title. Tap Play to watch, tap a title for options, or hold it to copy its magnet link.")];
}
- (void)openFilter {
    [_bar resignFirstResponder];
    __weak AFSearchController *me = self;
    AFShowPanel(self, [[AFItemFilterController alloc] initWithName:@"search" changed:^{ [me apply]; }], _filterButton);
}
// Only category changes require a new request.
- (void)apply { [self applyKeepingPosition:NO]; }
- (void)applyKeepingPosition:(BOOL)keep {
    AFItemFilter *f = [AFItemFilterController filterNamed:@"search"];
    NSString *category = TFSearchCategory();
    _filterButton.title = AFFilterTitle([f count] + ![category isEqualToString:@"0_0"]);
    if (![_category isEqualToString:category]) {
        _category = category;
        if (_searched && _ids.count) { [self search:_searched]; return; }
    }
    if (!_all.count) return;                    // nothing found yet: the message on screen stays
    UITableView *table = self.tableView;
    NSIndexPath *first = keep && !_suggestions ? table.indexPathsForVisibleRows.firstObject : nil;
    NSString *anchor = nil;
    CGFloat delta = 0;
    if (first && (NSUInteger)first.row < _rows.count && table.contentOffset.y > 98) {
        anchor = [self rowKey:_rows[first.row]];
        delta = table.contentOffset.y - [table rectForRowAtIndexPath:first].origin.y;
    }
    _items = AFFilterItems(_all, f, [NSDate date]);
    [self regroup];
    [self status:_items.count ? nil : L(@"Your filters hide every result. Change them in Filter.")];
    [self.tableView reloadData];
    if (_suggestions) return;
    if (keep) {
        if (anchor.length) {
            for (NSUInteger n = 0; n < _rows.count; n++) {
                if (![anchor isEqual:[self rowKey:_rows[n]]]) continue;
                [table layoutIfNeeded];
                CGFloat y = [table rectForRowAtIndexPath:[NSIndexPath indexPathForRow:n inSection:0]].origin.y + delta;
                CGFloat end = table.contentSize.height - table.bounds.size.height + table.contentInset.bottom;
                table.contentOffset = CGPointMake(0, MAX(-table.contentInset.top, MIN(y, end)));
                break;
            }
        }
        return;
    }
    [self.tableView setContentOffset:CGPointMake(0, -self.tableView.contentInset.top) animated:NO];
}
- (void)status:(NSString *)s { _status.text = s; _status.hidden = _suggestions || !s; }
- (void)followSearch {
    [self.navigationController pushViewController:[[AFBuilderController alloc] initWithTitle:_resultTitle query:_searched category:_category filter:@"0" sourceIDs:_ids] animated:YES];
}
- (void)suggest:(NSString *)text {
    _suggestions = TFRecentMatches([NSUserDefaults.standardUserDefaults arrayForKey:RecentKey],text);
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeNone;
    _status.hidden = YES;
    [self.tableView reloadData];
}
- (void)searchBarTextDidBeginEditing:(UISearchBar *)b {
    [b setShowsCancelButton:YES animated:YES];
    [self suggest:b.text];
}
- (void)searchBar:(UISearchBar *)b textDidChange:(NSString *)text {
    if (_suggestions) [self suggest:text];
}
- (void)searchBarCancelButtonClicked:(UISearchBar *)b {
    b.text = _searched ?: @"";
    [b resignFirstResponder];
}
- (void)searchBarTextDidEndEditing:(UISearchBar *)b {
    [b setShowsCancelButton:NO animated:YES];
    _suggestions = nil;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    _status.hidden = !_status.text.length;
    [self.tableView reloadData];
}
- (void)forget:(UIButton *)button {
    NSIndexPath *path = [self.tableView indexPathForRowAtPoint:[button convertPoint:CGPointZero toView:self.tableView]];
    if (!path || (NSUInteger)path.row>=_suggestions.count) return;
    NSString *query = _suggestions[path.row];
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    NSMutableArray *saved = [[prefs arrayForKey:RecentKey] mutableCopy];
    if (!query || !saved) return;
    [saved removeObject:query];
    [prefs setObject:saved forKey:RecentKey];
    [self suggest:_bar.text];
}
- (void)clearRecent {
    [_bar resignFirstResponder];
    UIAlertController *menu = [UIAlertController alertControllerWithTitle:L(@"Clear recent searches?") message:L(@"Following and playback history will be kept.") preferredStyle:UIAlertControllerStyleAlert];
    [menu addAction:[UIAlertAction actionWithTitle:L(@"Clear all") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [NSUserDefaults.standardUserDefaults removeObjectForKey:RecentKey];
        [self->_bar becomeFirstResponder];
    }]];
    [menu addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
        [self->_bar becomeFirstResponder];
    }]];
    [self presentViewController:menu animated:YES completion:nil];
}
- (void)submit:(NSString *)query {
    [_bar resignFirstResponder];
    if (!query.length) return;
    _bar.text = query;
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    if (_ids.count) [prefs setObject:TFRecordQuery([prefs arrayForKey:RecentKey],query) forKey:RecentKey];
    [self search:query];
}
- (void)searchBarSearchButtonClicked:(UISearchBar *)b {
    [self submit:TFCleanQuery(b.text)];
}
- (void)search:(NSString *)q {
    if (![_resultTitle isEqual:q]) _resultTitle = nil;
    if (!_ids.count) { _searched = q; return; }
    [_task cancel];
    NSInteger run = ++_run;
    _searched = q; [self resetRows]; _all = nil; _follow.enabled = YES;
    _failed = nil;
    _progress = [NSString stringWithFormat:L(@"0/%@ sources"), @(_ids.count)];
    [self.tableView reloadData]; [self status:L(@"Searching…")];
    NSDictionary *options = @{@"nyaa": @{@"category":_category, @"filter":@"0"}};
    __weak AFSearchController *owner = self;
    TFSearchCompletion display = ^(NSArray *items, NSError *error, NSDictionary *responses) {
        AFSearchController *self = owner;
        if (!self || run != self->_run) return;
        NSMutableArray *failed = [NSMutableArray array];
        for (id<TFProvider> provider in [TFProviderManager shared].providers) {
            TFResponse *result = responses[provider.identifier];
            if (result.error) [failed addObject:provider.name];
        }
        self->_failed = failed.count ? [[L(@"Unavailable:") stringByAppendingString:@" "] stringByAppendingString:[failed componentsJoinedByString:@", "]] : nil;
        BOOL keep = self->_items.count > 0;
        self->_all = items;
        BOOL pending = !error && responses.count < self->_ids.count;
        self->_progress = !error && self->_ids.count > 1 ?
            [NSString stringWithFormat:L(@"%@/%@ sources"), @(responses.count), @(self->_ids.count)] : nil;
        NSString *message = error ? AFExplain(error) : L(@"Nothing found. Try fewer words, another spelling or another category.");
        if (pending) message = L(@"Searching…");
        if (self->_failed) message = [NSString stringWithFormat:@"%@\n%@", self->_failed, message];
        [self status:items.count ? nil : message];
        if (items.count) [self applyKeepingPosition:keep];
        else [self.tableView reloadData];
    };
    _task = [[TFProviderManager shared] search:q sourceIDs:_ids options:options progress:display completion:display];
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return _suggestions ? _suggestions.count : _rows.count; }
- (CGFloat)tableView:(UITableView *)t heightForHeaderInSection:(NSInteger)s { if (_suggestions) return 44; return (_all.count || _progress) ? 34 : 0; }
- (UIView *)tableView:(UITableView *)t viewForHeaderInSection:(NSInteger)s {
    if (_suggestions) {
        BOOL saved = [NSUserDefaults.standardUserDefaults arrayForKey:RecentKey].count>0;
        UIView *header = AFCountHeader(_suggestions.count ? L(@"Recent searches") : (saved ? L(@"No matching searches") : L(@"No recent searches")),t.bounds.size.width);
        UIButton *done = [UIButton buttonWithType:UIButtonTypeSystem];
        done.frame = CGRectMake(t.bounds.size.width-80,0,76,44);
        done.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
        [done setTitle:L(@"Done") forState:UIControlStateNormal];
        [done addTarget:_bar action:@selector(resignFirstResponder) forControlEvents:UIControlEventTouchUpInside];
        [header addSubview:done];
        if (saved) {
            UIButton *clear = [UIButton buttonWithType:UIButtonTypeSystem];
            clear.frame = CGRectMake(t.bounds.size.width-180,0,96,44);
            clear.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
            [clear setTitle:L(@"Clear all") forState:UIControlStateNormal];
            [clear addTarget:self action:@selector(clearRecent) forControlEvents:UIControlEventTouchUpInside];
            [header addSubview:clear];
        }
        return header;
    }
    if (!_all.count && !_progress) return nil;
    NSString *count = TFLocalizedCount(_all.count, _items.count, _ids.count == 1 && [_ids containsObject:@"nyaa"] && _all.count >= 75);
    if (_groups.count) count = [NSString stringWithFormat:@"%@ %@ · %@", @(_groups.count), _groups.count == 1 ? L(@"group") : L(@"groups"), count];
    if (_progress) count = _all.count ? [NSString stringWithFormat:@"%@ · %@", _progress, count] : _progress;
    if (_failed && _all.count) count = [NSString stringWithFormat:@"%@ · %@", count, _failed];
    return AFCountHeader(count, t.bounds.size.width);
}
- (CGFloat)tableView:(UITableView *)t heightForRowAtIndexPath:(NSIndexPath *)p {
    if (_suggestions) return 48;
    id row = _rows[p.row];
    return [row isKindOfClass:[TFReleaseGroup class]] ? 78 : [AFItemCell heightFor:row width:t.bounds.size.width] + (_mode.selectedSegmentIndex ? 22 : 0);
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    if (_suggestions) {
        UITableViewCell *cell = [t dequeueReusableCellWithIdentifier:@"recent"];
        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"recent"];
            AFStyleCell(cell);
            cell.textLabel.textColor = AFInk();
            UIButton *remove = [UIButton buttonWithType:UIButtonTypeSystem];
            remove.frame = CGRectMake(0,0,80,44);
            [remove setTitle:L(@"Remove") forState:UIControlStateNormal];
            [remove addTarget:self action:@selector(forget:) forControlEvents:UIControlEventTouchUpInside];
            cell.accessoryView = remove;
        }
        cell.textLabel.text = _suggestions[p.row];
        cell.accessoryView.accessibilityLabel = [[L(@"Remove") stringByAppendingString:@" "] stringByAppendingString:cell.textLabel.text];
        return cell;
    }
    id row = _rows[p.row];
    if ([row isKindOfClass:[TFReleaseGroup class]]) {
        TFReleaseGroup *g = row;
        UITableViewCell *cell = [t dequeueReusableCellWithIdentifier:@"group"];
        if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"group"];
        AFStyleCell(cell);
        BOOL open = [_expanded containsObject:g.key];
        cell.backgroundColor = open ? AFHead() : AFCard();
        cell.textLabel.font = [UIFont boldSystemFontOfSize:17];
        cell.textLabel.text = [NSString stringWithFormat:@"%@  %@",open ? @"▾" : @"▸",g.label];
        AFItem *best = g.releases.firstObject;
        NSMutableArray *meta = [NSMutableArray arrayWithObject:[NSString stringWithFormat:@"%@ %@",
            @(g.releases.count),g.releases.count == 1 ? @"release" : @"releases"]];
        NSString *details = TFReleaseDetails(best);
        if (details.length) [meta addObject:details];
        NSMutableArray *names = [NSMutableArray array];
        for (NSString *key in best.providersForItem) [names addObject:[[TFProviderManager shared] providerWithID:key].name ?: key];
        if (names.count) [meta addObject:[names componentsJoinedByString:@" + "]];
        [meta addObject:[NSString stringWithFormat:L(@"%ld seeders"),(long)best.seeders]];
        cell.detailTextLabel.textColor = AFTint();
        cell.detailTextLabel.text = [meta componentsJoinedByString:@"  ·  "];
        cell.detailTextLabel.adjustsFontSizeToFitWidth = YES;
        cell.detailTextLabel.minimumScaleFactor = 0.8;
        cell.accessibilityHint = open ? L(@"Collapse releases") : L(@"Show releases, preferred first");
        return cell;
    }
    AFItemCell *c = [t dequeueReusableCellWithIdentifier:@"i" forIndexPath:p];
    AFItem *i = row;
    [c show:i isNew:NO];
    if (_mode.selectedSegmentIndex) [c showVersion:i preferred:p.row > 0 && [_rows[p.row-1] isKindOfClass:[TFReleaseGroup class]]];
    c.onPlay = ^{ AFPlay(i); }; c.onCopy = ^{ AFCopyMagnet(i); };
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p {
    [t deselectRowAtIndexPath:p animated:YES];
    if (_suggestions) { [self submit:_suggestions[p.row]]; return; }
    id row = _rows[p.row];
    if ([row isKindOfClass:[TFReleaseGroup class]]) {
        TFReleaseGroup *group = row;
        if ([_expanded containsObject:group.key]) [_expanded removeObject:group.key];
        else [_expanded addObject:group.key];
        [self buildRows];
        [t reloadData];
        return;
    }
    AFItem *i = row;
    UIAlertController *menu = [UIAlertController alertControllerWithTitle:i.title message:nil preferredStyle:UIAlertControllerStyleAlert];
    [menu addAction:[UIAlertAction actionWithTitle:L(@"Add to Following") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        if (!i.infoHash.length || !i.magnet.length) { AFToast(L(@"No magnet available")); return; }
        AFToast([[AFStore shared] saveTorrent:i] ? L(@"Torrent added to Following") : L(@"Torrent already in Following"));
    }]];
    [menu addAction:[UIAlertAction actionWithTitle:L(@"Copy magnet link") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        AFCopyMagnet(i);
    }]];
    [menu addAction:[UIAlertAction actionWithTitle:L(@"New search from title") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        self->_resultTitle = i.title;
        self->_bar.text = i.title;
        self.tableView.contentOffset = CGPointMake(0,-self.tableView.contentInset.top);
        [self submit:i.title];
    }]];
    [menu addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    AFPresent(self,menu);
}
- (void)viewWillTransitionToSize:(CGSize)s withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)c {
    [super viewWillTransitionToSize:s withTransitionCoordinator:c];
    [c animateAlongsideTransition:nil completion:^(id x) { [self.tableView reloadData]; }];
}
@end
