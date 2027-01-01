#import "TFBackup.h"
#import "AFUI.h"
#import "AFHistory.h"
#import "AFStream.h"

extern void TFResetLanguage(void);
extern void TFResetFilters(void);

static NSString *libraryPath(NSString *name) {
    NSString *root = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory,NSUserDomainMask,YES).firstObject;
    return [[root stringByAppendingPathComponent:@"TorrentFeed"] stringByAppendingPathComponent:name];
}
static NSString *documents(void) {
    return NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES).firstObject;
}
static NSString *safety(void) { return libraryPath(@"Before-restore.json"); }
static NSString *pending(void) { return libraryPath(@"Restore.pending"); }
static NSDictionary *preferences(void) {
    NSDictionary *all = [NSUserDefaults.standardUserDefaults persistentDomainForName:NSBundle.mainBundle.bundleIdentifier];
    NSMutableDictionary *settings = [NSMutableDictionary dictionary];
    for (NSString *key in all) if (TFBackupPreference(key)) settings[key] = all[key];
    return settings;
}
static NSDictionary *snapshot(void) {
    NSMutableDictionary *d = [AFHistory.shared.backupHistory mutableCopy];
    d[@"format"] = @"TorrentFeed";
    d[@"version"] = @1;
    d[@"created"] = NSDate.date;
    d[@"following"] = AFStore.shared.backupRows;
    d[@"settings"] = preferences();
    return d;
}
static NSDictionary *readBackup(NSString *path) {
    NSDictionary *attr = [NSFileManager.defaultManager attributesOfItemAtPath:path error:NULL];
    if (![attr.fileType isEqual:NSFileTypeRegular] || attr.fileSize>TFBackupLimit) return nil;
    return TFDecodeBackup([NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:NULL]);
}
static BOOL install(NSDictionary *d) {
    if (!d) return NO;
    NSDictionary *names = @{@"series.plist":@"following",@"history.plist":@"history",
                            @"history.plist.episodes":@"episodes",@"history.plist.files":@"files"};
    for (NSString *name in names) {
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:d[names[name]] format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
        if (![data writeToFile:libraryPath(name) atomically:YES]) return NO;
    }
    NSUserDefaults *u = NSUserDefaults.standardUserDefaults;
    NSDictionary *settings = d[@"settings"];
    for (NSString *key in preferences()) if (!settings[key]) [u removeObjectForKey:key];
    for (NSString *key in settings) [u setObject:settings[key] forKey:key];
    return [u synchronize];
}
// A crash between individual atomic writes leaves the rollback snapshot for next launch.
void TFRecoverBackup(void) {
    if (install(readBackup(pending()))) [NSFileManager.defaultManager removeItemAtPath:pending() error:NULL];
}
static BOOL restore(NSDictionary *incoming, BOOL merge) {
    NSFileManager *fm = NSFileManager.defaultManager;
    if ([fm fileExistsAtPath:pending()]) return NO;
    NSDictionary *old = snapshot();
    NSDictionary *next = merge ? TFMergeBackup(old,incoming) : incoming;
    NSData *before = TFEncodeBackup(old);
    @autoreleasepool {
        NSData *encoded = TFEncodeBackup(next);
        if (!encoded || !TFDecodeBackup(before)) return NO;
        NSDictionary *disk = [fm attributesOfFileSystemForPath:NSHomeDirectory() error:NULL];
        // Leave room for atomic writes and rollback even when replacing a larger library.
        if (disk && [disk[NSFileSystemFreeSize] unsignedLongLongValue] < 4ULL*(before.length+encoded.length)+1048576) return NO;
    }
    if (![before writeToFile:pending() atomically:YES]) return NO;
    if (![before writeToFile:safety() atomically:YES] || !install(next) || ![fm removeItemAtPath:pending() error:NULL]) {
        TFRecoverBackup();
        return NO;
    }
    [AFStore.shared reloadBackupRows:next[@"following"]];
    [AFHistory.shared reloadBackupHistory:next];
    TFResetFilters();
    TFResetLanguage();
    TFConfigureCache();
    TFConfigurePieces();
    AFSetTheme([next[@"settings"][@"theme"] integerValue]);
    return YES;
}

