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

static inline NSInteger TFSkipInterval(NSInteger seconds) {
    return seconds==5 || seconds==15 || seconds==30 || seconds==60 ? seconds : 10;
}
static inline double TFPlaybackRate(NSInteger percent) {
    switch (percent) {
        case 50: case 75: case 125: case 150: case 175: case 200: return percent/100.0;
        default: return 1;
    }
}
static inline NSInteger TFHideSeconds(NSInteger seconds) {
    return seconds==-1 || seconds==3 || seconds==8 || seconds==10 || seconds==15 ? seconds : 5;
}
static inline double TFSlideLevel(double start, double dy, double height, BOOL brightness) {
    return fmax(brightness ? 0.05 : 0, fmin(1,start-dy/fmax(1,height*0.65)));
}
static inline BOOL TFSleepDue(double deadline, double now) {
    return deadline>0 && now>=deadline;
}
// Use the wider side of the subtitle popover, leaving space for the border.
typedef struct { double offset, width; } TFCaptionSpace;
static inline TFCaptionSpace TFSpaceForCaptions(double width, double left, double right) {
    TFCaptionSpace area = {0,width*0.9};
    if (right<=left || left>=width || right<=0) return area;
    double space = fmax(left,width-right);
    if (space<120) return area;
    area.width = space-36;
    area.offset = (left>=width-right ? -1 : 1)*(width-space)/2;
    return area;
}
static inline NSString *TFPlayerReport(void) {
    NSArray *files = @[@{@"index":@7},@{@"index":@2},@{@"index":@19}];
    TFCaptionSpace landscape = TFSpaceForCaptions(1024,640,1000);
    TFCaptionSpace portrait = TFSpaceForCaptions(768,384,744);
    TFCaptionSpace other = TFSpaceForCaptions(768,24,384);
    const BOOL checks[] = {
        landscape.width==604, landscape.offset==-192, portrait.width==348,
        portrait.offset==-192, other.offset==192, TFSpaceForCaptions(768,0,0).offset==0,
        TFSkipInterval(0)==10, TFSkipInterval(-10)==10, TFSkipInterval(30)==30,
        TFSeekTarget(40+TFSkipInterval(60),80)==80, TFSeekTarget(4-TFSkipInterval(5),80)==0,
        TFPlaybackRate(0)==1, TFPlaybackRate(50)==0.5, TFPlaybackRate(175)==1.75,
        TFPlaybackRate(200)==2, TFPlaybackRate(300)==1,
        TFHideSeconds(0)==5, TFHideSeconds(-1)==-1, TFHideSeconds(15)==15,
        TFSlideLevel(0.8,-200,500,NO)==1, TFSlideLevel(0.5,500,500,NO)==0,
        TFSlideLevel(0.5,500,500,YES)==0.05, TFSlideLevel(0.4,0,768,YES)==0.4,
        !TFSleepDue(0,100), !TFSleepDue(101,100), TFSleepDue(100,100), TFSleepDue(100,110),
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
