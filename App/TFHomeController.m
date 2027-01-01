#import "AFUI.h"
#import "AFStream.h"
#import "TFHome.h"
#import "TFProvider.h"

static NSString *const OrderKey = @"homeRowOrder";
static NSString *const HiddenKey = @"homeHiddenRows";

@interface TFHomeOptions : AFTableController
@end
@implementation TFHomeOptions {
    NSMutableArray *_order;
    NSMutableSet *_hidden;
}
- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStyleGrouped])) {
        self.title = L(@"Customize Home");
        NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
        _order = [TFHomeOrder([prefs arrayForKey:OrderKey]) mutableCopy];
        _hidden = [NSMutableSet setWithArray:[prefs arrayForKey:HiddenKey] ?: @[]];
    }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.rowHeight = 56;
    [self setEditing:YES animated:NO];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:L(@"Reset") style:UIBarButtonItemStylePlain target:self action:@selector(reset)];
}
- (void)save {
    [NSUserDefaults.standardUserDefaults setObject:_order forKey:OrderKey];
    [NSUserDefaults.standardUserDefaults setObject:_hidden.allObjects forKey:HiddenKey];
}
- (void)reset {
    _order = [TFHomeOrder(nil) mutableCopy];
    [_hidden removeAllObjects];
    [self save]; [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)section { return _order.count; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    return L(@"Drag the handles to reorder sections. Empty sections are hidden automatically. Changes are saved immediately.");
}
- (void)toggle:(UISwitch *)sender {
    NSString *name = sender.accessibilityIdentifier;
    if (sender.on) [_hidden removeObject:name]; else [_hidden addObject:name];
    [self save];
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    AFStyleCell(cell);
    NSString *name = _order[p.row];
    UISwitch *toggle = [UISwitch new];
    toggle.accessibilityIdentifier = name;
    toggle.accessibilityLabel = name;
    toggle.on = ![_hidden containsObject:name]; toggle.onTintColor = AFFill();
    [toggle addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged];
    cell.textLabel.text = L(name);
    cell.editingAccessoryView = toggle;
    cell.showsReorderControl = YES;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    return cell;
}
- (BOOL)tableView:(UITableView *)t shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)p { return NO; }
- (UITableViewCellEditingStyle)tableView:(UITableView *)t editingStyleForRowAtIndexPath:(NSIndexPath *)p { return UITableViewCellEditingStyleNone; }
- (BOOL)tableView:(UITableView *)t canMoveRowAtIndexPath:(NSIndexPath *)p { return YES; }
- (void)tableView:(UITableView *)t moveRowAtIndexPath:(NSIndexPath *)a toIndexPath:(NSIndexPath *)b {
    NSString *name = _order[a.row];
    [_order removeObjectAtIndex:a.row]; [_order insertObject:name atIndex:b.row];
    [self save];
}
@end

@interface TFHomeCard : UICollectionViewCell
@end
@implementation TFHomeCard {
    UILabel *_tag, *_title, *_detail;
    UIProgressView *_progress;
    UIView *_accent;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.layer.cornerRadius = 11; self.clipsToBounds = YES;
        self.layer.borderWidth = 1; self.layer.borderColor = AFLine().CGColor;
        self.backgroundColor = AFCard();
        self.isAccessibilityElement = YES; self.accessibilityTraits = UIAccessibilityTraitButton;
        _accent = [[UIView alloc] initWithFrame:CGRectMake(0,0,5,142)];
        _tag = [[UILabel alloc] initWithFrame:CGRectMake(19,11,219,18)];
        _title = [[UILabel alloc] initWithFrame:CGRectMake(19,32,219,52)];
        _detail = [[UILabel alloc] initWithFrame:CGRectMake(19,93,219,20)];
        _tag.font = [UIFont boldSystemFontOfSize:12];
        _title.font = [UIFont boldSystemFontOfSize:20]; _title.numberOfLines = 2; _title.textColor = AFInk();
        _detail.font = [UIFont systemFontOfSize:14]; _detail.textColor = AFSoft();
        _progress = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
        _progress.frame = CGRectMake(19,123,215,3); _progress.trackTintColor = AFLine();
        for (UIView *v in @[_accent,_tag,_title,_detail,_progress]) [self.contentView addSubview:v];
    }
    return self;
}
- (void)show:(NSDictionary *)card {
    AFItem *item = card[@"item"];
    _title.text = card[@"title"];
    _tag.text = [L(card[@"tag"]) uppercaseString];
    _detail.text = card[@"detail"];
    if (item && !card[@"file"]) {
        NSString *source = [[TFProviderManager shared] providerWithID:item.sourceID].name ?: item.sourceID;
        _tag.text = source.length ? source.uppercaseString : _tag.text;
        if (item.date) _detail.text = item.sizeText.length ?
            [NSString stringWithFormat:@"%@ · %@",AFDateText(item.date),TFSize(item.sizeText)] : AFDateText(item.date);
    }
    UIColor *tint = card[@"progress"] ? AFTint() : item ? AFGreen() : AFTint();
    _tag.textColor = _accent.backgroundColor = _progress.progressTintColor = tint;
    _progress.hidden = !card[@"progress"];
    _progress.progress = [card[@"progress"] floatValue];
    self.accessibilityLabel = [NSString stringWithFormat:@"%@, %@, %@",_tag.text,_title.text,_detail.text];
}
- (void)setHighlighted:(BOOL)highlighted { [super setHighlighted:highlighted]; self.alpha = highlighted ? 0.65 : 1; }
@end

