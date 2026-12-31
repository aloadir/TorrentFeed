#import "TFProvider.h"
#import "AFUI.h"

@interface AFSearchController () <UISearchBarDelegate>
@end
@implementation AFSearchController {
    UISearchBar *_bar; UILabel *_status; NSArray *_items, *_all; TFSearchCoordinator *_task; NSInteger _run;
    NSString *_failed, *_progress; BOOL _usesAll; NSArray *_ids; NSString *_category, *_searched; UIBarButtonItem *_follow, *_filterButton;
}
- (instancetype)init { if ((self = [super initWithStyle:UITableViewStylePlain])) { self.title = @"Search"; _category = TFSearchCategory(); } return self; }
- (void)viewDidLoad {
    [super viewDidLoad];
    _bar = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 52)];
    _bar.placeholder = @"Search movies and series"; _bar.delegate = self; _bar.autocorrectionType = UITextAutocorrectionTypeNo;
    _bar.autocapitalizationType = UITextAutocapitalizationTypeNone; _bar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    AFStyleSearchBar(_bar);
    self.tableView.tableHeaderView = _bar;
    self.tableView.tableFooterView = [UIView new];
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self.tableView registerClass:[AFItemCell class] forCellReuseIdentifier:@"i"];
    _status = [UILabel new]; _status.numberOfLines = 0; _status.textAlignment = NSTextAlignmentCenter;
    _status.textColor = AFSoft(); _status.font = [UIFont systemFontOfSize:18];
    self.tableView.backgroundView = _status;
    _follow = [[UIBarButtonItem alloc] initWithTitle:@"Follow this search" style:UIBarButtonItemStylePlain target:self action:@selector(followSearch)];
    _follow.enabled = NO;
    _filterButton = [[UIBarButtonItem alloc] initWithTitle:@"Filter" style:UIBarButtonItemStylePlain target:self action:@selector(openFilter)];
    self.navigationItem.rightBarButtonItems = @[ _follow, _filterButton ];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Sources" style:UIBarButtonItemStylePlain target:self action:@selector(pickSources)];
    [self updateSources];
    [self apply];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self updateSources];
}
- (void)pickSources {
    [_bar resignFirstResponder];
    __weak AFSearchController *me = self;
    AFShowPanel(self, [[TFSourcesController alloc] initWithApplied:^{ [me updateSources]; }], self.navigationItem.leftBarButtonItem);
}
- (void)updateSources {
    TFProviderManager *manager = [TFProviderManager shared];
    NSArray *ids = manager.sources.selectedIDs;
    NSString *label = manager.sources.usesAll && ids.count ? @"All" :
        ids.count == 1 ? [manager providerWithID:ids.firstObject].name :
        [NSString stringWithFormat:@"%lu", (unsigned long)ids.count];
    self.navigationItem.leftBarButtonItem.title = [NSString stringWithFormat:@"Sources (%@)", label];
    if ([_ids isEqualToArray:ids] && _usesAll == manager.sources.usesAll) return;
    _usesAll = manager.sources.usesAll;
    _ids = ids;
    if (!_ids.count) {
        [_task cancel]; ++_run; _progress = nil; _failed = nil;
        _all = nil; _items = nil; _follow.enabled = NO;
        [self.tableView reloadData];
        [self status:manager.sources.enabledIDs.count ? @"Choose a source in Sources." : @"No sources enabled. Turn on a source in Settings."];
    } else if (_searched) [self search:_searched];
    else [self status:@"Search for a title. Tap Play to watch, tap a title to follow it, or hold it to copy its magnet link."];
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
    NSIndexPath *first = keep ? table.indexPathsForVisibleRows.firstObject : nil;
    NSString *anchor = nil;
    CGFloat delta = 0;
    if (first && (NSUInteger)first.row < _items.count && table.contentOffset.y > 52) {
        anchor = [_items[first.row] infoHash];
        delta = table.contentOffset.y - [table rectForRowAtIndexPath:first].origin.y;
    }
    _items = AFFilterItems(_all, f, [NSDate date]);
    [self status:_items.count ? nil : @"Your filters hide every result. Change them in Filter."];
    [self.tableView reloadData];
    if (keep) {
        if (anchor.length) {
            for (NSUInteger n = 0; n < _items.count; n++) {
                if (![anchor isEqual:[_items[n] infoHash]]) continue;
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
- (void)status:(NSString *)s { _status.text = s; _status.hidden = !s; }
- (void)followSearch {
    [self.navigationController pushViewController:[[AFBuilderController alloc] initWithTitle:nil query:_searched category:_category filter:@"0" sourceIDs:_ids] animated:YES];
}
- (void)searchBarSearchButtonClicked:(UISearchBar *)b {
    [b resignFirstResponder];
    NSString *q = [AFWords(b.text ?: @"") componentsJoinedByString:@" "];
    if (q.length) [self search:q];
}
- (void)search:(NSString *)q {
    if (!_ids.count) { _searched = q; return; }
    [_task cancel];
    NSInteger run = ++_run;
    _searched = q; _items = nil; _all = nil; _follow.enabled = YES;
    _failed = nil;
    _progress = [NSString stringWithFormat:@"0/%@ sources", @(_ids.count)];
    [self.tableView reloadData]; [self status:@"Searching…"];
    NSDictionary *options = @{@"nyaa": @{@"category":_category, @"filter":@"0"}};
    TFSearchCompletion display = ^(NSArray *items, NSError *error, NSDictionary *responses) {
        if (run != self->_run) return;
        NSMutableArray *failed = [NSMutableArray array];
        for (id<TFProvider> provider in [TFProviderManager shared].providers) {
            TFResponse *result = responses[provider.identifier];
            if (result.error) [failed addObject:provider.name];
        }
        self->_failed = failed.count ? [@"Unavailable: " stringByAppendingString:[failed componentsJoinedByString:@", "]] : nil;
        BOOL keep = self->_items.count > 0;
        self->_all = items;
        BOOL pending = !error && responses.count < self->_ids.count;
        self->_progress = !error && self->_ids.count > 1 ?
            [NSString stringWithFormat:@"%@/%@ sources", @(responses.count), @(self->_ids.count)] : nil;
        NSString *message = error ? AFExplain(error) : @"Nothing found. Try fewer words, another spelling or another category.";
        if (pending) message = @"Searching…";
        if (self->_failed) message = [NSString stringWithFormat:@"%@\n%@", self->_failed, message];
        [self status:items.count ? nil : message];
        if (items.count) [self applyKeepingPosition:keep];
        else [self.tableView reloadData];
    };
    _task = [[TFProviderManager shared] search:q sourceIDs:_ids options:options progress:display completion:display];
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return _items.count; }
- (CGFloat)tableView:(UITableView *)t heightForHeaderInSection:(NSInteger)s { return (_all.count || _progress) ? 34 : 0; }
- (UIView *)tableView:(UITableView *)t viewForHeaderInSection:(NSInteger)s {
    if (!_all.count && !_progress) return nil;
    NSString *count = AFCountText(_all.count, _items.count, _ids.count == 1 && [_ids containsObject:@"nyaa"] && _all.count >= 75);
    if (_progress) count = _all.count ? [NSString stringWithFormat:@"%@ · %@", _progress, count] : _progress;
    if (_failed && _all.count) count = [NSString stringWithFormat:@"%@ · %@", count, _failed];
    return AFCountHeader(count, t.bounds.size.width);
}
- (CGFloat)tableView:(UITableView *)t heightForRowAtIndexPath:(NSIndexPath *)p { return [AFItemCell heightFor:_items[p.row] width:t.bounds.size.width]; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    AFItemCell *c = [t dequeueReusableCellWithIdentifier:@"i" forIndexPath:p];
    AFItem *i = _items[p.row];
    [c show:i isNew:NO]; c.onPlay = ^{ AFPlay(i); }; c.onCopy = ^{ AFCopyMagnet(i); };
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p {
    AFItem *i = _items[p.row];
    [self.navigationController pushViewController:[[AFBuilderController alloc] initWithTitle:i.title query:nil category:_category filter:@"0" sourceIDs:_ids] animated:YES];
}
- (void)viewWillTransitionToSize:(CGSize)s withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)c {
    [super viewWillTransitionToSize:s withTransitionCoordinator:c];
    [c animateAlongsideTransition:nil completion:^(id x) { [self.tableView reloadData]; }];
}
@end
