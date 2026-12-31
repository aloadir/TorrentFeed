#import "AFUI.h"
#import "TFProvider.h"

enum { SecTheme, SecCheck, SecStream, SecConnection, SecAbout, SecCount };

@implementation AFSettingsController { UISwitch *_auto; NSString *_report; BOOL _busy; }
- (instancetype)init { if ((self = [super initWithStyle:UITableViewStyleGrouped])) self.title = @"Settings"; return self; }
- (void)viewDidLoad {
    [super viewDidLoad];
    NSUserDefaults *u = [NSUserDefaults standardUserDefaults];
    _auto = [UISwitch new]; _auto.onTintColor = AFFill();
    _auto.on = ![u objectForKey:@"autoRefresh"] || [u boolForKey:@"autoRefresh"];
    [_auto addTarget:self action:@selector(flip) forControlEvents:UIControlEventValueChanged];
}
- (void)flip { [[NSUserDefaults standardUserDefaults] setBool:_auto.on forKey:@"autoRefresh"]; }
- (void)viewWillAppear:(BOOL)a { [super viewWillAppear:a]; [self.tableView reloadData]; }
- (void)begin:(NSString *)t { _busy = YES; _report = t; [self.tableView reloadData]; }
- (void)finish:(NSMutableArray *)l start:(NSDate *)start error:(NSError *)e {
    if (e) {
        NSError *under = e.userInfo[NSUnderlyingErrorKey];
        [l addObject:[NSString stringWithFormat:@"Error code: %@ %ld%@", e.domain, (long)e.code, under ? [NSString stringWithFormat:@" / %@ %ld", under.domain, (long)under.code] : @""]];
    }
    NSDate *now = [NSDate date];
    [l addObject:[NSString stringWithFormat:@"Time taken: %.1f s", [now timeIntervalSinceDate:start]]];
    [l addObject:[NSString stringWithFormat:@"TorrentFeed %@, iOS %@, iPad date %@, zone %@ (UTC %+.1f)", [NSBundle mainBundle].infoDictionary[@"CFBundleShortVersionString"],
        [UIDevice currentDevice].systemVersion, [NSDateFormatter localizedStringFromDate:now dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle],
        [NSTimeZone localTimeZone].name, [[NSTimeZone localTimeZone] secondsFromGMT] / 3600.0]];
    _report = [l componentsJoinedByString:@"\n"]; _busy = NO;
    [self.tableView reloadData];
}
- (void)testNyaa {
    if (_busy) return;
    [self begin:@"Connecting to nyaa.si…"];
    AFClient *c = [AFClient shared];
    NSDate *start = [NSDate date];
    [[TFProviderManager shared] search:@"1080p" sourceIDs:@[@"nyaa"] options:@{}
                            completion:^(NSArray *items, NSError *e, NSDictionary *responses) {
        TFResponse *result = responses[@"nyaa"];
        NSMutableArray *l = [NSMutableArray array];
        [l addObject:items ? @"It works: the app can read Nyaa's feed." : [@"It failed: " stringByAppendingString:AFExplain(e)]];
        [l addObject:[@"Certificate: " stringByAppendingString:[c certificateNoteFor:@"nyaa.si"]]];
        [l addObject:result.status ? [NSString stringWithFormat:@"Answer: HTTP %ld, %@, %lu bytes", (long)result.status, result.mimeType ?: @"no type", (unsigned long)result.bytes] : @"Answer: none"];
        if (items) [l addObject:[NSString stringWithFormat:@"Entries read: %lu, newest %@", (unsigned long)items.count, AFDateText([items.firstObject date])]];
        [self finish:l start:start error:e];
    }];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return SecCount; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return s == SecTheme ? 3 : s == SecConnection ? (_report ? (_busy ? 2 : 3) : 1) : 1; }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s { return @[ @"Appearance", @"Checking for releases", @"Stream", @"Connection", @"About" ][s]; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    return @[ @"Small iOS pop-ups, such as the category menu, stay light in every mode.",
              @"Checks each saved search when you open the app, at most once every 15 minutes. Pull down on the list to check at any time.",
              @"What the Stream tab did, in this session and the one before. It helps to find out why a video stopped or didn't open.",
              @"If something doesn't load, run the test and copy the report.", @"" ][s];
}
- (NSDictionary *)reportFont { return @{ NSFontAttributeName: [UIFont systemFontOfSize:15] }; }
- (CGFloat)tableView:(UITableView *)t heightForRowAtIndexPath:(NSIndexPath *)p {
    if (p.section == SecConnection && p.row == 1) return ceil([_report boundingRectWithSize:CGSizeMake(t.bounds.size.width - 48, 2000)
        options:NSStringDrawingUsesLineFragmentOrigin attributes:[self reportFont] context:nil].size.height) + 32;
    return 50;
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    AFStyleCell(c);
    if (p.section == SecTheme) {
        c.textLabel.text = @[ @"Light", @"Dark gray", @"Black" ][p.row]; c.tintColor = AFTint();
        c.accessoryType = p.row == AFCurrentTheme() ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    }
    else if (p.section == SecCheck) { c.textLabel.text = @"Check when the app opens"; c.accessoryView = _auto; c.selectionStyle = UITableViewCellSelectionStyleNone; }
    else if (p.section == SecStream) { c.textLabel.text = @"Log"; c.accessoryType = UITableViewCellAccessoryDisclosureIndicator; }
    else if (p.section == SecAbout) { c.textLabel.text = @"TorrentFeed"; c.detailTextLabel.text = [@"Version " stringByAppendingString:[NSBundle mainBundle].infoDictionary[@"CFBundleShortVersionString"] ?: @"?"]; c.selectionStyle = UITableViewCellSelectionStyleNone; }
    else if (p.row == 1) {
        c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        AFStyleCell(c);
        c.textLabel.text = _report; c.textLabel.numberOfLines = 0; c.textLabel.font = [self reportFont][NSFontAttributeName];
        c.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        c.textLabel.text = @[ @"Test the connection to Nyaa", @"", @"Copy report" ][p.row];
        c.textLabel.textColor = _busy ? AFSoft() : AFTint();
    }
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p {
    [t deselectRowAtIndexPath:p animated:YES];
    if (p.section == SecTheme) {
        // Afterwards, because this rebuilds the screen that is handling the tap.
        if (p.row != AFCurrentTheme()) dispatch_async(dispatch_get_main_queue(), ^{ AFSetTheme(p.row); });
        return;
    }
    if (p.section == SecStream) { [self.navigationController pushViewController:[AFLogController new] animated:YES]; return; }
    if (p.section != SecConnection) return;
    if (p.row == 0) [self testNyaa];
    else if (p.row == 2) { [UIPasteboard generalPasteboard].string = _report; AFToast(@"Report copied"); }
}
@end
