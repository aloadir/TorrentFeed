#import "AFUI.h"

NSString *AFFilterTitle(NSInteger n) { return n ? [NSString stringWithFormat:L(@"Filter (%ld on)"), (long)n] : L(@"Filter"); }
void AFShowPanel(UIViewController *vc, UIViewController *panel, UIBarButtonItem *from) {
    if (vc.presentedViewController) return;
    UINavigationController *n = [[UINavigationController alloc] initWithRootViewController:panel];
    n.navigationBar.barStyle = AFBarStyle();
    n.modalPresentationStyle = UIModalPresentationPopover;
    n.preferredContentSize = CGSizeMake(380, 620);
    n.popoverPresentationController.barButtonItem = from;
    n.popoverPresentationController.backgroundColor = AFBar();
    [vc presentViewController:n animated:YES completion:nil];
}
UIView *AFCountHeader(NSString *text, CGFloat width) {
    UIView *v = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 34)];
    v.backgroundColor = AFHead();
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(16, 0, width - 32, 34)];
    l.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    l.text = text; l.font = [UIFont systemFontOfSize:14]; l.textColor = AFSoft();
    l.adjustsFontSizeToFitWidth = YES; l.minimumScaleFactor = 0.8;
    [v addSubview:l];
    return v;
}

static NSString *const CategoryKey = @"searchNyaaCategory";
NSString *TFSearchCategory(void) {
    NSString *c = [[NSUserDefaults standardUserDefaults] stringForKey:CategoryKey];
    return c && [AFCategoryCodes() containsObject:c] ? c : @"0_0";
}

