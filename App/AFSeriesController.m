#import "AFHistory.h"
#import "AFStream.h"
#import "TFProvider.h"
#import "AFUI.h"

@interface AFSeriesCell : UITableViewCell
@property (nonatomic, strong) UILabel *name, *query, *latest, *badge;
@end
@implementation AFSeriesCell
- (instancetype)initWithStyle:(UITableViewCellStyle)s reuseIdentifier:(NSString *)r {
    if ((self = [super initWithStyle:s reuseIdentifier:r])) {
        AFStyleCell(self);
        self.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        UILabel *(^mk)(UIFont *, UIColor *) = ^(UIFont *f, UIColor *c) {
            UILabel *l = [UILabel new]; l.font = f; l.textColor = c; [self.contentView addSubview:l]; return l; };
        _name = mk([UIFont boldSystemFontOfSize:18], AFInk());
        _query = mk([UIFont systemFontOfSize:14], AFSoft());
        _latest = mk([UIFont systemFontOfSize:14], AFSoft());
        _badge = mk([UIFont boldSystemFontOfSize:15], [UIColor whiteColor]);
        _badge.textAlignment = NSTextAlignmentCenter; _badge.layer.cornerRadius = 14; _badge.layer.masksToBounds = YES;
    }
    return self;
}
- (void)show:(AFSeries *)s {
    _name.text = s.name;
    if (s.savedTorrent) {
        AFItem *item = s.torrentItem;
        NSMutableArray *labels = [NSMutableArray arrayWithObject:@"Saved torrent"];
        if (item.sizeText.length) [labels addObject:item.sizeText];
        for (NSString *key in item.providersForItem)
            [labels addObject:[[TFProviderManager shared] providerWithID:key].name ?: key];
        _query.text = [labels componentsJoinedByString:@"  ·  "];
        _latest.textColor = AFSoft();
        _latest.text = [s.name isEqual:item.title] ? @"Tap to play  ·  Hold for options" : item.title;
        AFHistory *history = [AFHistory shared];
        NSUInteger total = [history filesFor:item.infoHash.lowercaseString].count;
        if (total > 1) {
            NSInteger done = [history watchedCount:item.infoHash.lowercaseString];
            _latest.text = [NSString stringWithFormat:@"%@/%@ watched  ·  %ld%%  ·  Tap for episodes",@(done),@(total),(long)(100*done/total)];
            _latest.textColor = done == (NSInteger)total ? AFGreen() : AFTint();
        }
        _badge.hidden = YES;
        [self setNeedsLayout];
        return;
    }
    _query.text = [NSString stringWithFormat:@"Search: %@", [s fullQuery]];
    _latest.textColor = s.lastError ? AFRed() : AFSoft();
    _latest.text = s.lastError ? [@"Last check failed: " stringByAppendingString:s.lastError]
        : s.latestTitle ? [NSString stringWithFormat:@"%@: %@", AFDateText(s.latestDate), s.latestTitle]
        : s.lastChecked ? @"No results yet" : @"Not checked yet";
    _badge.hidden = s.newCount == 0;
    _badge.text = [NSString stringWithFormat:@"%ld new", (long)s.newCount];
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    _badge.backgroundColor = AFFill();
    CGFloat w = self.contentView.bounds.size.width, b = _badge.hidden ? 0 : ceil([_badge sizeThatFits:CGSizeMake(200, 28)].width) + 24;
    CGFloat tw = w - 16 - 8 - (b ? b + 12 : 0);
    _name.frame = CGRectMake(16, 11, tw, 23); _query.frame = CGRectMake(16, 36, tw, 19); _latest.frame = CGRectMake(16, 57, tw, 19);
    _badge.frame = CGRectMake(w - 8 - b, 30, b, 28);
}
// Selecting or editing a row clears label backgrounds; keep the badge visible.
- (void)setSelected:(BOOL)s animated:(BOOL)a { [super setSelected:s animated:a]; _badge.backgroundColor = AFFill(); }
- (void)setHighlighted:(BOOL)s animated:(BOOL)a { [super setHighlighted:s animated:a]; _badge.backgroundColor = AFFill(); }
@end

