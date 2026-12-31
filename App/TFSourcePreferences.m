#import "TFSourcePreferences.h"

static NSString *const Disabled = @"disabledSourceIDs";
static NSString *const Selection = @"searchSourceIDs";

@implementation TFSourcePreferences
- (instancetype)initWithIDs:(NSArray *)ids defaults:(NSUserDefaults *)defaults {
    if ((self = [super init])) { _ids = [ids copy]; _defaults = defaults; }
    return self;
}
- (NSArray *)enabledIDs {
    NSMutableArray *enabled = [NSMutableArray arrayWithArray:_ids];
    [enabled removeObjectsInArray:[_defaults arrayForKey:Disabled] ?: @[]];
    return enabled;
}
- (void)setEnabled:(BOOL)enabled source:(NSString *)key {
    if (![_ids containsObject:key]) return;
    NSMutableArray *disabled = [NSMutableArray arrayWithArray:[_defaults arrayForKey:Disabled] ?: @[]];
    [disabled removeObject:key];
    if (!enabled) [disabled addObject:key];
    [_defaults setObject:disabled forKey:Disabled];
}
- (BOOL)usesAll { return ![_defaults arrayForKey:Selection]; }
- (NSArray *)intersection:(NSArray *)ids {
    NSMutableArray *result = [NSMutableArray array];
    for (NSString *key in self.enabledIDs)
        if (!ids || [ids containsObject:key]) [result addObject:key];
    return result;
}
- (NSArray *)selectedIDs { return [self intersection:[_defaults arrayForKey:Selection]]; }
- (BOOL)selectIDs:(NSArray *)ids {
    NSArray *valid = [self intersection:ids];
    if (!valid.count) return NO;
    if (ids) [_defaults setObject:valid forKey:Selection];
    else [_defaults removeObjectForKey:Selection];
    return YES;
}
@end
