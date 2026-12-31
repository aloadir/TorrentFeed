#import "AFUI.h"
#import "TFProvider.h"

@implementation TFDiagnosticsController {
    UITextView *_view;
    UIBarButtonItem *_run, *_copy, *_export;
    NSString *_path;
    NSMutableString *_log;
    NSMutableDictionary *_counts;
    TFSearchCoordinator *_task;
    NSUInteger _next, _generation;
    BOOL _running, _heldAwake, _saved;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Source diagnostics";
    _view = [[UITextView alloc] initWithFrame:self.view.bounds];
    _view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _view.editable = NO;
    _view.backgroundColor = AFBack();
    _view.textColor = AFInk();
    _view.font = [UIFont systemFontOfSize:16];
    _view.textContainerInset = UIEdgeInsetsMake(16,16,16,16);
    [self.view addSubview:_view];
    _run = [[UIBarButtonItem alloc] initWithTitle:@"Run all" style:UIBarButtonItemStyleDone target:self action:@selector(toggle)];
    _copy = [[UIBarButtonItem alloc] initWithTitle:@"Copy" style:UIBarButtonItemStylePlain target:self action:@selector(copyReport)];
    _export = [[UIBarButtonItem alloc] initWithTitle:@"Export" style:UIBarButtonItemStylePlain target:self action:@selector(exportReport)];
    self.navigationItem.rightBarButtonItems = @[_run,_export,_copy];
    _path = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject
        stringByAppendingPathComponent:@"TorrentFeed-diagnostics.txt"];
    _log = [NSMutableString stringWithContentsOfFile:_path encoding:NSUTF8StringEncoding error:nil];
    _saved = _log.length > 0;
    _export.enabled = _copy.enabled = _saved;
    _view.text = _saved ? _log : @"Tap Run all to search every enabled source with built-in queries. Keep this screen open.\n\nThe latest report replaces the previous one. It contains technical details and result counts. Your searches, history and magnet links are excluded. No videos are downloaded.";
}
- (void)releaseScreen {
    if (_heldAwake) UIApplication.sharedApplication.idleTimerDisabled = NO;
    _heldAwake = NO;
}
- (void)dealloc { [_task cancel]; [self releaseScreen]; }
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (_running && !self.navigationController) [self finish:@"Cancelled"];
}
- (void)show:(NSString *)status {
    NSString *text = [NSString stringWithFormat:@"%@\n%@", _log, status];
    _saved = [text writeToFile:_path atomically:YES encoding:NSUTF8StringEncoding error:nil];
    _view.text = text;
    _copy.enabled = !_running;
    _export.enabled = !_running && _saved;
    [_view scrollRangeToVisible:NSMakeRange(text.length-1,1)];
    if (!_running && !_saved) AFToast(@"Could not save the report. Use Copy.");
}
- (void)finish:(NSString *)state {
    _generation++;
    [_task cancel];
    _task = nil;
    _running = NO;
    [self releaseScreen];
    _run.title = @"Run all";
    [self show:[NSString stringWithFormat:@"%@ | PASS %@ | PARTIAL %@ | EMPTY %@ | FAIL %@ | SKIP %@",
        state, _counts[@"PASS"] ?: @0, _counts[@"PARTIAL"] ?: @0, _counts[@"EMPTY"] ?: @0,
        _counts[@"FAIL"] ?: @0, _counts[@"SKIP"] ?: @0]];
}
- (void)toggle {
    if (_running) { [self finish:@"Cancelled"]; return; }
    _running = YES;
    _heldAwake = !UIApplication.sharedApplication.idleTimerDisabled;
    if (_heldAwake) UIApplication.sharedApplication.idleTimerDisabled = YES;
    _run.title = @"Cancel";
    _next = 0;
    _counts = [NSMutableDictionary new];
    _log = [NSMutableString stringWithFormat:@"TorrentFeed %@ | iOS %@ | %@\nSource diagnostics • built-in queries only\n\n",
        [NSBundle mainBundle].infoDictionary[@"CFBundleShortVersionString"], UIDevice.currentDevice.systemVersion, [NSDate date]];
    [self nextSource];
}
- (void)countOutcome:(NSString *)outcome {
    _counts[outcome] = @([_counts[outcome] integerValue] + 1);
}
- (void)nextSource {
    TFProviderManager *manager = [TFProviderManager shared];
    if (_next >= manager.providers.count) { [self finish:@"Finished"]; return; }
    id<TFProvider> p = manager.providers[_next++];
    if (![manager.sources.enabledIDs containsObject:p.identifier]) {
        [self countOutcome:@"SKIP"];
        [_log appendFormat:@"SKIP %@ (disabled)\n\n", p.name];
        [self nextSource];
        return;
    }
    [self show:[NSString stringWithFormat:@"Testing %@/%@ — %@…", @(_next), @(manager.providers.count), p.name]];
    NSTimeInterval start = NSProcessInfo.processInfo.systemUptime;
    NSUInteger token = ++_generation;
    __weak TFDiagnosticsController *weakSelf = self;
    // A provider can fail synchronously before returning a cancellation handle.
    TFSearchCoordinator *task = [manager search:p.testQuery sourceIDs:@[p.identifier] options:@{}
        completion:^(NSArray *items, NSError *error, NSDictionary *responses) {
        TFDiagnosticsController *vc = weakSelf;
        if (!vc || token != vc->_generation) return;
        vc->_task = nil;
        TFResponse *r = responses[p.identifier] ?: [TFResponse new];
        NSString *details = nil;
        NSString *outcome = [r diagnosticOutcomeFor:p.identifier details:&details];
        [vc countOutcome:outcome];
        NSString *host = r.host ?: p.host;
        [vc->_log appendFormat:@"%@ %@ | query %@ | %.2f s\n%@ | HTTP %@ | %@ | %@ bytes\n%@\nTLS: %@\n",
            outcome, p.name, p.testQuery, NSProcessInfo.processInfo.systemUptime - start,
            host, r.status ? @(r.status) : @"none", r.mimeType ?: @"unknown", @(r.bytes), details,
            [[AFClient shared] certificateNoteFor:host]];
        if ([p.identifier isEqual:@"eztv"] && ![host isEqual:@"api.tvmaze.com"])
            [vc->_log appendFormat:@"TVmaze TLS: %@\n", [[AFClient shared] certificateNoteFor:@"api.tvmaze.com"]];
        NSError *e = r.error ?: error;
        if (e) {
            [vc->_log appendFormat:@"Error %@ %@\n", e.domain, @(e.code)];
            if ([e.domain isEqual:@"TorrentFeed"] || [e.domain isEqual:NSURLErrorDomain])
                [vc->_log appendFormat:@"%@\n", AFExplain(e)];
            NSError *cause = e.userInfo[NSUnderlyingErrorKey];
            if (cause) [vc->_log appendFormat:@"Underlying %@ %@\n", cause.domain, @(cause.code)];
        }
        [vc->_log appendString:@"\n"];
        [vc nextSource];
    }];
    if (token == _generation) _task = task;
}
- (void)copyReport {
    UIPasteboard.generalPasteboard.string = _view.text;
    AFToast(@"Report copied");
}
- (void)exportReport {
    UIActivityViewController *share = [[UIActivityViewController alloc]
        initWithActivityItems:@[[NSURL fileURLWithPath:_path]] applicationActivities:nil];
    share.popoverPresentationController.barButtonItem = _export;
    [self presentViewController:share animated:YES completion:nil];
}
@end