@interface TFHomeShelf : UITableViewCell <UICollectionViewDelegate,UICollectionViewDataSource>
@property (nonatomic,copy) void (^hold)(NSDictionary *);
@property (nonatomic,copy) void (^open)(NSDictionary *);
@property (nonatomic,strong) UICollectionView *strip;
@property (nonatomic,copy) NSArray *cards;
@property (nonatomic,copy) NSString *name;
@end
@implementation TFHomeShelf
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if ((self = [super initWithStyle:style reuseIdentifier:identifier])) {
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        self.backgroundColor = AFBack();
        UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
        layout.scrollDirection = UICollectionViewScrollDirectionHorizontal;
        layout.itemSize = CGSizeMake(254,142); layout.minimumLineSpacing = 12;
        layout.sectionInset = UIEdgeInsetsMake(0,16,0,16);
        _strip = [[UICollectionView alloc] initWithFrame:self.contentView.bounds collectionViewLayout:layout];
        _strip.autoresizingMask = UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        _strip.backgroundColor = AFBack(); _strip.showsHorizontalScrollIndicator = NO;
        [_strip registerClass:TFHomeCard.class forCellWithReuseIdentifier:@"card"];
        _strip.dataSource = self; _strip.delegate = self;
        [_strip addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(held:)]];
        [self.contentView addSubview:_strip];
    }
    return self;
}
- (void)held:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state!=UIGestureRecognizerStateBegan) return;
    NSIndexPath *p = [_strip indexPathForItemAtPoint:[gesture locationInView:_strip]];
    if (p && (NSUInteger)p.item<self.cards.count && self.hold) self.hold(self.cards[p.item]);
}
- (NSInteger)collectionView:(UICollectionView *)c numberOfItemsInSection:(NSInteger)s { return self.cards.count; }
- (UICollectionViewCell *)collectionView:(UICollectionView *)c cellForItemAtIndexPath:(NSIndexPath *)p {
    TFHomeCard *cell = [c dequeueReusableCellWithReuseIdentifier:@"card" forIndexPath:p];
    [cell show:self.cards[p.item]];
    return cell;
}
- (void)collectionView:(UICollectionView *)c didSelectItemAtIndexPath:(NSIndexPath *)p {
    [c deselectItemAtIndexPath:p animated:NO];
    if (self.open && (NSUInteger)p.item<self.cards.count) self.open(self.cards[p.item]);
}
@end

