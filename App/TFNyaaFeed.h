#import "AFCore.h"
NSString *AFFeedURLString(NSString *fullQuery, NSString *category, NSString *filter);
NSString *TFNyaaMagnet(AFItem *item);
@interface AFFeedParser : NSObject <NSXMLParserDelegate>
+ (NSArray *)itemsFromData:(NSData *)data error:(NSError **)error;
@end
