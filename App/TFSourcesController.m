#import "AFUI.h"
#import "TFProvider.h"

@implementation TFSourcesController {
    NSArray *_available;
    NSMutableSet *_selected;
    BOOL _all;
    void (^_applied)(void);
    void (^_local)(NSArray *);
}
- (instancetype)initWithApplied:(void (^)(void))applied {
    if ((self = [super initWithStyle:UITableViewStyleGrouped])) {
        self.title = L(@"Sources");
        TFSourcePreferences *prefs = [TFProviderManager shared].sources;
        _available = prefs.enabledIDs;
        _selected = [NSMutableSet setWithArray:prefs.selectedIDs];
        _all = prefs.usesAll;
        _applied = [applied copy];
    }
    return self;
}
- (instancetype)initWithSelection:(NSArray *)ids apply:(void (^)(NSArray *))apply {
    if ((self = [self initWithApplied:nil])) {
        _local = [apply copy];
        _selected = [NSMutableSet setWithArray:ids];
        [_selected intersectSet:[NSSet setWithArray:_available]];
        _all = _available.count && _available.count == _selected.count;
    }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.rowHeight = 50;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(cancel)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:L(@"Apply") style:UIBarButtonItemStyleDone target:self action:@selector(apply)];
    self.navigationItem.rightBarButtonItem.enabled = _selected.count > 0;
}
- (void)cancel { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)apply {
    if (_local) {
        NSMutableArray *ids = [NSMutableArray array];
        for (NSString *key in _available) if ([_selected containsObject:key]) [ids addObject:key];
        if (!ids.count) return;
        _local(ids);
        [self cancel];
        return;
    }
    if ([[TFProviderManager shared].sources selectIDs:_all ? nil : _selected.allObjects])
        [self dismissViewControllerAnimated:YES completion:_applied];
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return _available.count ? _available.count + 1 : 0;
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    return !_available.count ? L(@"Enable a source in Settings first.") :
        !_selected.count ? L(@"Select at least one source.") :
        _local ? L(@"Apply saves the selected enabled sources for this search only. Disabled sources are excluded.") :
        L(@"All sources includes new sources as they become available. Use Settings to enable or disable sources.");
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)p {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    AFStyleCell(cell);
    NSString *key = p.row ? _available[p.row - 1] : nil;
    cell.textLabel.text = key ? [[TFProviderManager shared] providerWithID:key].name : L(@"All sources");
    BOOL checked = key ? [_selected containsObject:key] : _all;
    cell.tintColor = AFTint();
    cell.accessoryType = checked ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    if (checked) cell.accessibilityTraits |= UIAccessibilityTraitSelected;
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)p {
    if (!p.row) {
        _all = !_all;
        [_selected removeAllObjects];
        if (_all) [_selected addObjectsFromArray:_available];
    } else {
        _all = NO;
        NSString *key = _available[p.row - 1];
        if ([_selected containsObject:key]) [_selected removeObject:key];
        else [_selected addObject:key];
    }
    self.navigationItem.rightBarButtonItem.enabled = _selected.count > 0;
    [table reloadData];
}
@end
