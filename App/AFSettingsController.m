#import "TFBackup.h"
#import "AFStream.h"
#import "AFUI.h"
#import "TFProvider.h"

enum { SecTheme, SecCheck, SecStream, SecSources, SecDiagnostics, SecConnection, SecCache, SecPieces, SecBackup, SecAbout, SecCount };

@implementation AFSettingsController { UISwitch *_auto; NSString *_report; BOOL _busy; }
- (instancetype)init { if ((self = [super initWithStyle:UITableViewStyleGrouped])) self.title = L(@"Settings"); return self; }
- (void)viewDidLoad {
    [super viewDidLoad];
    NSUserDefaults *u = [NSUserDefaults standardUserDefaults];
    _auto = [UISwitch new]; _auto.onTintColor = AFFill();
    _auto.on = ![u objectForKey:@"autoRefresh"] || [u boolForKey:@"autoRefresh"];
    [_auto addTarget:self action:@selector(flip) forControlEvents:UIControlEventValueChanged];
}
- (void)changePlayer:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:@"nativePlayerControls"];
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
- (void)toggleSource:(UISwitch *)sender {
    TFProviderManager *manager = [TFProviderManager shared];
    id<TFProvider> provider = manager.providers[sender.tag];
    [manager.sources setEnabled:sender.on source:provider.identifier];
    if (!_busy) _report = nil;
    [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:SecConnection] withRowAnimation:UITableViewRowAnimationNone];
}
- (NSInteger)sourceCount { return [TFProviderManager shared].providers.count; }
- (void)testSource:(id<TFProvider>)provider {
    if (_busy) return;
    if (![[TFProviderManager shared].sources.enabledIDs containsObject:provider.identifier]) {
        AFToast(L(@"Enable this source first.")); return;
    }
    [self begin:[NSString stringWithFormat:L(@"Connecting to %@…"), provider.host]];
    AFClient *c = [AFClient shared];
    NSDate *start = [NSDate date];
    [[TFProviderManager shared] search:provider.testQuery sourceIDs:@[provider.identifier] options:@{}
                            completion:^(NSArray *items, NSError *e, NSDictionary *responses) {
        TFResponse *result = responses[provider.identifier];
        NSMutableArray *l = [NSMutableArray array];
        [l addObject:provider.name];
        [l addObject:result.host ?: provider.host];
        if ([provider.identifier isEqual:@"eztv"]) [l addObject:[@"TVmaze certificate: " stringByAppendingString:[c certificateNoteFor:@"api.tvmaze.com"]]];
        [l addObject:items ? @"Connection and search succeeded." : [@"It failed: " stringByAppendingString:AFExplain(e)]];
        [l addObject:[@"Certificate: " stringByAppendingString:[c certificateNoteFor:result.host ?: provider.host]]];
        [l addObject:result.status ? [NSString stringWithFormat:@"Answer: HTTP %ld, %@, %lu bytes", (long)result.status, result.mimeType ?: @"no type", (unsigned long)result.bytes] : @"Answer: none"];
        if (items) [l addObject:[NSString stringWithFormat:@"Entries read: %lu, newest %@", (unsigned long)result.items.count, AFDateText([items.firstObject date])]];
        [self finish:l start:start error:e];
    }];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return SecCount; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {
    if (s == SecStream) return 3;
    if (s == SecCache) return 6;
    if (s == SecPieces) return 3;
    if (s == SecSources) return self.sourceCount;
    if (s == SecConnection) return self.sourceCount + (_report ? (_busy ? 1 : 2) : 0);
    return s == SecTheme ? 2 : 1;
}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s { return @[ L(@"Appearance"), L(@"Checking for releases"), L(@"Stream"), L(@"Sources"), L(@"Automatic tests"), L(@"Connection"), L(@"Storage and cache"), L(@"Video piece cache"), L(@"Backup and restore"), L(@"About") ][s]; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    return @[ L(@"Small iOS pop-ups, such as the category menu, stay light in every mode."),
              L(@"Checks each saved search when you open the app, at most once every 15 minutes. Pull down on the list to check at any time."),
              L(@"TorrentFeed puts the seek bar below the playback buttons. Enable native controls to use the iOS layout the next time you open a video. Startup strategy applies to the next video. Presets adapt to the connection. Custom keeps your target fixed."),
              L(@"Disabled sources are excluded from searches and refreshes. Saved results and history stay on this iPad. EZTV uses TVmaze (tvmaze.com) for show IDs. Enter an IMDb ID to skip that lookup."),
              L(@"Run all tests enabled sources, duplicate handling, advanced filters and release grouping. No video downloads or playback."),
              L(@"If something doesn't load, run the test and copy the report."),
              L(@"The shared limit includes metadata, indexes and connection data. Public peer addresses expire after 6 hours, DHT nodes and tracker preferences after 24 hours. Turn off Remember peer connections to erase connection data. Clearing this cache keeps Following, file lists, History and watched status. Active playback can finish reading its open index."),
              L(@"For Following only. Keeps opening pieces and about one minute near your playback position when available. Removing the last matching follow removes its pieces. Tap usage to refresh. Clearing these pieces keeps video indexes, History and watched status."), @"", @"" ][s];
}
- (NSDictionary *)reportFont { return @{ NSFontAttributeName: [UIFont systemFontOfSize:15] }; }
- (CGFloat)tableView:(UITableView *)t heightForRowAtIndexPath:(NSIndexPath *)p {
    if (p.section == SecConnection && p.row == self.sourceCount) return ceil([_report boundingRectWithSize:CGSizeMake(t.bounds.size.width - 48, 2000)
        options:NSStringDrawingUsesLineFragmentOrigin attributes:[self reportFont] context:nil].size.height) + 32;
    return 50;
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    AFStyleCell(c);
    if (p.section == SecCache || p.section == SecPieces) {
        BOOL video = p.section == SecPieces;
        NSInteger row = video ? p.row+3 : p.row;
        c.textLabel.text = video ? @[L(@"Maximum video cache size"),L(@"Video cache usage"),L(@"Clear video cache")][p.row] : @[L(@"Cache torrent metadata"),L(@"Cache video indexes"),L(@"Remember peer connections"),L(@"Maximum index cache size"),L(@"Index cache usage"),L(@"Clear index cache")][p.row];
        if (row < 3) {
            UISwitch *toggle = [UISwitch new]; toggle.tag = p.row;
            toggle.onTintColor = AFFill();
            toggle.on = TFCacheEnabled(@[@"cacheMetadata",@"cacheIndexes",@"cacheDiscovery"][p.row]);
            [toggle addTarget:self action:@selector(cacheSwitched:) forControlEvents:UIControlEventValueChanged];
            c.accessoryView = toggle; c.selectionStyle = UITableViewCellSelectionStyleNone;
        } else if (row == 3) {
            c.detailTextLabel.text = [NSString stringWithFormat:@"%@ MB",@(video ? TFPieceLimit() : TFCacheLimit())];
            c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else if (row == 4) {
            long long bytes = video ? TFPieceUsage() : TFCacheUsage();
            c.detailTextLabel.text = bytes < 100000 ? [NSString stringWithFormat:@"%lld bytes",bytes] :
                [NSString stringWithFormat:@"%@ MB",TFNumber(bytes/1000000.0,1)];
            c.selectionStyle = UITableViewCellSelectionStyleNone;
        } else c.textLabel.textColor = AFRed();
        return c;
    }
    if (p.section == SecTheme) {
        c.textLabel.text = p.row ? L(@"Language") : L(@"Theme and accent");
        c.detailTextLabel.text = p.row ? TFInterfaceNames()[TFInterfaceIndex()] : @[L(@"Light"),L(@"Dark gray"),L(@"Black")][AFCurrentTheme()];
        c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    else if (p.section == SecCheck) { c.textLabel.text = L(@"Check when the app opens"); c.accessoryView = _auto; c.selectionStyle = UITableViewCellSelectionStyleNone; }
    else if (p.section == SecStream && p.row == 0) {
        c.textLabel.text = L(@"Use native player controls");
        UISwitch *toggle = [UISwitch new];
        toggle.onTintColor = AFFill();
        toggle.on = [[NSUserDefaults standardUserDefaults] boolForKey:@"nativePlayerControls"];
        [toggle addTarget:self action:@selector(changePlayer:) forControlEvents:UIControlEventValueChanged];
        c.accessoryView = toggle;
        c.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    else if (p.section == SecStream && p.row == 1) {
        c.textLabel.text = L(@"Startup strategy");
        c.detailTextLabel.text = [self bufferOptions][TFBufferMode()];
        c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    else if (p.section == SecStream) { c.textLabel.text = L(@"Log"); c.accessoryType = UITableViewCellAccessoryDisclosureIndicator; }
    else if (p.section == SecDiagnostics) { c.textLabel.text = L(@"Source diagnostics"); c.accessoryType = UITableViewCellAccessoryDisclosureIndicator; }
    else if (p.section == SecBackup) { c.textLabel.text = L(@"Manage backups"); c.accessoryType = UITableViewCellAccessoryDisclosureIndicator; }
    else if (p.section == SecAbout) { c.textLabel.text = @"TorrentFeed"; c.detailTextLabel.text = [[L(@"Version") stringByAppendingString:@" "] stringByAppendingString:[NSBundle mainBundle].infoDictionary[@"CFBundleShortVersionString"] ?: @"?"]; c.selectionStyle = UITableViewCellSelectionStyleNone; }
    else if (p.section == SecSources) {
        TFProviderManager *manager = [TFProviderManager shared];
        id<TFProvider> provider = manager.providers[p.row];
        UISwitch *toggle = [UISwitch new];
        toggle.tag = p.row;
        toggle.onTintColor = AFFill();
        toggle.on = [manager.sources.enabledIDs containsObject:provider.identifier];
        toggle.accessibilityLabel = provider.name;
        [toggle addTarget:self action:@selector(toggleSource:) forControlEvents:UIControlEventValueChanged];
        c.textLabel.text = provider.name;
        c.detailTextLabel.text = [provider.host stringByAppendingString:@"\u00a0\u00a0\u00a0"];
        c.accessoryView = toggle;
        c.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    else if (p.row == self.sourceCount) {
        c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        AFStyleCell(c);
        c.textLabel.text = _report; c.textLabel.numberOfLines = 0; c.textLabel.font = [self reportFont][NSFontAttributeName];
        c.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        BOOL available = !_busy;
        if (p.row < self.sourceCount) {
            id<TFProvider> provider = [TFProviderManager shared].providers[p.row];
            c.textLabel.text = [NSString stringWithFormat:L(@"Test the connection to %@"), provider.name];
            available = available && [[TFProviderManager shared].sources.enabledIDs containsObject:provider.identifier];
        } else c.textLabel.text = L(@"Copy report");
        c.textLabel.textColor = available ? AFTint() : AFSoft();
    }
    return c;
}
- (NSArray *)bufferOptions {
    return @[L(@"Balanced · 10 s"), L(@"Fast · 5 s"), L(@"Stable · 20 s"),
             [NSString stringWithFormat:L(@"Custom · %@ s"),@(TFBufferSeconds())]];
}
- (void)chooseBuffer {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:L(@"Startup strategy")
        message:L(@"Fast can start sooner. Stable buffers more to reduce pauses. For a fixed target, enter 3 to 60 seconds and tap Use custom.")
        preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.keyboardType = UIKeyboardTypeNumberPad;
        field.accessibilityLabel = L(@"Custom buffer in seconds");
        field.text = [@(TFBufferSeconds()) stringValue];
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    UITextField *field = a.textFields.firstObject;
    NSArray *options = [self bufferOptions];
    for (NSInteger mode = 0; mode < 4; ++mode) {
        NSString *title = mode == 3 ? L(@"Use custom") : options[mode];
        [a addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
            if (mode == 3) {
                NSInteger seconds = field.text.integerValue;
                if (seconds < 3 || seconds > 60 || [field.text rangeOfCharacterFromSet:[NSCharacterSet decimalDigitCharacterSet].invertedSet].location != NSNotFound) {
                    AFToast(L(@"Strategy unchanged. Enter 3 to 60 whole seconds.")); return;
                }
                [defaults setInteger:seconds forKey:@"bufferSeconds"];
            }
            [defaults setInteger:mode forKey:@"bufferMode"];
            [self.tableView reloadData];
        }]];
    }
    [a addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    AFPresent(self,a);
}
- (void)cacheSwitched:(UISwitch *)toggle {
    [[NSUserDefaults standardUserDefaults] setBool:toggle.on forKey:@[@"cacheMetadata",@"cacheIndexes",@"cacheDiscovery"][toggle.tag]];
    TFConfigureCache();
    [self.tableView reloadData];
}
- (void)cacheAction:(NSInteger)row video:(BOOL)video {
    if (row < 3) return;
    if (row == 4) { [self.tableView reloadData]; return; }
    BOOL clear = row == 5;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:clear ? (video ? L(@"Clear video cache?") : L(@"Clear index cache?")) : (video ? L(@"Maximum video cache size") : L(@"Maximum index cache size"))
        message:clear ? (video ? L(@"Remove saved video pieces? Indexes, Following and History are kept.") : L(@"This removes metadata, indexes and connection data. Saved video pieces are kept.")) : L(@"Enter a limit between 25 and 2000 MB. Reducing the limit removes older entries.")
        preferredStyle:UIAlertControllerStyleAlert];
    if (!clear) [a addTextFieldWithConfigurationHandler:^(UITextField *f) {
        f.keyboardType = UIKeyboardTypeNumberPad;
        f.text = [@(video ? TFPieceLimit() : TFCacheLimit()) stringValue];
    }];
    UITextField *field = a.textFields.firstObject;
    [a addAction:[UIAlertAction actionWithTitle:clear ? L(@"Clear") : L(@"Apply") style:clear ? UIAlertActionStyleDestructive : UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        if (clear) { if (video) TFClearPieces(); else TFClearCache(); }
        else {
            NSInteger limit = field.text.integerValue;
            if (limit < 25 || limit > 2000 || [field.text rangeOfCharacterFromSet:[NSCharacterSet decimalDigitCharacterSet].invertedSet].location != NSNotFound) {
                AFToast(L(@"Limit unchanged. Enter 25 to 2000 MB.")); return;
            }
            [[NSUserDefaults standardUserDefaults] setInteger:limit forKey:video ? @"pieceLimitMB" : @"cacheLimitMB"];
            if (video) TFConfigurePieces(); else TFConfigureCache();
        }
        [self.tableView reloadData];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    AFPresent(self,a);
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p {
    [t deselectRowAtIndexPath:p animated:YES];
    if (p.section == SecCache) { [self cacheAction:p.row video:NO]; return; }
    if (p.section == SecPieces) { [self cacheAction:p.row+3 video:YES]; return; }
    if (p.section == SecTheme) {
        if (!p.row) [self.navigationController pushViewController:TFAppearance() animated:YES];
        else {
            UIAlertController *menu = [UIAlertController alertControllerWithTitle:L(@"Language") message:nil preferredStyle:UIAlertControllerStyleAlert];
            [TFInterfaceNames() enumerateObjectsUsingBlock:^(NSString *name, NSUInteger i, BOOL *stop) {
                [menu addAction:[UIAlertAction actionWithTitle:name style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                    TFSetLanguage(i); AFSetTheme(AFCurrentTheme());
                }]];
            }];
            [menu addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
            AFPresent(self,menu);
        }
        return;
    }
    if (p.section == SecStream && p.row == 1) { [self chooseBuffer]; return; }
    if (p.section == SecStream && p.row == 2) { [self.navigationController pushViewController:[AFLogController new] animated:YES]; return; }
    if (p.section == SecBackup) { [self.navigationController pushViewController:TFBackupScreen() animated:YES]; return; }
    if (p.section == SecDiagnostics) { [self.navigationController pushViewController:[TFDiagnosticsController new] animated:YES]; return; }
    if (p.section != SecConnection) return;
    if (p.row < self.sourceCount) [self testSource:[TFProviderManager shared].providers[p.row]];
    else if (p.row == self.sourceCount + 1) { [UIPasteboard generalPasteboard].string = _report; AFToast(L(@"Report copied")); }
}
@end
