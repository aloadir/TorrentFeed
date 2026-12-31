#import "AFUI.h"
#import "TFProbe.h"
#import "TFProvider.h"

@implementation TFDiagnosticsController {
    UITextView *_view;
    UIBarButtonItem *_run, *_retry, *_copy, *_export;
    NSArray *_batch;
    NSMutableArray *_raw;
    NSString *_path;
    NSMutableString *_log;
    NSMutableDictionary *_counts;
    id<TFCancellable> _task;
    NSArray *_candidates;
    NSMutableDictionary *_checks;
    NSUInteger _candidateIndex;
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
    _retry = [[UIBarButtonItem alloc] initWithTitle:@"Retry failed" style:UIBarButtonItemStylePlain target:self action:@selector(retryFailed)];
    _retry.accessibilityLabel = @"Retry failed sources";
    self.navigationItem.rightBarButtonItems = @[_run,_retry,_export,_copy];
    _path = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject
        stringByAppendingPathComponent:@"TorrentFeed-diagnostics.txt"];
    _log = [NSMutableString stringWithContentsOfFile:_path encoding:NSUTF8StringEncoding error:nil];
    _saved = _log.length > 0;
    _retry.enabled = self.failures.count > 0;
    _export.enabled = _copy.enabled = _saved;
    _view.text = _saved ? _log : @"Tap Run all to search every enabled source with built-in queries. Keep this screen open.\n\nThe latest report replaces the previous one. It contains technical details and result counts. Your searches, history and magnet links are excluded. No videos are downloaded.";
}
- (void)releaseScreen {
    if (_heldAwake) UIApplication.sharedApplication.idleTimerDisabled = NO;
    _heldAwake = NO;
}
- (void)dealloc { [_task cancel]; [self cancelChecks]; [self releaseScreen]; }
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (_running && !self.navigationController) [self finish:@"Cancelled"];
}
- (void)show:(NSString *)status {
    NSString *text = [NSString stringWithFormat:@"%@\n%@", _log, status];
    _saved = [text writeToFile:_path atomically:YES encoding:NSUTF8StringEncoding error:nil];
    _view.text = text;
    _copy.enabled = !_running;
    _retry.enabled = !_running && self.failures.count > 0;
    _export.enabled = !_running && _saved;
    [_view scrollRangeToVisible:NSMakeRange(text.length-1,1)];
    if (!_running && !_saved) AFToast(@"Could not save the report. Use Copy.");
}
- (void)cancelChecks {
    for (id<TFCancellable> job in _checks.allValues) [job cancel];
    _checks = nil;
}
- (void)finish:(NSString *)state {
    [self cancelChecks];
    _generation++;
    [_task cancel];
    _task = nil;
    _running = NO;
    [self releaseScreen];
    _run.title = @"Run all";
    if ([state isEqual:@"Finished"]) [_log appendString:TFMergeReport(_raw)];
    _raw = nil;
    [self show:[NSString stringWithFormat:@"%@ | PASS %@ | PARTIAL %@ | EMPTY %@ | FAIL %@ | SKIP %@",
        state, _counts[@"PASS"] ?: @0, _counts[@"PARTIAL"] ?: @0, _counts[@"EMPTY"] ?: @0,
        _counts[@"FAIL"] ?: @0, _counts[@"SKIP"] ?: @0]];
}
- (void)toggle {
    if (_running) { [self finish:@"Cancelled"]; return; }
    [self beginBatch:[TFProviderManager shared].providers retry:NO];
}
- (NSArray *)failures {
    NSMutableArray *failed = [NSMutableArray array];
    TFProviderManager *manager = [TFProviderManager shared];
    for (id<TFProvider> p in manager.providers)
        if ([manager.sources.enabledIDs containsObject:p.identifier] && TFLastTestFailed(_log, p.name))
            [failed addObject:p];
    return failed;
}
- (void)retryFailed {
    NSArray *failed = self.failures;
    if (!_running && failed.count) [self beginBatch:failed retry:YES];
}
- (void)beginBatch:(NSArray *)batch retry:(BOOL)retry {
    _batch = batch;
    _candidateIndex = 0;
    _checks = [NSMutableDictionary new];
    _candidates = retry ? nil : @[@"https://comando.la/?s=Avatar", @"https://bludv.site/?s=Avatar",
        @"https://tokyotosho.info/search.php?terms=Naruto", @"https://anidex.info/?q=Naruto",
        @"https://rutracker.org/forum/tracker.php?nm=Sintel", @"https://1337x.to/search/Sintel/1/",
        @"https://ext.to/search/?q=Sintel", @"https://uindex.org/search.php?search=Sintel&c=0"];
    _raw = [NSMutableArray new];
    _running = YES;
    _heldAwake = !UIApplication.sharedApplication.idleTimerDisabled;
    if (_heldAwake) UIApplication.sharedApplication.idleTimerDisabled = YES;
    _run.title = @"Cancel";
    _next = 0;
    _counts = [NSMutableDictionary new];
    _log = retry ? [_view.text mutableCopy] : [NSMutableString new];
    if (retry) [_log appendString:@"\n\nRetry failed sources\n"];
    [_log appendFormat:@"TorrentFeed %@ | iOS %@ | %@\nSource diagnostics • built-in queries only\n\n",
        [NSBundle mainBundle].infoDictionary[@"CFBundleShortVersionString"], UIDevice.currentDevice.systemVersion, [NSDate date]];
    [self nextSource];
}
- (void)countOutcome:(NSString *)outcome {
    _counts[outcome] = @([_counts[outcome] integerValue] + 1);
}
// Keep candidate checks separate from provider status and real searches.
// Only request fixed public search pages. Do not store page bodies or URLs.
- (void)pumpChecks {
    if (!_candidateIndex && _candidates.count) [_log appendString:@"Candidate access only • excluded from totals\n"];
    while (_candidateIndex < _candidates.count && _checks.count < 3) {
        NSURL *url = [NSURL URLWithString:_candidates[_candidateIndex++]];
        [self checkURL:url];
    }
    if (!_checks.count) { [self finish:@"Finished"]; return; }
    [self show:[NSString stringWithFormat:@"Access checks completed %@/%@…", @(_candidateIndex-_checks.count), @(_candidates.count)]];
}
- (void)checkURL:(NSURL *)url {
    NSUInteger token = _generation;
    NSString *host = url.host;
    __weak TFDiagnosticsController *weakSelf = self;
    void (^advance)(NSString *) = ^(NSString *line) {
        TFDiagnosticsController *vc = weakSelf;
        if (!vc || token != vc->_generation || !vc->_checks[host]) return;
        [vc->_checks[host] cancel];
        [vc->_checks removeObjectForKey:host];
        [vc->_log appendFormat:@"%@ | %@\n", host, line];
        [vc pumpChecks];
    };
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5*NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        advance(@"5 s access check timed out");
    });
    _checks[host] = [[AFClient shared] get:url headers:@{@"Accept":@"text/html"}
        completion:^(NSData *data, NSInteger status, NSString *type, NSError *error, NSArray *attempts) {
        NSString *html = data.length && data.length < 4*1024*1024 ?
            [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
        if (!html && [host isEqual:@"rutracker.org"] && data.length && data.length < 4*1024*1024)
            html = [[NSString alloc] initWithData:data encoding:NSWindowsCP1251StringEncoding];
        BOOL login = html && ([html containsString:@"name=\"login_username\""] || [html containsString:@"type=\"password\""]);
        BOOL challenge = html && ([html containsString:@"Just a moment..."] || [html containsString:@"challenge-platform"]);
        BOOL links = html && ([html containsString:@"magnet:?"] || [html containsString:@"/torrent/"] ||
            [html containsString:@"details.php?id="] || [html containsString:@"viewtopic.php?t="] ||
            [html containsString:@"<article "] || [html containsString:@"details.php?id"]);
        NSString *note = [NSString stringWithFormat:@"HTTP %@ | %@ bytes | URL error %@ | %@",
            @(status), @(data.length), @(error.code), challenge ? @"browser challenge" :
            status != 200 ? @"unavailable" : login ? @"login form present" : links ? @"result links detected" : @"no recognized links"];
        dispatch_async(dispatch_get_main_queue(), ^{ advance(note); });
    }];
}
- (void)nextSource {
    TFProviderManager *manager = [TFProviderManager shared];
    if (_next >= _batch.count) { [self pumpChecks]; return; }
    id<TFProvider> p = _batch[_next++];
    if (![manager.sources.enabledIDs containsObject:p.identifier]) {
        [self countOutcome:@"SKIP"];
        [_log appendFormat:@"SKIP %@ (disabled)\n\n", p.name];
        [self nextSource];
        return;
    }
    [self show:[NSString stringWithFormat:@"Testing %@/%@ — %@…", @(_next), @(_batch.count), p.name]];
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
        if (r.items) [vc->_raw addObjectsFromArray:r.items];
        NSString *details = nil;
        NSString *outcome = [r diagnosticOutcomeFor:p.identifier details:&details];
        [vc countOutcome:outcome];
        NSString *host = r.host ?: p.host;
        [vc->_log appendFormat:@"%@ %@ | query %@ | %.2f s\n%@ | HTTP %@ | %@ | %@ bytes\n%@\nLast TLS observation: %@\n",
            outcome, p.name, p.testQuery, NSProcessInfo.processInfo.systemUptime - start,
            host, r.status ? @(r.status) : @"none", r.mimeType ?: @"unknown", @(r.bytes), details,
            [[AFClient shared] certificateNoteFor:host]];
        if ([p.identifier isEqual:@"eztv"] && ![host isEqual:@"api.tvmaze.com"])
            [vc->_log appendFormat:@"TVmaze last TLS observation: %@\n", [[AFClient shared] certificateNoteFor:@"api.tvmaze.com"]];
        NSMutableOrderedSet *unreachable = [NSMutableOrderedSet orderedSet];
        for (NSDictionary *a in r.attempts) {
            [vc->_log appendFormat:@"Attempt %@ | %.2f s | %@ | HTTP %@ | URL error %@\n",
                a[@"host"], [a[@"seconds"] doubleValue], a[@"stage"], a[@"status"], a[@"code"]];
            if (![a[@"status"] integerValue] && [a[@"code"] integerValue] != NSURLErrorNotConnectedToInternet)
                [unreachable addObject:a[@"host"]];
        }
        NSError *e = r.error ?: error;
        if (e) {
            [vc->_log appendFormat:@"Error %@ %@\n", e.domain, @(e.code)];
            if ([e.domain isEqual:@"TorrentFeed"] || [e.domain isEqual:NSURLErrorDomain])
                [vc->_log appendFormat:@"%@\n", AFExplain(e)];
            NSError *cause = e.userInfo[NSUnderlyingErrorKey];
            if (cause) [vc->_log appendFormat:@"Underlying %@ %@\n", cause.domain, @(cause.code)];
        }
        [vc->_log appendString:@"\n"];
        [vc probe:unreachable.array index:0];
    }];
    if (token == _generation) _task = task;
}
- (void)probe:(NSArray *)hosts index:(NSUInteger)i {
    if (i >= hosts.count) { [self nextSource]; return; }
    NSString *host = hosts[i];
    [self show:[NSString stringWithFormat:@"Checking DNS and TCP for %@…", host]];
    NSUInteger token = ++_generation;
    __weak TFDiagnosticsController *weakSelf = self;
    void (^finish)(NSString *) = ^(NSString *note) {
        TFDiagnosticsController *vc = weakSelf;
        if (!vc || token != vc->_generation) return;
        vc->_generation++;
        [vc->_log appendFormat:@"Separate probe %@ | %@\n\n", host, note];
        [vc probe:hosts index:i+1];
    };
    // getaddrinfo may outlast our UI deadline. Only the first callback wins.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        finish(@"5 s limit reached, phase unknown");
    });
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        TFProbeResult sample = TFProbe(host.UTF8String, "443");
        NSString *note;
        if (sample.dns) note = [NSString stringWithFormat:@"DNS failed (%d) | TCP skipped", sample.dns];
        else {
            NSString *tcp = !sample.tried ? @"no candidates" : !sample.tcp ? @"connected" :
                [NSString stringWithFormat:@"failed (errno %d)", sample.tcp];
            note = [NSString stringWithFormat:@"DNS OK (IPv4 %d, IPv6 %d) | TCP 443 %@",
                sample.v4, sample.v6, tcp];
        }
        dispatch_async(dispatch_get_main_queue(), ^{ finish(note); });
    });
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
