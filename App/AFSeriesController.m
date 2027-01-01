#import "AFHistory.h"
#import "AFStream.h"
#import "TFProvider.h"
#import "AFUI.h"

// Both layouts use the same title, progress and interaction model. Cards
// use a local color and type treatment, with no decoded artwork in memory.
@interface TFFollowCard : UIView
@property (nonatomic,copy) void (^activate)(TFFollowCard *);
@property (nonatomic,strong) AFSeries *entry;
@property (nonatomic) BOOL grid;
@end

@implementation TFFollowCard {
    UIView *_panel;
    UILabel *_title, *_flag, *_detail, *_status;
    UIProgressView *_bar;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.layer.cornerRadius = 10;
        self.clipsToBounds = YES;
        self.isAccessibilityElement = YES;
        _panel = [UIView new]; _panel.userInteractionEnabled = NO;
        [self addSubview:_panel];
        _title = [UILabel new]; _flag = [UILabel new]; _detail = [UILabel new]; _status = [UILabel new];
        for (UILabel *l in @[_title,_flag,_detail,_status]) [self addSubview:l];
        _flag.font = [UIFont boldSystemFontOfSize:12];
        _detail.font = [UIFont systemFontOfSize:14];
        _status.font = [UIFont boldSystemFontOfSize:14];
        _bar = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
        _bar.trackTintColor = AFLine(); _bar.userInteractionEnabled = NO;
        [self addSubview:_bar];
    }
    return self;
}
- (BOOL)accessibilityActivate {
    if (!self.activate || !self.userInteractionEnabled) return NO;
    self.activate(self);
    return YES;
}
- (void)tapped:(UITapGestureRecognizer *)gesture { [self accessibilityActivate]; }
- (void)show:(AFSeries *)entry grid:(BOOL)grid choosing:(BOOL)choosing checked:(BOOL)checked {
    self.entry = entry;
    self.grid = grid;
    self.backgroundColor = checked ? AFNewRow() : AFCard();
    self.layer.borderWidth = checked ? 2 : 1;
    self.layer.borderColor = (checked ? AFTint() : AFLine()).CGColor;
    _panel.hidden = !grid;
    CGFloat hues[] = {0.48,0.54,0.62,0.69,0.79,0.95};
    _panel.backgroundColor = [UIColor colorWithHue:hues[entry.ident.hash % 6] saturation:0.64 brightness:0.44 alpha:1];
    _title.text = entry.displayName;
    _title.numberOfLines = grid ? 3 : 1;
    _title.font = [UIFont boldSystemFontOfSize:grid ? 21 : 18];
    _title.textColor = grid ? UIColor.whiteColor : AFInk();
    _flag.textColor = grid ? UIColor.whiteColor : AFTint();
    _detail.textColor = AFSoft();
    _status.textColor = AFSoft();
    NSMutableArray *tags = [NSMutableArray array];
    if (choosing) [tags addObject:checked ? L(@"✓ Selected") : L(@"○ Select")];
    if (entry.pinned) [tags addObject:L(@"Pinned")];
    if (entry.favorite) [tags addObject:@"★"];
    if (!tags.count) [tags addObject:entry.savedTorrent ? L(@"Torrent").uppercaseString : L(@"Saved search").uppercaseString];
    _flag.text = [tags componentsJoinedByString:@"  "];
    AFItem *item = entry.torrentItem;
    _bar.hidden = !item;
    if (item) {
        NSMutableArray *info = [NSMutableArray array];
        if (item.sizeText.length) [info addObject:TFSize(item.sizeText)];
        for (NSString *key in item.providersForItem)
            [info addObject:[[TFProviderManager shared] providerWithID:key].name ?: key];
        _detail.text = info.count ? [info componentsJoinedByString:@"  ·  "] : L(@"Saved torrent");
        NSString *hash = item.infoHash.lowercaseString;
        AFHistory *history = [AFHistory shared];
        AFWatch *watch = [history progressFor:hash];
        NSArray *files = [history filesFor:hash];
        NSInteger count = files.count;
        double fraction = 0;
        if (count > 1) {
            NSInteger done = 0;
            for (NSDictionary *file in files) {
                NSInteger index = [file[@"index"] integerValue];
                if ([watch watched:index]) { done++; fraction += 1; }
                else if ([watch lengthOf:index] > 0) fraction += MIN(1,[watch positionOf:index]/[watch lengthOf:index]);
            }
            fraction /= count;
            _status.text = [NSString stringWithFormat:L(@"%ld of %ld watched"),(long)done,(long)count];
        } else {
            NSInteger index = watch.file;
            if (index < 0 && watch.spots.count == 1) index = [watch.spots.allKeys.firstObject integerValue];
            double length = [watch lengthOf:index];
            fraction = [watch watched:index] ? 1 : length > 0 ? MIN(1,[watch positionOf:index]/length) : 0;
            _status.text = fraction >= 1 ? L(@"Watched") : fraction > 0 ?
                [NSString stringWithFormat:L(@"%@ of %@  ·  %.0f%%"),AFClock([watch positionOf:index]),AFClock(length),fraction*100] : L(@"Unwatched");
        }
        _bar.progress = fraction;
        _bar.progressTintColor = fraction >= 1 ? AFGreen() : AFTint();
        if (fraction > 0) _status.textColor = _bar.progressTintColor;
    } else {
        _detail.text = entry.latestDate ? [NSString stringWithFormat:L(@"Latest · %@"),AFDateText(entry.latestDate)] :
            (entry.lastChecked ? L(@"No results yet") : L(@"Not checked yet"));
        NSString *status = entry.newCount ? [NSString stringWithFormat:L(@"%ld new"),(long)entry.newCount] :
            (entry.lastChecked ? L(@"Up to date") : L(@"Pull down to check"));
        if (entry.latestTitle.length && !grid) status = [NSString stringWithFormat:@"%@  ·  %@",status,entry.latestTitle];
        _status.text = entry.lastError ?: status;
        if (entry.lastError || entry.newCount) _status.textColor = entry.lastError ? AFRed() : AFTint();
    }
    self.accessibilityTraits = UIAccessibilityTraitButton | (checked ? UIAccessibilityTraitSelected : 0);
    self.accessibilityLabel = [NSString stringWithFormat:@"%@, %@, %@, %@",_title.text,_flag.text,_detail.text,_status.text];
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height, inner = MAX(0,w-28);
    _panel.frame = CGRectMake(0,0,w,116);
    _flag.textAlignment = _grid ? NSTextAlignmentLeft : NSTextAlignmentRight;
    _flag.frame = _grid ? CGRectMake(14,10,inner,17) : CGRectMake(w-174,12,160,21);
    _title.frame = _grid ? CGRectMake(14,30,inner,77) : CGRectMake(14,9,MAX(0,inner-165),25);
    _detail.frame = CGRectMake(14,_grid ? 125 : 36,inner,19);
    _status.frame = CGRectMake(14,_grid ? 148 : 57,inner,20);
    _bar.frame = CGRectMake(14,h-11,inner,2);
}
@end

