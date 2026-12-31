#import "TFProvider.h"
#import <Block.h>

// Manual replies exercise the real coordinator without depending on network timing.
@interface StubSource : NSObject <TFProvider,TFCancellable> {
    NSString *_key;
    TFProviderCompletion _reply;
@public
    BOOL cancelled;
    NSUInteger starts;
}
- (instancetype)initWithKey:(NSString *)key;
- (void)reply:(NSArray *)items;
@end

@implementation StubSource
- (instancetype)initWithKey:(NSString *)key {
    if ((self = [super init])) _key = key;
    return self;
}
- (NSString *)identifier { return _key; }
- (NSString *)name { return _key; }
- (NSString *)host { return @"example.org"; }
- (NSString *)testQuery { return @"test"; }
- (void)cancel { cancelled = YES; }
- (id<TFCancellable>)search:(NSString *)q options:(NSDictionary *)options completion:(TFProviderCompletion)done {
    starts++;
    if (_reply) Block_release(_reply);
    _reply = Block_copy(done);
    return self;
}
- (void)reply:(NSArray *)items {
    TFResponse *response = [TFResponse new];
    response.items = items;
    if (!items) response.error = [NSError errorWithDomain:_key code:403 userInfo:nil];
    _reply(response);
}
@end

static void testProviders(void) {
    StubSource *a = [[StubSource alloc] initWithKey:@"a"], *b = [[StubSource alloc] initWithKey:@"b"];
    StubSource *c = [[StubSource alloc] initWithKey:@"c"], *d = [[StubSource alloc] initWithKey:@"d"];
    NSArray *list = @[a,a,b,c,d];
    __block int finished = 0;
    TFSearchCoordinator *search = [[TFSearchCoordinator alloc] initWithProviders:list];
    [search start:@"test" options:@{} completion:^(NSArray *items, NSError *error, NSDictionary *map) {
        finished++;
        OK(!error && items.count == 2 && map.count == 4);
        EQ([[items firstObject] sourceID], @"a");
        EQ([[items lastObject] sourceID], @"c");
        OK([(TFResponse *)[map objectForKey:@"b"] error].code == 403);
    }];
    OK(a->starts == 1 && b->starts && c->starts && !d->starts);
    [c reply:@[[AFItem new]]];
    OK(d->starts == 1);
    [b reply:nil]; [d reply:@[]]; [c reply:nil];
    OK(!finished);
    [a reply:@[[AFItem new]]]; [a reply:nil];
    OK(finished == 1);
    search = [[TFSearchCoordinator alloc] initWithProviders:list];
    [search start:@"cancel" options:@{} completion:^(NSArray *items, NSError *error, NSDictionary *map) { finished++; }];
    [search cancel]; [search cancel]; [a reply:@[]]; [b reply:nil];
    OK(finished == 1 && a->cancelled && b->cancelled && c->cancelled && d->starts == 1);
    search = [[TFSearchCoordinator alloc] initWithProviders:@[a]];
    [search start:@"error" options:@{} completion:^(NSArray *items, NSError *error, NSDictionary *map) {
        finished++; OK(!items && error.code == 403);
    }];
    [a reply:nil]; OK(finished == 2);
    search = [[TFSearchCoordinator alloc] initWithProviders:@[a]];
    [search start:@"empty" options:@{} completion:^(NSArray *items, NSError *error, NSDictionary *map) {
        finished++; OK(items && items.count == 0 && !error);
    }];
    [a reply:@[]]; OK(finished == 3);
}

static void testSourcePreferences(void) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults removeObjectForKey:@"disabledSourceIDs"];
    [defaults removeObjectForKey:@"searchSourceIDs"];
    NSArray *ids = @[@"a", @"b", @"c"];
    TFSourcePreferences *s = [[TFSourcePreferences alloc] initWithIDs:ids defaults:defaults];
    OK(s.usesAll && [s.selectedIDs isEqual:ids]);
    [s setEnabled:NO source:@"b"];
    OK([s.selectedIDs isEqual:(@[@"a", @"c"])]);
    OK(![s selectIDs:@[]] && ![s selectIDs:@[@"b"]] && s.usesAll);
    OK([s selectIDs:@[@"c"]] && !s.usesAll);
    [s setEnabled:NO source:@"c"];
    OK(!s.selectedIDs.count && s.enabledIDs.count == 1);
    [s setEnabled:YES source:@"c"];
    OK([s.selectedIDs isEqual:@[@"c"]]);
    NSArray *pair = @[@"c", @"a", @"a"];
    OK([s selectIDs:pair]);
    TFSourcePreferences *again = [[TFSourcePreferences alloc] initWithIDs:@[@"b",@"a",@"c",@"d"] defaults:defaults];
    OK(!again.usesAll && [again.selectedIDs isEqual:(@[@"a", @"c"])]);
    OK(![again.enabledIDs containsObject:@"b"]);
    OK([again selectIDs:nil] && again.usesAll && again.selectedIDs.count == 3);
    for (NSString *key in again.enabledIDs) [again setEnabled:NO source:key];
    OK(!again.enabledIDs.count && !again.selectedIDs.count && ![again selectIDs:nil]);
    [again setEnabled:YES source:@"b"];
    OK([again.selectedIDs isEqual:@[@"b"]]);
    [defaults removeObjectForKey:@"disabledSourceIDs"];
    [defaults removeObjectForKey:@"searchSourceIDs"];
}
