#pragma once
#import <Foundation/Foundation.h>
#include <math.h>

// All callers supply seconds. Use the same bounds for scrubbing and skip buttons.
static inline double TFSeekTarget(double target, double duration) {
    if (!isfinite(duration) || duration <= 0 || !isfinite(target)) return 0;
    return fmin(duration, fmax(0, target));
}
static inline NSInteger TFAdjacentFile(NSArray *files, NSInteger current, NSInteger offset) {
    NSInteger i = 0;
    for (NSDictionary *file in files) {
        if ([[file objectForKey:@"index"] integerValue] == current) {
            NSInteger target = i + offset;
            if (target < 0 || target >= (NSInteger)files.count) return -1;
            return [[[files objectAtIndex:(NSUInteger)target] objectForKey:@"index"] integerValue];
        }
        ++i;
    }
    return -1;
}
static inline BOOL TFNeedsSpinner(BOOL ready, BOOL playing, BOOL stalled, BOOL empty, BOOL seeking) {
    return seeking || (playing && (!ready || stalled || empty));
}

static inline NSString *TFPlayerReport(void) {
    NSArray *files = @[@{@"index":@7},@{@"index":@2},@{@"index":@19}];
    const BOOL checks[] = {
        TFSeekTarget(-5,60) == 0, TFSeekTarget(68,60) == 60,
        TFSeekTarget(32.5,60) == 32.5, TFSeekTarget(10,NAN) == 0,
        TFAdjacentFile(files,7,-1) == -1, TFAdjacentFile(files,2,-1) == 7,
        TFAdjacentFile(files,2,1) == 19, TFAdjacentFile(files,19,1) == -1,
        TFAdjacentFile(files,3,1) == -1, TFAdjacentFile(@[],7,-1) == -1,
        TFNeedsSpinner(NO,YES,NO,NO,NO), TFNeedsSpinner(YES,YES,YES,NO,NO),
        TFNeedsSpinner(YES,YES,NO,YES,NO), !TFNeedsSpinner(YES,NO,YES,YES,NO),
        !TFNeedsSpinner(YES,YES,NO,NO,NO), TFNeedsSpinner(YES,NO,NO,NO,YES)
    };
    NSUInteger total = sizeof(checks)/sizeof(checks[0]), passed = 0;
    for (NSUInteger i = 0; i < total; ++i) if (checks[i]) passed++;
    return [NSString stringWithFormat:@"Player controls %@ | %@/%@ local checks\n",
            passed == total ? @"PASS" : @"FAIL",@(passed),@(total)];
}
