// CocxaceZoomDialView - iOS 26 Camera style interactive rotary zoom dial for Cam60.
//
// Drawn with Core Graphics so it stays smooth at 60 FPS on an A7 GPU.
// Supports BOTH continuous press-and-drag from a zoom pill (e.g. holding 1x)
// AND direct watch-bezel spinning on the dial itself while visible.

#import <UIKit/UIKit.h>

@interface CocxaceZoomDialView : UIView

@property (nonatomic, assign) CGFloat factor;
@property (nonatomic, assign) CGFloat maxZoom;
@property (nonatomic, assign) CGFloat dialScaleMax;
@property (nonatomic, assign) CGFloat mmBase;
@property (nonatomic, assign, readonly) BOOL isShown;

@property (nonatomic, copy) void (^onZoomFactorChanged)(CGFloat newFactor);
@property (nonatomic, copy) void (^onInteractionActivity)(void);
@property (nonatomic, copy) void (^onRequestDismiss)(void);

+ (CGFloat)progressForFactor:(CGFloat)factor dialScaleMax:(CGFloat)dialScaleMax;
+ (CGFloat)factorForDialProgress:(CGFloat)progress dialScaleMax:(CGFloat)dialScaleMax maxZoom:(CGFloat)maxZoom;

- (void)showInView:(UIView *)host animated:(BOOL)animated;
- (void)hideAnimated:(BOOL)animated;
- (void)scheduleAutoHideAfter:(NSTimeInterval)delay;
- (void)cancelAutoHide;

@end
