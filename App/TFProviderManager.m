#import "TFJSONProvider.h"
#import "TFNyaaProvider.h"

@implementation TFProviderManager
+ (instancetype)shared {
    static TFProviderManager *manager;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ manager = [TFProviderManager new]; });
    return manager;
}
- (instancetype)init {
    if ((self = [super init])) {
        _providers = [@[ [TFNyaaProvider new] ] arrayByAddingObjectsFromArray:[TFJSONProvider providers]];
        _sources = [[TFSourcePreferences alloc] initWithIDs:[_providers valueForKey:@"identifier"] defaults:[NSUserDefaults standardUserDefaults]];
    }
    return self;
}
- (id<TFProvider>)providerWithID:(NSString *)identifier {
    for (id<TFProvider> p in _providers) if ([p.identifier isEqualToString:identifier]) return p;
    return nil;
}
- (TFSearchCoordinator *)search:(NSString *)query sourceIDs:(NSArray *)ids options:(NSDictionary *)options
                     completion:(TFSearchCompletion)done {
    return [self search:query sourceIDs:ids options:options progress:nil completion:done];
}
- (TFSearchCoordinator *)search:(NSString *)query sourceIDs:(NSArray *)ids options:(NSDictionary *)options
                     progress:(TFSearchCompletion)progress completion:(TFSearchCompletion)done {
    NSMutableArray *selected = [NSMutableArray array];
    NSArray *enabled = self.sources.enabledIDs;
    for (id<TFProvider> p in self.providers) {
        if ([enabled containsObject:p.identifier] && (!ids || [ids containsObject:p.identifier])) [selected addObject:p];
    }
    TFSearchCoordinator *search = [[TFSearchCoordinator alloc] initWithProviders:selected];
    [search start:query options:options progress:progress completion:done];
    return search;
}
- (TFSearchCoordinator *)fetchQuery:(NSString *)q sourceIDs:(NSArray *)ids category:(NSString *)category filter:(NSString *)filter
                         completion:(void (^)(NSArray *, NSError *))done {
    NSDictionary *options = @{@"nyaa": @{@"category":category ?: @"0_0", @"filter":filter ?: @"0"}};
    return [self search:q sourceIDs:ids options:options completion:^(NSArray *items, NSError *error, NSDictionary *responses) {
        done(items, error);
    }];
}
@end
