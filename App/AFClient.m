#import "AFClient.h"
#import <Security/Security.h>

NSString *AFExplain(NSError *e) {
    if (![e.domain isEqualToString:NSURLErrorDomain]) return e.localizedDescription ?: @"Unknown error";
    NSString *host = [e.userInfo[NSURLErrorFailingURLErrorKey] host] ?: @"the site";
    switch (e.code) {
        case NSURLErrorNotConnectedToInternet: return @"The iPad is offline.";
        case NSURLErrorTimedOut: return [NSString stringWithFormat:@"%@ took too long to answer.", host];
        case NSURLErrorCannotFindHost: case NSURLErrorDNSLookupFailed: return [NSString stringWithFormat:@"Couldn't find %@. Your network or provider may be blocking it.", host];
        case NSURLErrorCannotConnectToHost: case NSURLErrorNetworkConnectionLost: return [NSString stringWithFormat:@"Couldn't connect to %@.", host];
        case NSURLErrorServerCertificateUntrusted: case NSURLErrorServerCertificateHasBadDate:
        case NSURLErrorServerCertificateHasUnknownRoot: case NSURLErrorServerCertificateNotYetValid:
            return @"The site's certificate wasn't accepted. Check the iPad's date and time.";
        case NSURLErrorSecureConnectionFailed: return @"A secure connection couldn't be made.";
    }
    return e.localizedDescription;
}

@interface TFHTTPJob : NSObject <TFCancellable>
@property(nonatomic, strong) NSURLSessionTask *task;
@property(nonatomic, strong) NSURLSession *session;
@property(nonatomic, copy) NSDictionary *headers;
@property(nonatomic, strong) NSMutableArray *attempts;
@property(nonatomic) BOOL cancelled;
- (void)start:(NSURL *)url completion:(TFHTTPCompletion)done;
@end

@implementation AFClient { NSURLSession *_session; NSArray *_roots; NSMutableDictionary *_certs; }
+ (AFClient *)shared { static AFClient *s; static dispatch_once_t o; dispatch_once(&o, ^{ s = [AFClient new]; }); return s; }

- (instancetype)init {
    if ((self = [super init])) {
        _certs = [NSMutableDictionary dictionary];
        NSURLSessionConfiguration *c = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        c.timeoutIntervalForRequest = 8;
        c.timeoutIntervalForResource = 8;
        c.HTTPMaximumConnectionsPerHost = 3;
        c.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        c.HTTPAdditionalHeaders = @{ @"User-Agent": @"TorrentFeed/1.0.9 (iPad; iOS 9)" };
        _session = [NSURLSession sessionWithConfiguration:c delegate:self delegateQueue:nil];
    }
    return self;
}

// iOS 9 stopped getting root certificates, so the app carries current ones.
- (NSArray *)roots {
    @synchronized (self) {
        if (!_roots) {
            NSMutableArray *a = [NSMutableArray array];
            for (NSData *d in [NSArray arrayWithContentsOfFile:[[NSBundle mainBundle] pathForResource:@"Roots" ofType:@"plist"]]) {
                SecCertificateRef c = SecCertificateCreateWithData(NULL, (__bridge CFDataRef)d);
                if (c) [a addObject:(__bridge_transfer id)c];
            }
            _roots = a;
        }
        return _roots;
    }
}
static BOOL Trusted(SecTrustRef t) {
    SecTrustResultType r = kSecTrustResultInvalid;
    return SecTrustEvaluate(t, &r) == errSecSuccess && (r == kSecTrustResultProceed || r == kSecTrustResultUnspecified);
}
- (void)URLSession:(NSURLSession *)s didReceiveChallenge:(NSURLAuthenticationChallenge *)ch
 completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition, NSURLCredential *))done {
    if (![ch.protectionSpace.authenticationMethod isEqualToString:NSURLAuthenticationMethodServerTrust]) {
        done(NSURLSessionAuthChallengePerformDefaultHandling, nil); return;
    }
    // The trust object already carries the host name check; only the list of roots is extended.
    SecTrustRef t = ch.protectionSpace.serverTrust;
    NSString *how = @"iOS's own certificates";
    BOOL ok = Trusted(t);
    if (!ok) {
        SecTrustSetAnchorCertificates(t, (__bridge CFArrayRef)[self roots]);
        SecTrustSetAnchorCertificatesOnly(t, false);
        ok = Trusted(t);
        how = @"the certificates included in the app";
    }
    CFIndex n = SecTrustGetCertificateCount(t);
    NSString *root = n > 0 ? (__bridge_transfer NSString *)SecCertificateCopySubjectSummary(SecTrustGetCertificateAtIndex(t, n - 1)) : nil;
    NSString *note = [NSString stringWithFormat:@"%@ (%@)", ok ? [@"accepted through " stringByAppendingString:how] : @"not accepted", root ?: @"no name"];
    @synchronized (_certs) { _certs[ch.protectionSpace.host ?: @""] = note; }
    if (ok) done(NSURLSessionAuthChallengeUseCredential, [NSURLCredential credentialForTrust:t]);
    else done(NSURLSessionAuthChallengePerformDefaultHandling, nil);   // iOS rejects it and reports why
}

- (NSString *)certificateNoteFor:(NSString *)host {
    @synchronized (_certs) { return _certs[host] ?: @"the check wasn't reached"; }
}
- (id<TFCancellable>)get:(NSURL *)url headers:(NSDictionary *)h completion:(TFHTTPCompletion)done {
    TFHTTPJob *job = [TFHTTPJob new];
    job.session = _session;
    job.headers = h;
    job.attempts = [NSMutableArray new];
    [job start:url completion:done];
    return job;
}
@end

@implementation TFHTTPJob
- (void)cancel {
    self.cancelled = YES;
    [self.task cancel];
    self.task = nil;
}
- (void)start:(NSURL *)url completion:(TFHTTPCompletion)done {
    if (self.cancelled) return;
    NSMutableURLRequest *q = [NSMutableURLRequest requestWithURL:url];
    if (self.headers[@"Cookie"]) q.HTTPShouldHandleCookies = NO;
    for (NSString *k in self.headers) [q setValue:self.headers[k] forHTTPHeaderField:k];
    NSTimeInterval start = NSProcessInfo.processInfo.systemUptime;
    self.task = [self.session dataTaskWithRequest:q completionHandler:^(NSData *data, NSURLResponse *r, NSError *error) {
        NSInteger status = [r isKindOfClass:[NSHTTPURLResponse class]] ? [(NSHTTPURLResponse *)r statusCode] : 0;
        NSString *stage = TFNetworkStage(error, status);
        BOOL challenge = NO;
        NSDictionary *headers = status ? [(NSHTTPURLResponse *)r allHeaderFields] : nil;
        for (NSString *key in headers) {
            if ([key caseInsensitiveCompare:@"cf-mitigated"] == NSOrderedSame)
                challenge = [[headers[key] description].lowercaseString isEqual:@"challenge"];
        }
        [self.attempts addObject:@{@"host":url.host, @"stage":stage, @"status":@(status), @"challenge":@(challenge),
            @"code":@(error.code), @"seconds":@(NSProcessInfo.processInfo.systemUptime-start)}];
        NSString *retry = TFRetryAddress(url.absoluteString, error, status, self.attempts.count);
        if (retry) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 350 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                [self start:[NSURL URLWithString:retry] completion:done];
            });
        } else {
            dispatch_async(dispatch_get_main_queue(), ^{ self.task = nil; });
            done(data, status, r.MIMEType, error, [self.attempts copy]);
        }
    }];
    [self.task resume];
}
@end
