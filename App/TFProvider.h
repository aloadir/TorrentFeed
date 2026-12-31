#import "TFSourcePreferences.h"
#import "AFCore.h"

// Search lifecycle and provider callbacks are serialized on the main thread.
@protocol TFCancellable <NSObject>
- (void)cancel;
@end

// A successful empty search has an empty array. A failure has nil items.
@interface TFResponse : NSObject
@property (nonatomic, copy) NSArray *attempts;
- (NSString *)diagnosticOutcomeFor:(NSString *)source details:(NSString **)details;
@property (nonatomic, copy) NSArray *items;
@property (nonatomic, strong) NSError *error;
@property (nonatomic) NSInteger status;
@property (nonatomic) NSUInteger bytes;
@property (nonatomic, copy) NSString *mimeType, *host;
@end

typedef void (^TFProviderCompletion)(TFResponse *response);
@protocol TFProvider <NSObject>
@property (nonatomic, readonly) NSString *identifier;
@property (nonatomic, readonly) NSString *name;
@property (nonatomic, readonly) NSString *host, *testQuery;
// Return a cancellation handle and deliver one asynchronous response on main.
- (id<TFCancellable>)search:(NSString *)query options:(NSDictionary *)options completion:(TFProviderCompletion)done;
@end

NSArray *TFMergeItems(NSArray *items);
NSString *TFMergeReport(NSArray *items);
NSArray *TFRefreshedItems(NSArray *fresh, NSArray *cached, NSDictionary *responses);

// Responses are indexed by stable provider ID, including individual failures.
typedef void (^TFSearchCompletion)(NSArray *items, NSError *error, NSDictionary *responses);
@interface TFSearchCoordinator : NSObject <TFCancellable> {
    NSArray *_providers;
    NSMutableDictionary *_running, *_responses;
    NSUInteger _next;
    BOOL _finished;
    NSString *_query;
    NSDictionary *_options;
}
- (instancetype)initWithProviders:(NSArray *)providers;
- (void)start:(NSString *)query options:(NSDictionary *)options completion:(TFSearchCompletion)done;
- (void)start:(NSString *)query options:(NSDictionary *)options progress:(TFSearchCompletion)progress completion:(TFSearchCompletion)done;
@end

@interface TFProviderManager : NSObject
+ (instancetype)shared;
@property (nonatomic, readonly) NSArray *providers;
@property (nonatomic, readonly) TFSourcePreferences *sources;
- (id<TFProvider>)providerWithID:(NSString *)identifier;
// nil IDs means all providers. An empty or unknown selection never widens a search.
- (TFSearchCoordinator *)search:(NSString *)query sourceIDs:(NSArray *)ids options:(NSDictionary *)options
                     completion:(TFSearchCompletion)done;
- (TFSearchCoordinator *)search:(NSString *)query sourceIDs:(NSArray *)ids options:(NSDictionary *)options
                     progress:(TFSearchCompletion)progress completion:(TFSearchCompletion)done;
- (TFSearchCoordinator *)fetchQuery:(NSString *)q sourceIDs:(NSArray *)ids category:(NSString *)category filter:(NSString *)filter
                         completion:(void (^)(NSArray *, NSError *))done;
@end

// Transport policy shared by all provider requests.
NSString *TFNetworkStage(NSError *error, NSInteger status);
NSString *TFRetryAddress(NSString *address, NSError *error, NSInteger status, NSUInteger attempt);
BOOL TFLastTestFailed(NSString *report, NSString *name);

NSString *TFEXTAccessStatus(NSInteger status, BOOL challenge, NSString *html);
