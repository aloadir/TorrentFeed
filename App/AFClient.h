#import "AFCore.h"
@interface AFClient : NSObject <NSURLSessionDelegate>
+ (AFClient *)shared;
// Calls back on a background thread.
- (NSURLSessionTask *)get:(NSURL *)url headers:(NSDictionary *)h completion:(void (^)(NSData *data, NSInteger status, NSString *type, NSError *error))done;
- (NSString *)certificateNoteFor:(NSString *)host;          // for the connection test
@end
NSString *AFExplain(NSError *e);