static NSMutableDictionary *all;
void TFResetFilters(void) { all = nil; }
@implementation AFItemFilterController { AFItemFilter *_f; NSString *_name; void (^_changed)(void); UISwitch *_dead; }
// The order and the 0 seeders switch are remembered; the time interval lasts until the app closes.
+ (AFItemFilter *)filterNamed:(NSString *)name {
    if (!all) all = [NSMutableDictionary dictionary];
    AFItemFilter *f = all[name];
    if (!f) {
        NSUserDefaults *u = [NSUserDefaults standardUserDefaults];
        f = [AFItemFilter new];
        NSInteger o = [u integerForKey:[name stringByAppendingString:@"Order"]];
        f.order = o >= 0 && o < AFOrderCount ? o : AFOrderNewest;
        f.hideDead = [u boolForKey:[name stringByAppendingString:@"HideDead"]];
        f.advanced = [u dictionaryForKey:[name stringByAppendingString:@"Advanced"]];
        all[name] = f;
    }
    return f;
}
- (instancetype)initWithName:(NSString *)name changed:(void (^)(void))changed {
    if ((self = [super initWithStyle:UITableViewStyleGrouped])) {
        self.title = L(@"Filter"); _name = name; _f = [AFItemFilterController filterNamed:name]; _changed = [changed copy];
    }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    _dead = [UISwitch new]; _dead.on = _f.hideDead; _dead.onTintColor = AFFill();
    [_dead addTarget:self action:@selector(flipped) forControlEvents:UIControlEventValueChanged];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:L(@"Clear all") style:UIBarButtonItemStylePlain target:self action:@selector(clear)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(done)];
}
- (void)done { [self.navigationController.presentingViewController dismissViewControllerAnimated:YES completion:nil]; }
- (void)save {
    NSUserDefaults *u = [NSUserDefaults standardUserDefaults];
    [u setInteger:_f.order forKey:[_name stringByAppendingString:@"Order"]];
    [u setBool:_f.hideDead forKey:[_name stringByAppendingString:@"HideDead"]];
    [u setObject:_f.advanced ?: @{} forKey:[_name stringByAppendingString:@"Advanced"]];
    _changed();
}
- (void)flipped { _f.hideDead = _dead.on; [self save]; }
- (void)clear {
    if ([_name isEqualToString:@"search"]) [[NSUserDefaults standardUserDefaults] removeObjectForKey:CategoryKey];
    _f.order = AFOrderNewest; _f.span = 0; _f.hideDead = NO; _f.advanced = nil;
    [_dead setOn:NO animated:YES]; [self marks]; [self save];
}
- (NSArray *)fields {
    return @[@"resolution",@"codec",@"type",@"scope",@"language",@"dual",@"compatible",@"season",@"episode",@"year",@"min",@"max",@"seeders"];
}
- (NSString *)label:(NSString *)key {
    return @{@"resolution":L(@"Resolution"),@"codec":L(@"Video codec"),@"type":L(@"Content"), @"scope":L(@"Separate episodes/seasons"),
        @"language":L(@"Language tag"),@"dual":L(@"Dual audio only"),@"compatible":L(@"iPad 2 compatibility"),
        @"season":L(@"Season"),@"episode":L(@"Episode"),@"year":L(@"Release year"),@"min":L(@"Minimum size"),@"max":L(@"Maximum size"),
        @"seeders":L(@"Minimum seeders")}[key];
}
- (NSArray *)choices:(NSString *)key {
    return @{@"resolution":@[@"480p",@"720p",@"1080p",@"2160p"],
        @"codec":@[@"H.264",@"H.265",@"AV1"], @"type":@[@"Movies",@"Series",@"Anime"],
        @"scope":@[@"Episodes",@"Seasons"], @"language":TFLanguageChoices()}[key];
}
- (void)setValueForFilter:(NSString *)key value:(id)value {
    NSMutableDictionary *d = [_f.advanced mutableCopy] ?: [NSMutableDictionary new];
    if (value) d[key] = value;
    else [d removeObjectForKey:key];
    _f.advanced = d;
    [self.tableView reloadData];
    [self save];
}
- (void)numberFor:(NSString *)key {
    BOOL size = [key isEqual:@"min"] || [key isEqual:@"max"];
    NSInteger low = [key isEqual:@"season"] || [key isEqual:@"episode"] ? 0 : 1;
    NSInteger high = size ? 10000000 : 999999;
    if ([key isEqual:@"year"]) { low = 1888; high = 2100; }
    if ([key isEqual:@"min"] && _f.advanced[@"max"]) high = [_f.advanced[@"max"] integerValue];
    if ([key isEqual:@"max"] && _f.advanced[@"min"]) low = [_f.advanced[@"min"] integerValue];
    NSString *note = [NSString stringWithFormat:L(@"Whole number from %ld to %ld%@. Leave blank for Any."),
        (long)low, (long)high, size ? @" MiB (1024 MiB = 1 GiB)" : @""];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:[self label:key] message:note preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.keyboardType = UIKeyboardTypeNumberPad;
        field.placeholder = L(@"Any");
        field.text = [self->_f.advanced[key] stringValue];
        field.clearButtonMode = UITextFieldViewModeAlways;
    }];
    UITextField *field = a.textFields.firstObject;
    [a addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:L(@"Apply") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *s = [field.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (s.length && (s.length > 8 || [s rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789"] invertedSet]].location != NSNotFound ||
            s.integerValue < low || s.integerValue > high)) {
            AFToast(note); return;
        }
        [self setValueForFilter:key value:s.length ? @(s.integerValue) : nil];
    }]];
    AFPresent(self,a);
}
- (BOOL)on:(NSIndexPath *)p {
    if (!p.section) return _f.order == p.row;
    if (p.section == 2) return _f.span == p.row;
    return p.section == 3 && [TFSearchCategory() isEqualToString:AFCategoryCodes()[p.row]];
}
- (void)marks { [self.tableView reloadData]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return [_name isEqualToString:@"search"] ? 4 : 3; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {
    return s == 0 ? AFOrderCount : s == 1 ? self.fields.count+1 : s == 2 ? AFSpanCount : AFCategoryCodes().count;
}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s {
    return @[ L(@"Order"), L(@"Advanced filters"), L(@"Uploaded"), L(@"Nyaa category") ][s];
}
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    if (s == 1) return L(@"Title and source tags can be incomplete. Languages may describe subtitles. The iPad 2 filter hides likely incompatible formats but cannot guarantee playback. Sizes use 1024 MiB per GiB.");
    return s == 2 ? L(@"These options apply to the results returned by the selected sources.") : nil;
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    AFStyleCell(c);
    c.tintColor = AFTint();
    if (p.section == 1) {
        if (p.row == (NSInteger)self.fields.count) {
            c.textLabel.text = L(@"Hide 0 seeders");
            c.accessoryView = _dead;
            c.selectionStyle = UITableViewCellSelectionStyleNone;
            return c;
        }
        NSString *key = self.fields[p.row];
        id value = _f.advanced[key];
        c.textLabel.text = [self label:key];
        c.textLabel.adjustsFontSizeToFitWidth = YES;
        c.textLabel.minimumScaleFactor = 0.75;
        if ([key isEqual:@"dual"] || [key isEqual:@"compatible"]) {
            c.accessoryType = value ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
            c.detailTextLabel.text = value ? L(@"On") : L(@"Off");
        } else {
            c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            NSString *units = [key isEqual:@"min"] || [key isEqual:@"max"] ? @" MiB" : @"";
            c.detailTextLabel.text = value ? [NSString stringWithFormat:@"%@%@", [value isKindOfClass:NSString.class] ? L(value) : value, units] : ([key isEqual:@"scope"] ? L(@"All") : L(@"Any"));
        }
        if (value) c.detailTextLabel.textColor = AFTint();
        return c;
    }
    c.textLabel.text = p.section == 0 ? L(AFOrderName(p.row)) : p.section == 2 ? L(AFSpanName(p.row)) : AFCategoryName(AFCategoryCodes()[p.row]);
    c.accessoryType = [self on:p] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p {
    [t deselectRowAtIndexPath:p animated:YES];
    if (p.section == 1) {
        if (p.row == (NSInteger)self.fields.count) return;
        NSString *key = self.fields[p.row];
        NSArray *values = [self choices:key];
        if (values) {
            AFSheet(self,[t cellForRowAtIndexPath:p],[self label:key],[@[([key isEqual:@"scope"] ? L(@"All") : L(@"Any"))] arrayByAddingObjectsFromArray:values],^(NSInteger i) {
                [self setValueForFilter:key value:i ? values[i-1] : nil];
            });
        } else if ([key isEqual:@"dual"] || [key isEqual:@"compatible"]) {
            [self setValueForFilter:key value:_f.advanced[key] ? nil : ([key isEqual:@"dual"] ? @"Dual audio" : @"On")];
        } else [self numberFor:key];
        return;
    }
    if (!p.section) _f.order = p.row;
    else if (p.section == 2) _f.span = p.row;
    else [[NSUserDefaults standardUserDefaults] setObject:AFCategoryCodes()[p.row] forKey:CategoryKey];
    [self marks]; [self save];
}
@end