@implementation TFHomeController {
    NSArray *_rows;
    NSMutableDictionary *_offsets;
    UILabel *_empty;
}
- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStylePlain])) {
        self.title = L(@"Home");
        _offsets = [NSMutableDictionary dictionary];
    }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.rowHeight = 152;
    self.tableView.sectionHeaderHeight = 46;
    [self.tableView registerClass:TFHomeShelf.class forCellReuseIdentifier:@"row"];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:L(@"Customize") style:UIBarButtonItemStylePlain target:self action:@selector(customize)];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemSearch target:self action:@selector(search)];
    _empty = [UILabel new]; _empty.textColor = AFSoft(); _empty.textAlignment = NSTextAlignmentCenter;
    _empty.numberOfLines = 0; _empty.font = [UIFont systemFontOfSize:18];
    for (NSString *event in @[AFStoreChanged,AFHistoryChanged])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(changed:) name:event object:nil];
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; [NSObject cancelPreviousPerformRequestsWithTarget:self]; }
- (void)customize { [self.navigationController pushViewController:[TFHomeOptions new] animated:YES]; }
- (void)search { AFSelectTab(AFTabSearch); }
- (void)changed:(NSNotification *)note {
    if (!self.view.window || (note.object != AFStore.shared && note.object != AFHistory.shared)) return;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(reload) object:nil];
    [self performSelector:@selector(reload) withObject:nil afterDelay:0.25];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self reload]; }
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(reload) object:nil];
}
- (void)reload {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    NSArray *hidden = [prefs arrayForKey:HiddenKey];
    for (TFHomeShelf *row in self.tableView.visibleCells)
        if (row.name) _offsets[row.name] = @(row.strip.contentOffset.x);
    _rows = TFHomeRows(AFStore.shared,AFHistory.shared,[prefs arrayForKey:OrderKey],hidden);
    _empty.text = hidden.count ? L(@"No visible items. Tap Customize to check your sections.") :
        L(@"Welcome to TorrentFeed\n\nUse Search to follow a title or start watching.");
    self.tableView.backgroundView = _rows.count ? nil : _empty;
    [self.tableView reloadData];
}
- (void)resumeMenu:(NSDictionary *)card {
    NSString *key = card[@"identity"];
    if (!key || self.presentedViewController) return;
    UIAlertController *menu = [UIAlertController alertControllerWithTitle:card[@"title"] message:card[@"detail"] preferredStyle:UIAlertControllerStyleAlert];
    [menu addAction:[UIAlertAction actionWithTitle:L(@"Resume") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [self open:card];
    }]];
    [menu addAction:[UIAlertAction actionWithTitle:L(@"Remove from Continue watching") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
        NSMutableDictionary *removed = [[prefs dictionaryForKey:@"TFHiddenContinue"] mutableCopy] ?: [NSMutableDictionary dictionary];
        removed[key] = card[@"date"];
        [prefs setObject:removed forKey:@"TFHiddenContinue"];
        [self reload];
    }]];
    [menu addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:menu animated:YES completion:nil];
}
- (void)open:(NSDictionary *)card {
    AFSeries *entry = card[@"entry"];
    if (entry && ![AFStore.shared.series containsObject:entry]) { [self reload]; return; }
    if (entry && !entry.savedTorrent) {
        UINavigationController *following = (UINavigationController *)AFTabs().viewControllers[AFTabSeries];
        [following popToRootViewControllerAnimated:NO];
        AFSelectTab(AFTabSeries);
        [following pushViewController:[[AFResultsController alloc] initWithSeries:entry] animated:YES];
        return;
    }
    AFItem *item = entry ? entry.torrentItem : card[@"item"];
    if (card[@"file"]) [AFStream.shared open:item.magnet title:item.title file:[card[@"file"] intValue]];
    else if (entry && [AFHistory.shared filesFor:item.infoHash.lowercaseString].count>1)
        [AFStream.shared showFiles:item.magnet title:item.title];
    else AFPlay(item);
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return _rows.count; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)section { return 1; }
- (UIView *)tableView:(UITableView *)t viewForHeaderInSection:(NSInteger)section {
    UIView *view = [UIView new]; view.backgroundColor = AFBack();
    UILabel *name = [[UILabel alloc] initWithFrame:CGRectMake(16,6,500,36)];
    name.font = [UIFont boldSystemFontOfSize:21]; name.textColor = AFInk(); name.text = L(_rows[section][@"name"]);
    [view addSubview:name];
    return view;
}
- (void)tableView:(UITableView *)t didEndDisplayingCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)p {
    TFHomeShelf *row = (TFHomeShelf *)cell;
    if (row.name) _offsets[row.name] = @(row.strip.contentOffset.x);
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    TFHomeShelf *row = [t dequeueReusableCellWithIdentifier:@"row" forIndexPath:p];
    row.name = _rows[p.section][@"name"];
    row.cards = _rows[p.section][@"cards"];
    __weak TFHomeController *owner = self;
    row.hold = ^(NSDictionary *card) { [owner resumeMenu:card]; };
    row.open = ^(NSDictionary *card) { [owner open:card]; };
    [row.strip reloadData];
    CGFloat maxOffset = MAX(0,32+266*row.cards.count-12-t.bounds.size.width);
    row.strip.contentOffset = CGPointMake(MAX(0,MIN(maxOffset,[_offsets[row.name] doubleValue])),0);
    return row;
}
@end