@interface TFCardRow : UITableViewCell
@property (nonatomic) NSInteger columns;
@end
@implementation TFCardRow
- (void)layoutSubviews {
    [super layoutSubviews];
    NSInteger columns = MAX(1,self.columns);
    CGFloat width = floor((self.contentView.bounds.size.width-20)/columns);
    NSInteger index = 0;
    for (UIView *v in self.contentView.subviews) if ([v isKindOfClass:TFFollowCard.class] && !v.hidden) {
        v.frame = CGRectMake(16+width*index++,6,MAX(0,width-12),self.contentView.bounds.size.height-12);
    }
}
@end

@interface AFSeriesController () <UISearchBarDelegate>
@end
@implementation AFSeriesController {
    UILabel *_empty;
    BOOL _own, _grid, _favorites, _choosing, _reordering;
    NSInteger _sort, _columns;
    UISearchBar *_search;
    UISegmentedControl *_layout;
    UIButton *_star, *_order;
    NSArray *_sections;
    NSMutableSet *_marked;
}
- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStylePlain])) {
        self.title = L(@"Following");
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(changed) name:AFStoreChanged object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(changed) name:AFHistoryChanged object:[AFHistory shared]];
        [self badge];
    }
    return self;
}
- (NSArray *)sorts { return @[L(@"Manual"),L(@"Title"),L(@"Favorites first"),L(@"Most new")]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    _grid = [prefs boolForKey:@"followingGrid"];
    _favorites = [prefs boolForKey:@"followingFavorites"];
    _sort = [prefs integerForKey:@"followingSort"];
    if (_sort < 0 || _sort >= (NSInteger)self.sorts.count) _sort = 0;
    _marked = [NSMutableSet set];
    _columns = 1;
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self.tableView registerClass:TFCardRow.class forCellReuseIdentifier:@"cards"];
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0,0,self.view.bounds.size.width,58)];
    header.backgroundColor = AFBar();
    _search = [[UISearchBar alloc] initWithFrame:CGRectMake(6,6,header.bounds.size.width-418,46)];
    _search.placeholder = L(@"Search Following"); _search.delegate = self;
    _search.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    AFStyleSearchBar(_search);
    [header addSubview:_search];
    _layout = [[UISegmentedControl alloc] initWithItems:@[L(@"List"),L(@"Grid")]];
    _layout.selectedSegmentIndex = _grid ? 1 : 0;
    _layout.tintColor = AFTint();
    [_layout addTarget:self action:@selector(changeLayout) forControlEvents:UIControlEventValueChanged];
    _star = [UIButton buttonWithType:UIButtonTypeSystem];
    [_star addTarget:self action:@selector(favorites) forControlEvents:UIControlEventTouchUpInside];
    _order = [UIButton buttonWithType:UIButtonTypeSystem];
    [_order addTarget:self action:@selector(sortMenu) forControlEvents:UIControlEventTouchUpInside];
    for (UIView *v in @[_layout,_star,_order]) {
        v.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
        [header addSubview:v];
    }
    CGFloat right = header.bounds.size.width;
    _layout.frame = CGRectMake(right-400,12,128,34);
    _star.frame = CGRectMake(right-268,7,113,44);
    _order.frame = CGRectMake(right-155,7,150,44);
    self.tableView.tableHeaderView = header;
    self.refreshControl = [UIRefreshControl new];
    [self.refreshControl addTarget:self action:@selector(pull) forControlEvents:UIControlEventValueChanged];
    _empty = [UILabel new];
    _empty.numberOfLines = 0; _empty.textAlignment = NSTextAlignmentCenter; _empty.textColor = AFSoft(); _empty.font = [UIFont systemFontOfSize:18];
    [self changed];
}
- (NSInteger)columnCount {
    return _grid && !_reordering ? MAX(1,(NSInteger)(self.tableView.bounds.size.width / 238)) : 1;
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    NSInteger columns = [self columnCount];
    if (_columns != columns) { _columns = columns; [self.tableView reloadData]; }
}
- (void)viewWillAppear:(BOOL)a { [super viewWillAppear:a]; [self changed]; }
- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }
- (void)badge {
    NSInteger n = [[AFStore shared] totalNew];
    self.navigationController.tabBarItem.badgeValue = n ? [NSString stringWithFormat:@"%ld", (long)n] : nil;
}
- (UIBarButtonItem *)button:(NSString *)title action:(SEL)action {
    return [[UIBarButtonItem alloc] initWithTitle:title style:UIBarButtonItemStylePlain target:self action:action];
}
- (void)buttons {
    if (_reordering) {
        self.navigationItem.leftBarButtonItems = @[[self button:L(@"Done") action:@selector(reorder)]];
        self.navigationItem.rightBarButtonItems = nil;
    } else if (_choosing) {
        self.navigationItem.leftBarButtonItems = @[[self button:L(@"Cancel") action:@selector(selectMode)],[self button:L(@"Select all") action:@selector(selectAll)]];
        UIBarButtonItem *actions = [self button:[NSString stringWithFormat:L(@"Actions (%@)"),@(_marked.count)] action:@selector(actions)];
        actions.enabled = _marked.count > 0;
        self.navigationItem.rightBarButtonItems = @[actions];
    } else {
        self.navigationItem.leftBarButtonItems = @[[self button:L(@"Select") action:@selector(selectMode)],[self button:L(@"Reorder") action:@selector(reorder)]];
        self.navigationItem.rightBarButtonItems = @[[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(find)]];
    }
}
- (void)changed {
    [self badge];
    if (!_empty || _own) return;
    [_star setTitle:_favorites ? L(@"★ Favorites") : L(@"☆ Favorites") forState:UIControlStateNormal];
    _star.accessibilityValue = _favorites ? L(@"On") : L(@"Off");
    [_order setTitle:[NSString stringWithFormat:@"%@ ▾",self.sorts[_sort]] forState:UIControlStateNormal];
    _search.userInteractionEnabled = _star.enabled = _order.enabled = !_reordering && !_choosing;
    _layout.enabled = !_reordering;
    _layout.selectedSegmentIndex = _grid && !_reordering ? 1 : 0;
    _columns = [self columnCount];
    AFStore *store = AFStore.shared;
    _sections = _reordering ? @[@{@"title":L(@"Manual order · All items"),@"entries":[store.series copy]}] :
        [store followingSections:_search.text favorites:_favorites sort:_sort];
    _empty.text = !store.series.count ? L(@"Tap + to find a movie or series to follow.") :
        (_favorites ? L(@"No matching favorites. Tap ★ Favorites to show all.") : L(@"No matches. Try another title."));
    self.tableView.backgroundView = _sections.count ? nil : _empty;
    [_marked intersectSet:[NSSet setWithArray:store.series]];
    [self buttons];
    [self.tableView reloadData];
    [self.tableView setNeedsLayout];
}
- (void)changeLayout {
    _grid = _layout.selectedSegmentIndex == 1;
    [NSUserDefaults.standardUserDefaults setBool:_grid forKey:@"followingGrid"];
    [self changed];
}
- (void)favorites {
    _favorites = !_favorites;
    [NSUserDefaults.standardUserDefaults setBool:_favorites forKey:@"followingFavorites"];
    [self changed];
}
- (void)sortMenu {
    [_search resignFirstResponder];
    AFSheet(self,_order,L(@"Sort within sections · Pinned items first"),self.sorts,^(NSInteger i) {
        self->_sort = i;
        [NSUserDefaults.standardUserDefaults setInteger:i forKey:@"followingSort"];
        [self changed];
    });
}
- (void)searchBar:(UISearchBar *)bar textDidChange:(NSString *)text { [self changed]; }
- (void)searchBarSearchButtonClicked:(UISearchBar *)bar { [bar resignFirstResponder]; }
- (void)reorder {
    [_search resignFirstResponder];
    if (_reordering) [self setEditing:NO animated:NO];
    _reordering = !_reordering;
    [self changed];
    if (_reordering) [self setEditing:YES animated:NO];
}
- (void)selectMode {
    [_search resignFirstResponder];
    _choosing = !_choosing;
    [_marked removeAllObjects];
    [self changed];
}
- (void)selectAll {
    for (NSDictionary *section in _sections) [_marked addObjectsFromArray:section[@"entries"]];
    [self buttons];
    [self.tableView reloadData];
}
- (void)removeEntries:(NSArray *)entries {
    NSString *message = entries.count == 1 ? [entries.firstObject name] : [NSString stringWithFormat:L(@"Remove %@ items? Playback history is kept."),@(entries.count)];
    UIAlertController *confirm = [UIAlertController alertControllerWithTitle:L(@"Remove from Following?") message:message preferredStyle:UIAlertControllerStyleAlert];
    [confirm addAction:[UIAlertAction actionWithTitle:L(@"Delete") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *choice) {
        if (self->_choosing) [self selectMode];
        [AFStore.shared removeEntries:entries];
    }]];
    [confirm addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    AFPresent(self,confirm);
}
- (void)actions {
    NSArray *entries = _marked.allObjects;
    if (!entries.count) return;
    UIAlertController *menu = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:L(@"%@ selected"),@(entries.count)] message:nil preferredStyle:UIAlertControllerStyleAlert];
    [@[L(@"Add to favorites"),L(@"Remove from favorites"),L(@"Pin"),L(@"Unpin")] enumerateObjectsUsingBlock:^(NSString *title,NSUInteger i,BOOL *stop) {
        [menu addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [self selectMode];
            [AFStore.shared updateEntries:entries favorite:i<2 ? @(i==0) : nil pinned:i>=2 ? @(i==2) : nil];
        }]];
    }];
    [menu addAction:[UIAlertAction actionWithTitle:L(@"Delete") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { [self removeEntries:entries]; }]];
    [menu addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    AFPresent(self,menu);
}
- (void)find { AFSelectTab(AFTabSearch); }
- (void)pull {
    if (![TFProviderManager shared].sources.enabledIDs.count) {
        [self.refreshControl endRefreshing];
        AFToast(L(@"Enable a source in Settings to refresh."));
        return;
    }
    [[AFStore shared] refreshAll:^(NSInteger failed) {
        [self.refreshControl endRefreshing];
        if (failed) AFToast(failed == 1 ? L(@"1 search couldn't be checked") : [NSString stringWithFormat:L(@"%ld searches couldn't be checked"), (long)failed]);
    }];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return _sections.count; }
