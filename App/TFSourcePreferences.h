#import <Foundation/Foundation.h>

// IDs are stored instead of row numbers. A missing selection follows all enabled sources.
@interface TFSourcePreferences : NSObject {
    NSArray *_ids;
    NSUserDefaults *_defaults;
}
- (instancetype)initWithIDs:(NSArray *)ids defaults:(NSUserDefaults *)defaults;
@property (nonatomic, readonly) NSArray *enabledIDs, *selectedIDs;
@property (nonatomic, readonly) BOOL usesAll;
- (void)setEnabled:(BOOL)enabled source:(NSString *)key;
- (BOOL)selectIDs:(NSArray *)ids; // nil for All. Reject an empty explicit set.
@end