@interface TFBackupController : AFTableController <UIDocumentPickerDelegate>
@property(nonatomic,copy) NSString *openedPath;
@property(nonatomic,copy) NSArray *localFiles;
@end
@implementation TFBackupController
- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStyleGrouped])) self.title = L(@"Backup and restore");
    return self;
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_openedPath) {
        NSString *path = _openedPath;
        _openedPath = nil;
        [self preview:path];
    }
}
- (void)reloadFiles {
    NSMutableArray *names = [NSMutableArray array];
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:documents() error:NULL])
        if ([name.pathExtension.lowercaseString isEqual:@"json"]) [names addObject:name];
    _localFiles = [[[names sortedArrayUsingSelector:@selector(compare:)] reverseObjectEnumerator] allObjects];
    [self.tableView reloadData];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadFiles];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return _localFiles.count ? 2 : 1; }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)section {
    return section ? L(@"On this iPad") : nil;
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)section {
    if (section) return _localFiles.count;
    return [NSFileManager.defaultManager fileExistsAtPath:safety()] ? 3 : 2;
}
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)section {
    if (section) return nil;
    return L(@"Manual backups are unencrypted. They include magnet links, history and settings. Videos, subtitles and caches are excluded. One safety copy is kept before restoring.");
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    AFStyleCell(c);
    if (p.section) {
        c.textLabel.text = _localFiles[p.row];
        c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return c;
    }
    c.textLabel.text = @[L(@"Export JSON"),L(@"Import JSON"),L(@"Safety copy")][p.row];
    c.textLabel.textColor = AFTint();
    if (p.row==2) c.detailTextLabel.text = AFDateText([NSFileManager.defaultManager attributesOfItemAtPath:safety() error:NULL].fileModificationDate);
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p {
    [t deselectRowAtIndexPath:p animated:YES];
    if (p.section) { [self preview:[documents() stringByAppendingPathComponent:_localFiles[p.row]]]; return; }
    if (p.row==2) { [self preview:safety()]; return; }
    if (p.row==1) {
        UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[@"public.json",@"public.plain-text"] inMode:UIDocumentPickerModeImport];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
        return;
    }
    NSString *name = [NSString stringWithFormat:@"TorrentFeed-%.0f.json",NSDate.date.timeIntervalSince1970*1000];
    NSString *path = [documents() stringByAppendingPathComponent:name];
    NSData *data = TFEncodeBackup(snapshot());
    if (!TFDecodeBackup(data) || ![data writeToFile:path atomically:YES]) { AFToast(L(@"Backup failed. Check storage and the 8 MiB limit.")); return; }
    [self reloadFiles];
    UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:path]] applicationActivities:nil];
    sheet.popoverPresentationController.sourceView = t;
    sheet.popoverPresentationController.sourceRect = [t rectForRowAtIndexPath:p];
    [self presentViewController:sheet animated:YES completion:nil];
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentAtURL:(NSURL *)url {
    if (!url.isFileURL) return;
    if (self.presentedViewController == controller)
        [self dismissViewControllerAnimated:YES completion:^{ [self preview:url.path]; }];
    else [self preview:url.path];
}
- (void)preview:(NSString *)path {
    NSDictionary *d = readBackup(path);
    if (!d) { AFAlert(self,self.title,L(@"Invalid, incompatible or oversized JSON file (8 MiB maximum).")); return; }
    NSString *message = [NSString stringWithFormat:@"%@\n%@ · %@\n%@ · %@\n%@ · %@\n%@ · %@\n%@ · %@\n\n%@",
        AFDateText(d[@"created"]),L(@"Following"),@([d[@"following"] count]),L(@"History"),@([d[@"history"] count]),
        L(@"Episodes"),@([d[@"episodes"] count]),L(@"Recent searches"),@([d[@"settings"][@"TFRecentSearches"] count]),
        L(@"Settings"),@([d[@"settings"] count]),L(@"Merge keeps local values on conflicts. Replace overwrites your library, history and settings.")];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:path.lastPathComponent message:message preferredStyle:UIAlertControllerStyleAlert];
    for (NSNumber *choice in @[@YES,@NO]) {
        BOOL merge = choice.boolValue;
        [a addAction:[UIAlertAction actionWithTitle:merge ? L(@"Merge") : L(@"Replace") style:merge ? UIAlertActionStyleDefault : UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            if (AFStream.shared.state!=AFStreamIdle || AFStore.shared.refreshing) {
                AFToast(L(@"Stop streaming and wait for refresh to finish.")); return;
            }
            if (restore(d,merge)) AFToast(L(@"Backup restored"));
            else AFToast(L(@"Backup failed. Check storage and the 8 MiB limit."));
        }]];
    }
    [a addAction:[UIAlertAction actionWithTitle:L(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    AFPresent(self,a);
}
@end

UIViewController *TFBackupScreen(void) { return [TFBackupController new]; }
void TFOpenBackup(NSURL *url) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (AFTabs().presentedViewController) { AFToast(L(@"Stop streaming and wait for refresh to finish.")); return; }
        AFSelectTab(AFTabSettings);
        UINavigationController *nav = (UINavigationController *)AFTabs().selectedViewController;
        [nav popToRootViewControllerAnimated:NO];
        TFBackupController *controller = [TFBackupController new];
        controller.openedPath = url.path;
        [nav pushViewController:controller animated:YES];
    });
}