- (void)tableView:(UITableView *)t willDisplayHeaderView:(UIView *)view forSection:(NSInteger)section {
    [super tableView:t willDisplayHeaderView:view forSection:section];
    if ([view isKindOfClass:UITableViewHeaderFooterView.class]) {
        UITableViewHeaderFooterView *header = (UITableViewHeaderFooterView *)view;
        header.contentView.backgroundColor = AFBack();
        header.textLabel.font = [UIFont boldSystemFontOfSize:14];
    }
}
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    NSDictionary *group = _sections[section];
    return [NSString stringWithFormat:@"%@  ·  %@",L(group[@"title"]),@([group[@"entries"] count])];
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)section {
    NSInteger count = [_sections[section][@"entries"] count];
    return (count+_columns-1)/_columns;
}
- (CGFloat)tableView:(UITableView *)t heightForRowAtIndexPath:(NSIndexPath *)p {
    return _grid && !_reordering ? 198 : 104;
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    TFCardRow *row = [t dequeueReusableCellWithIdentifier:@"cards" forIndexPath:p];
    row.selectionStyle = UITableViewCellSelectionStyleNone;
    row.backgroundColor = AFBack();
    row.columns = _columns;
    NSArray *entries = _sections[p.section][@"entries"];
    NSMutableArray *cards = [NSMutableArray array];
    for (UIView *v in row.contentView.subviews) if ([v isKindOfClass:TFFollowCard.class]) {
        v.hidden = YES;
        [cards addObject:v];
    }
    NSInteger start = p.row*_columns;
    for (NSInteger i=0; i<_columns && start+i<(NSInteger)entries.count; i++) {
        TFFollowCard *card;
        if (i<(NSInteger)cards.count) card = cards[i];
        else {
            card = [[TFFollowCard alloc] initWithFrame:CGRectZero];
            __weak AFSeriesController *owner = self;
            card.activate = ^(TFFollowCard *sender) { [owner openCard:sender]; };
            UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:card action:@selector(tapped:)];
            UILongPressGestureRecognizer *hold = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(held:)];
            [tap requireGestureRecognizerToFail:hold];
            [card addGestureRecognizer:tap];
            [card addGestureRecognizer:hold];
            [row.contentView addSubview:card];
        }
        AFSeries *entry = entries[start+i];
        card.hidden = NO;
        card.userInteractionEnabled = !_reordering;
        [card show:entry grid:_grid && !_reordering choosing:_choosing checked:[_marked containsObject:entry]];
    }
    [row setNeedsLayout];
    return row;
}
- (void)openCard:(TFFollowCard *)card {
    AFSeries *entry = card.entry;
    if (_reordering || self.presentedViewController || ![AFStore.shared.series containsObject:entry]) return;
    [_search resignFirstResponder];
    if (_choosing) {
        if ([_marked containsObject:entry]) [_marked removeObject:entry]; else [_marked addObject:entry];
        [card show:entry grid:_grid choosing:YES checked:[_marked containsObject:entry]];
        [self buttons];
        return;
    }
    if (entry.savedTorrent) {
        AFItem *item = entry.torrentItem;
        if ([[AFHistory shared] filesFor:item.infoHash.lowercaseString].count > 1)
            [[AFStream shared] showFiles:item.magnet title:item.title];
        else AFPlay(item);
        return;
    }
    [self.navigationController pushViewController:[[AFResultsController alloc] initWithSeries:entry] animated:YES];
}
- (void)renameEntry:(AFSeries *)entry {
    UIAlertController *dialog = [UIAlertController alertControllerWithTitle:L(@"Rename in Following") message:nil preferredStyle:UIAlertControllerStyleAlert];
    [dialog addTextFieldWithConfigurationHandler:^(UITextField *field) { field.text = entry.name; }];
    UITextField *field = dialog.textFields.firstObject;
    [dialog addAction:[UIAlertAction actionWithTitle:L(@"Save") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *value = field.text;
        if (![value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].length) {
            AFToast(L(@"Name unchanged. Enter a nonempty name.")); return;
        }
        [[AFStore shared] rename:entry name:value];
    }]];
    [dialog addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    AFPresent(self,dialog);
}
- (void)held:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan || _choosing || _reordering || self.presentedViewController) return;
    [_search resignFirstResponder];
    AFSeries *entry = [(TFFollowCard *)gesture.view entry];
    UIAlertController *menu = [UIAlertController alertControllerWithTitle:entry.name message:entry.savedTorrent && ![entry.name isEqual:entry.torrentItem.title] ? entry.torrentItem.title : nil preferredStyle:UIAlertControllerStyleAlert];
    [menu addAction:[UIAlertAction actionWithTitle:entry.favorite ? L(@"Remove from favorites") : L(@"Add to favorites") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [AFStore.shared updateEntries:@[entry] favorite:@(!entry.favorite) pinned:nil];
    }]];
    [menu addAction:[UIAlertAction actionWithTitle:entry.pinned ? L(@"Unpin") : L(@"Pin") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [AFStore.shared updateEntries:@[entry] favorite:nil pinned:@(!entry.pinned)];
    }]];
    if (entry.savedTorrent) {
        [menu addAction:[UIAlertAction actionWithTitle:L(@"Change section") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            UIAlertController *types = [UIAlertController alertControllerWithTitle:L(@"Show in Following") message:nil preferredStyle:UIAlertControllerStyleAlert];
            [@[L(@"Automatic"),L(@"Movies"),L(@"Series")] enumerateObjectsUsingBlock:^(NSString *name,NSUInteger i,BOOL *stop) {
                [types addAction:[UIAlertAction actionWithTitle:name style:UIAlertActionStyleDefault handler:^(UIAlertAction *choice) {
                    [AFStore.shared setDisplayType:i forEntry:entry];
                }]];
            }];
            [types addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
            AFPresent(self,types);
        }]];
    }
    [menu addAction:[UIAlertAction actionWithTitle:L(@"Rename") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self renameEntry:entry]; }]];
    [menu addAction:[UIAlertAction actionWithTitle:L(@"Delete") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { [self removeEntries:@[entry]]; }]];
    [menu addAction:[UIAlertAction actionWithTitle:entry.savedTorrent ? L(@"Copy magnet link") : L(@"Edit search") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        if (entry.savedTorrent) AFCopyMagnet(entry.torrentItem);
        else [self.navigationController pushViewController:[[AFBuilderController alloc] initWithSeries:entry] animated:YES];
    }]];
    [menu addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    AFPresent(self,menu);
}
- (BOOL)tableView:(UITableView *)t canEditRowAtIndexPath:(NSIndexPath *)p {
    return _reordering || (!_grid && !_choosing);
}
- (UITableViewCellEditingStyle)tableView:(UITableView *)t editingStyleForRowAtIndexPath:(NSIndexPath *)p {
    return _reordering ? UITableViewCellEditingStyleNone : UITableViewCellEditingStyleDelete;
}
- (void)tableView:(UITableView *)t commitEditingStyle:(UITableViewCellEditingStyle)e forRowAtIndexPath:(NSIndexPath *)p {
    if (e == UITableViewCellEditingStyleDelete && !_grid && !_choosing && !_reordering)
        [self removeEntries:@[_sections[p.section][@"entries"][p.row]]];
}
- (BOOL)tableView:(UITableView *)t canMoveRowAtIndexPath:(NSIndexPath *)p { return _reordering; }
- (void)tableView:(UITableView *)t moveRowAtIndexPath:(NSIndexPath *)a toIndexPath:(NSIndexPath *)b {
    if (!_reordering) return;
    _own = YES;
    [AFStore.shared moveFrom:a.row to:b.row];
    _sections = @[@{@"title":L(@"Manual order · All items"),@"entries":[AFStore.shared.series copy]}];
    _own = NO;
}
@end
