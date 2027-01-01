#import <UIKit/UIKit.h>

@interface TFPlayerControls : UIView
@property (nonatomic, strong, readonly) UIButton *done, *previous, *back, *toggle, *forward, *next, *options, *lock;
@property (nonatomic, strong, readonly) UISlider *slider;
@property (nonatomic, readonly) BOOL visible;
- (instancetype)initWithTitle:(NSString *)title;
- (void)setVisible:(BOOL)visible;
- (void)displayTime:(double)time duration:(double)duration preview:(BOOL)preview;
- (void)playing:(BOOL)playing buffering:(BOOL)buffering;
@end
