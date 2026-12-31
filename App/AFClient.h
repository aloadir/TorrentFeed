#import "TFProvider.h"
typedef void (^TFHTTPCompletion)(NSData *data, NSInteger status, NSString *type, NSError *error, NSArray *attempts);
@interface AFClient : NSObject <NSURLSessionDelegate>
+ (AFClient *)shared;
// Start on main. Calls back on a background thread.
- (id<TFCancellable>)get:(NSURL *)url headers:(NSDictionary *)h completion:(TFHTTPCompletion)done;
- (NSString *)certificateNoteFor:(NSString *)host;
@end
NSString *AFExplain(NSError *e);