@implementation AFSeriesController { UILabel *_empty; BOOL _own; }
- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStylePlain])) {
        self.title = @"Following";
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(changed) name:AFStoreChanged object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(changed) name:AFHistoryChanged object:[AFHistory shared]];
        [self badge];
    }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.rowHeight = 88;
    [self.tableView addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(held:)]];
    self.tableView.tableFooterView = [UIView new];
    [self.tableView registerClass:[AFSeriesCell class] forCellReuseIdentifier:@"s"];
    self.navigationItem.leftBarButtonItem = self.editButtonItem;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(find)];
    self.refreshControl = [UIRefreshControl new];
    [self.refreshControl addTarget:self action:@selector(pull) forControlEvents:UIControlEventValueChanged];
    _empty = [UILabel new];
    _empty.numberOfLines = 0; _empty.textAlignment = NSTextAlignmentCenter; _empty.textColor = AFSoft(); _empty.font = [UIFont systemFontOfSize:18];
    _empty.text = @"No saved searches or torrents yet.\n\nTap + to search for a movie or series, then tap a title to save the torrent or use Follow this search.";
    [self changed];
}
- (void)viewWillAppear:(BOOL)a { [super viewWillAppear:a]; [self changed]; }
- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }
- (void)badge {
    NSInteger n = [[AFStore shared] totalNew];
    self.navigationController.tabBarItem.badgeValue = n ? [NSString stringWithFormat:@"%ld", (long)n] : nil;
}
- (void)changed {
    [self badge];
    if (!self.isViewLoaded) return;
    self.tableView.backgroundView = [AFStore shared].series.count ? nil : _empty;
    if (_own) return;
    // Don't disturb a row being swiped or dragged, unless rows were added or removed elsewhere.
    if (!self.tableView.editing || [self.tableView numberOfRowsInSection:0] != (NSInteger)[AFStore shared].series.count) [self.tableView reloadData];
}
- (void)setEditing:(BOOL)e animated:(BOOL)a { [super setEditing:e animated:a]; if (!e) [self changed]; }
- (void)find { AFSelectTab(AFTabSearch); }
- (void)pull {
    if (![TFProviderManager shared].sources.enabledIDs.count) {
        [self.refreshControl endRefreshing];
        AFToast(@"Enable a source in Settings to refresh.");
        return;
    }
    [[AFStore shared] refreshAll:^(NSInteger failed) {
        [self.refreshControl endRefreshing];
        if (failed) AFToast(failed == 1 ? @"1 search couldn't be checked" : [NSString stringWithFormat:@"%ld searches couldn't be checked", (long)failed]);
    }];
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return [AFStore shared].series.count; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    AFSeriesCell *c = [t dequeueReusableCellWithIdentifier:@"s" forIndexPath:p];
    [c show:[AFStore shared].series[p.row]];
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p {
    AFSeries *entry = [AFStore shared].series[p.row];
    if (entry.savedTorrent) {
        [t deselectRowAtIndexPath:p animated:YES];
        AFItem *item = entry.torrentItem;
        if ([[AFHistory shared] filesFor:item.infoHash.lowercaseString].count > 1)
            [[AFStream shared] showFiles:item.magnet title:item.title];
        else AFPlay(item);
        return;
    }
    [self.navigationController pushViewController:[[AFResultsController alloc] initWithSeries:entry] animated:YES];
}
- (void)renameEntry:(AFSeries *)entry {
    UIAlertController *dialog = [UIAlertController alertControllerWithTitle:@"Rename in Following" message:nil preferredStyle:UIAlertControllerStyleAlert];
    [dialog addTextFieldWithConfigurationHandler:^(UITextField *field) { field.text = entry.name; }];
    UITextField *field = dialog.textFields.firstObject;
    [dialog addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *value = field.text;
        if (![value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].length) {
            AFToast(@"Name unchanged. Enter a nonempty name."); return;
        }
        [[AFStore shared] rename:entry name:value];
    }]];
    [dialog addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    AFPresent(self,dialog);
}
- (void)held:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan || self.tableView.editing || self.presentedViewController) return;
    NSIndexPath *path = [self.tableView indexPathForRowAtPoint:[gesture locationInView:self.tableView]];
    if (!path) return;
    AFSeries *entry = [AFStore shared].series[path.row];
    UIAlertController *menu = [UIAlertController alertControllerWithTitle:entry.name message:nil preferredStyle:UIAlertControllerStyleAlert];
    [menu addAction:[UIAlertAction actionWithTitle:@"Rename" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [self renameEntry:entry];
    }]];
    [menu addAction:[UIAlertAction actionWithTitle:@"Delete" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        UIAlertController *confirm = [UIAlertController alertControllerWithTitle:@"Remove from Following?" message:entry.name preferredStyle:UIAlertControllerStyleAlert];
        [confirm addAction:[UIAlertAction actionWithTitle:@"Delete" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *choice) {
            [[AFStore shared] remove:entry];
        }]];
        [confirm addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
        AFPresent(self,confirm);
    }]];
    [menu addAction:[UIAlertAction actionWithTitle:entry.savedTorrent ? @"Copy magnet link" : @"Edit search" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        if (entry.savedTorrent) AFCopyMagnet(entry.torrentItem);
        else [self.navigationController pushViewController:[[AFBuilderController alloc] initWithSeries:entry] animated:YES];
    }]];
    [menu addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    AFPresent(self,menu);
}
- (void)tableView:(UITableView *)t commitEditingStyle:(UITableViewCellEditingStyle)e forRowAtIndexPath:(NSIndexPath *)p {
    if (e != UITableViewCellEditingStyleDelete) return;
    _own = YES;
    [[AFStore shared] remove:[AFStore shared].series[p.row]];
    [t deleteRowsAtIndexPaths:@[ p ] withRowAnimation:UITableViewRowAnimationFade];
    _own = NO;
}
- (NSString *)tableView:(UITableView *)t titleForDeleteConfirmationButtonForRowAtIndexPath:(NSIndexPath *)p { return @"Stop following"; }
- (BOOL)tableView:(UITableView *)t canMoveRowAtIndexPath:(NSIndexPath *)p { return YES; }
- (void)tableView:(UITableView *)t moveRowAtIndexPath:(NSIndexPath *)a toIndexPath:(NSIndexPath *)b {
    _own = YES; [[AFStore shared] moveFrom:a.row to:b.row]; _own = NO;
}
@end
