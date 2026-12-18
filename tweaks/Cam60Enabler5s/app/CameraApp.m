// Cam60 Camera - standalone camera app bundled with Cam60Enabler5s.
// v1.0.9: rock-solid crash-free AVFoundation pipeline + hidden Auto AI + rotary zoom dial.
//  - Photo mode selects the highest-resolution still format + high-resolution
//    still output (full 8 MP on iPhone 5s), then CoreImage Auto AI tunes
//    exposure / white balance / style per shot and saves a full-res JPEG ~0.97
//  - Video mode selects the 1080p60 format (A7) for 60 FPS recording
//  - Long-press a zoom pill opens an iOS 26 style rotary zoom dial (arc, ticks,
//    yellow indicator, 1 / 3 / 4.9x / 15 + 26MM / 77MM) for smooth zoom
//  - Zoom pills + pinch zoom + double-tap zoom, flash / torch, self-timer,
//    grid, tap-to-focus, photo viewer
//  - Saves photos and videos to Photos, opens Cam60 settings

#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <Photos/Photos.h>
#import <CoreMedia/CoreMedia.h>
#import <QuartzCore/QuartzCore.h>
#import <CoreImage/CoreImage.h>
#import <ImageIO/ImageIO.h>
#import <dlfcn.h>
#import <math.h>
#import "../CocxaceLog.h"
#import "../C60AutoAI.h"
#import "CocxaceZoomDialView.h"
#import "CocxaceSettingsController.h"

typedef NS_ENUM(NSInteger, CocxaceCaptureMode) {
    CocxaceCaptureModePhoto = 0,
    CocxaceCaptureModeVideo = 1
};

static UIColor *CocxaceAccentColor(void) {
    return [UIColor colorWithRed:1.0 green:0.82 blue:0.0 alpha:1.0];
}

static CGFloat CocxaceClamp(CGFloat v, CGFloat lo, CGFloat hi) {
    return (v < lo) ? lo : ((v > hi) ? hi : v);
}

#pragma mark - Glass background

@interface CocxaceGlassView : UIView
@property (nonatomic, strong, readonly) UIVisualEffectView *effectView;
@property (nonatomic, strong, readonly) UIView *tintView;
@property (nonatomic, assign) CGFloat cornerRadius;
- (void)setSelectedAppearance:(BOOL)selected;
@end

@implementation CocxaceGlassView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.clipsToBounds = YES;
        _cornerRadius = 16.0;
        _effectView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleDark]];
        _effectView.userInteractionEnabled = NO;
        _effectView.clipsToBounds = YES;
        [self addSubview:_effectView];
        _tintView = [[UIView alloc] initWithFrame:CGRectZero];
        _tintView.userInteractionEnabled = NO;
        _tintView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
        [self addSubview:_tintView];
        self.layer.borderWidth = 1.0;
        self.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.28].CGColor;
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.effectView.frame = self.bounds;
    self.tintView.frame = self.bounds;
    CGFloat radius = self.cornerRadius;
    if (radius < 0.0) {
        radius = MIN(self.bounds.size.width, self.bounds.size.height) / 2.0;
    }
    self.layer.cornerRadius = radius;
    self.effectView.layer.cornerRadius = radius;
}

- (void)setCornerRadius:(CGFloat)cornerRadius {
    if (_cornerRadius == cornerRadius) return;
    _cornerRadius = cornerRadius;
    [self setNeedsLayout];
}

- (void)setSelectedAppearance:(BOOL)selected {
    if (selected) {
        self.tintView.backgroundColor = CocxaceAccentColor();
        self.layer.borderColor = [CocxaceAccentColor() colorWithAlphaComponent:0.95].CGColor;
    } else {
        self.tintView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
        self.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.28].CGColor;
    }
}

@end

#pragma mark - Pill button

@interface CocxacePillButton : UIButton
@property (nonatomic, strong, readonly) CocxaceGlassView *glass;
@property (nonatomic, assign) CGFloat glassCornerRadius;
@property (nonatomic, assign) BOOL pillSelected;
- (instancetype)initWithFrame:(CGRect)frame title:(NSString *)title;
@end

@implementation CocxacePillButton

- (instancetype)initWithFrame:(CGRect)frame title:(NSString *)title {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        _glassCornerRadius = -1.0;
        _glass = [[CocxaceGlassView alloc] initWithFrame:self.bounds];
        _glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _glass.userInteractionEnabled = NO;
        [self insertSubview:_glass atIndex:0];
        [self setTitle:title forState:UIControlStateNormal];
        [self setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        self.titleLabel.font = [UIFont boldSystemFontOfSize:9.5];
        self.titleLabel.adjustsFontSizeToFitWidth = YES;
        self.titleLabel.minimumScaleFactor = 0.65;
        self.titleLabel.textAlignment = NSTextAlignmentCenter;
        self.contentEdgeInsets = UIEdgeInsetsMake(0, 4, 0, 4);
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (self.bounds.size.height > 0) {
        self.glass.cornerRadius = (self.glassCornerRadius >= 0.0) ? self.glassCornerRadius : (self.bounds.size.height / 2.0);
    }
}

- (void)setGlassCornerRadius:(CGFloat)glassCornerRadius {
    _glassCornerRadius = glassCornerRadius;
    [self setNeedsLayout];
}

- (void)setPillSelected:(BOOL)pillSelected {
    _pillSelected = pillSelected;
    [self.glass setSelectedAppearance:pillSelected];
    [self setTitleColor:pillSelected ? [UIColor colorWithWhite:0.05 alpha:1.0] : [UIColor whiteColor] forState:UIControlStateNormal];
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.72 : 1.0;
}

@end

#pragma mark - Photo viewer

@interface CocxacePhotoViewerController : UIViewController
@property (nonatomic, strong) UIImage *image;
@end

@implementation CocxacePhotoViewerController

- (BOOL)prefersStatusBarHidden {
    return YES;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0.02 alpha:1.0];

    UIImageView *imageView = [[UIImageView alloc] initWithFrame:self.view.bounds];
    imageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    imageView.contentMode = UIViewContentModeScaleAspectFit;
    imageView.image = self.image;
    [self.view addSubview:imageView];

    CocxacePillButton *close = [[CocxacePillButton alloc] initWithFrame:CGRectMake(self.view.bounds.size.width - 84.0, 24.0, 70.0, 34.0) title:@"CLOSE"];
    close.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [close addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:close];
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end

#pragma mark - Camera view controller

@interface CocxaceCameraViewController : UIViewController <AVCaptureFileOutputRecordingDelegate>

@property (nonatomic, strong) AVCaptureSession *session;
@property (nonatomic, strong) AVCaptureStillImageOutput *stillOutput;
@property (nonatomic, strong) AVCaptureMovieFileOutput *movieOutput;
@property (nonatomic, strong) AVCaptureVideoPreviewLayer *previewLayer;
@property (nonatomic, strong) AVCaptureDevice *videoDevice;
@property (nonatomic, strong) AVCaptureDeviceInput *videoInput;
@property (nonatomic, strong) AVCaptureDeviceInput *audioInput;
@property (nonatomic, strong) dispatch_queue_t sessionQueue;

@property (nonatomic, assign) BOOL sessionConfigured;
@property (nonatomic, assign) CocxaceCaptureMode captureMode;
@property (nonatomic, assign) NSInteger flashChoice;   // 0 auto, 1 on, 2 off
@property (nonatomic, assign) NSInteger timerChoice;   // 0 off, 1 3s, 2 10s
@property (nonatomic, assign) BOOL gridEnabled;
@property (nonatomic, assign) BOOL torchOn;
@property (nonatomic, assign) BOOL isRecording;
@property (nonatomic, assign) BOOL isCapturingPhoto;
@property (nonatomic, assign) BOOL stopRequested;
@property (nonatomic, assign) CGFloat currentZoom;
@property (nonatomic, assign) CGFloat baseZoom;
@property (nonatomic, assign) NSInteger statusToken;
@property (nonatomic, assign) NSInteger videoPresetMode; // 0=1080p60, 1=1080p30, 2=720p60, 3=720p120
@property (nonatomic, strong) dispatch_queue_t photoProcessingQueue;
@property (nonatomic, strong) CocxaceZoomDialView *zoomDial;
@property (nonatomic, assign) BOOL zoomDialDragged;
@property (nonatomic, assign) CGPoint zoomDialStartPoint;
@property (nonatomic, assign) CGFloat zoomDialStartProgress;

@property (nonatomic, copy) NSString *tempVideoPath;
@property (nonatomic, copy) NSString *countdownAction;
@property (nonatomic, assign) NSInteger countdownRemaining;
@property (nonatomic, strong) NSTimer *recordingTimer;
@property (nonatomic, strong) NSTimer *countdownTimer;
@property (nonatomic, assign) NSTimeInterval recordingStartTime;
@property (nonatomic, strong) UIImage *thumbnailImage;
@property (nonatomic, assign) BOOL thumbnailIsVideo;

// Views
@property (nonatomic, strong) UIView *previewContainer;
@property (nonatomic, strong) CAShapeLayer *gridLayer;
@property (nonatomic, strong) UIView *flashView;
@property (nonatomic, strong) UIView *focusBox;
@property (nonatomic, strong) UILabel *messageLabel;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *countdownLabel;
@property (nonatomic, strong) CocxacePillButton *flashButton;
@property (nonatomic, strong) CocxacePillButton *timerButton;
@property (nonatomic, strong) CocxacePillButton *gridButton;
@property (nonatomic, strong) CocxacePillButton *fpsButton;
@property (nonatomic, strong) CocxacePillButton *settingsButton;
@property (nonatomic, strong) UIView *zoomBar;
@property (nonatomic, strong) NSMutableArray *zoomPills;
@property (nonatomic, strong) NSMutableArray *zoomFactors;
@property (nonatomic, strong) UIView *recordingPanel;
@property (nonatomic, strong) CocxacePillButton *recordingTorchButton;
@property (nonatomic, strong) CocxacePillButton *recordingGridButton;
@property (nonatomic, strong) CocxaceGlassView *recordingPill;
@property (nonatomic, strong) UIView *recordingDot;
@property (nonatomic, strong) UILabel *recordingTimeLabel;
@property (nonatomic, strong) UIButton *shutterButton;
@property (nonatomic, strong) UIView *shutterWhiteCircle;
@property (nonatomic, strong) UIView *shutterRedSquare;
@property (nonatomic, strong) CocxacePillButton *thumbnailButton;
@property (nonatomic, strong) UILabel *thumbnailBadge;
@property (nonatomic, strong) CocxacePillButton *flipButton;
@property (nonatomic, strong) UIButton *photoTab;
@property (nonatomic, strong) UIButton *videoTab;

@end

#pragma mark - Photo pipeline (full-res CoreImage Auto AI + 0.97 JPEG)

static CIContext *CocxacePhotoCIContext(void) {
    static CIContext *ctx = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        @try {
            NSDictionary *options = @{ kCIContextUseSoftwareRenderer : @NO };
            ctx = [CIContext contextWithOptions:options];
        } @catch (NSException *e) {
            ctx = nil;
        }
    });
    return ctx;
}

// Small ImageIO-backed thumbnail for the thumbnail button / viewer so the UI
// never has to hold a full 8 MP bitmap in memory.
static UIImage *CocxaceThumbnailFromJPEGData(NSData *data, size_t maxPixel) {
    if (!data.length) return nil;
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!source) return nil;
    NSDictionary *options = @{
        (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways : @YES,
        (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform : @YES,
        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize : @(maxPixel)
    };
    CGImageRef thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    CFRelease(source);
    if (!thumb) return nil;
    UIImage *image = [UIImage imageWithCGImage:thumb scale:1.0 orientation:UIImageOrientationUp];
    CGImageRelease(thumb);
    return image;
}

// Decode the full-resolution capture JPEG, run the hidden Auto AI over the
// full pixel buffer with Core Image (white balance, exposure, tone mapping,
// style, denoise/sharpen) and re-encode a full-resolution JPEG at ~0.97 via
// ImageIO. Falls back to the original data on any failure.
static NSData *CocxaceEnhanceCapturedJPEG(NSData *sourceData, NSString **outSummary) {
    if (!sourceData.length) return nil;
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)sourceData, NULL);
    if (!source) return sourceData;
    CFDictionaryRef origPropsRef = CGImageSourceCopyPropertiesAtIndex(source, 0, NULL);
    NSDictionary *origProps = origPropsRef ? (__bridge_transfer NSDictionary *)origPropsRef : nil;
    CGImageRef rawImage = CGImageSourceCreateImageAtIndex(source, 0, NULL);
    CFRelease(source);
    if (!rawImage) return sourceData;

    size_t pixelW = CGImageGetWidth(rawImage);
    size_t pixelH = CGImageGetHeight(rawImage);
    CGImageRef finalImage = CGImageRetain(rawImage);
    NSString *summary = nil;

    if ([C60AutoAI isEnabled]) {
        @try {
            C60AutoAIResult *analysis = [C60AutoAI analyzeImage:rawImage metadata:origProps];
            CIContext *ciContext = CocxacePhotoCIContext();
            if (analysis && ciContext) {
                CIImage *input = [CIImage imageWithCGImage:rawImage options:nil];
                CIImage *output = [C60AutoAI applyResult:analysis toImage:input];
                if (output) {
                    CGRect extent = output.extent;
                    if (!CGRectIsEmpty(extent) && CGRectGetWidth(extent) >= 1.0 && CGRectGetHeight(extent) >= 1.0) {
                        CGImageRef enhanced = [ciContext createCGImage:output fromRect:extent];
                        if (enhanced) {
                            CGImageRelease(finalImage);
                            finalImage = enhanced;
                            summary = analysis.summary;
                        }
                    }
                }
            }
        } @catch (NSException *e) {
            CocxaceLog(@"Cam60", @"error", @"ai", @"enhance exception: %@", e);
        }
    } else {
        summary = @"AI disabled (raw pipeline)";
    }

    NSMutableData *encoded = [NSMutableData data];
    NSData *result = nil;
    CGImageDestinationRef destination = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)encoded,
                                                                          CFSTR("public.jpeg"), 1, NULL);
    if (destination) {
        // Preserve full EXIF, TIFF and orientation metadata so portrait shots stay upright.
        NSMutableDictionary *properties = origProps ? [origProps mutableCopy] : [NSMutableDictionary dictionary];
        properties[(__bridge NSString *)kCGImageDestinationLossyCompressionQuality] = @0.97;
        CGImageDestinationAddImage(destination, finalImage, (__bridge CFDictionaryRef)properties);
        if (CGImageDestinationFinalize(destination) && encoded.length > 0) {
            result = [encoded copy];
        }
        CFRelease(destination);
    }
    CGImageRelease(finalImage);
    CGImageRelease(rawImage);

    if (!result) {
        if (outSummary) *outSummary = @"enhance failed (raw fallback)";
        return sourceData;
    }
    if (outSummary) {
        *outSummary = [NSString stringWithFormat:@"%@ px=%zux%zu bytes=%lu",
                       summary ?: @"raw", pixelW, pixelH, (unsigned long)result.length];
    }
    return result;
}

#pragma mark - Camera implementation

@implementation CocxaceCameraViewController

- (BOOL)prefersStatusBarHidden {
    return YES;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskPortrait;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];
    self.sessionQueue = dispatch_queue_create("com.cocxace.cam60.camera.session", DISPATCH_QUEUE_SERIAL);
    self.photoProcessingQueue = dispatch_queue_create("com.cocxace.cam60.photo.processing", DISPATCH_QUEUE_SERIAL);
    self.captureMode = CocxaceCaptureModePhoto;
    self.flashChoice = 0;
    self.timerChoice = 0;
    self.gridEnabled = NO;
    self.currentZoom = 1.0;
    self.baseZoom = 1.0;
    self.zoomPills = [NSMutableArray array];
    self.zoomFactors = [NSMutableArray array];

    [self buildInterface];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(appWillResignActive:)
                                                 name:UIApplicationWillResignActiveNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(subjectAreaDidChange:)
                                                 name:AVCaptureDeviceSubjectAreaDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(sessionRuntimeError:)
                                                 name:AVCaptureSessionRuntimeErrorNotification
                                               object:nil];
    CocxaceLog(@"Cam60", @"info", @"launch", @"Cam60 camera app opened on iOS %@", [[UIDevice currentDevice] systemVersion]);
    [self requestAccessAndStart];
}

- (void)sessionRuntimeError:(NSNotification *)note {
    NSError *err = note.userInfo[AVCaptureSessionErrorKey];
    CocxaceLog(@"Cam60", @"error", @"session", @"runtime error: %@", err ?: @"unknown");
    dispatch_async(self.sessionQueue, ^{
        AVCaptureSession *s = self.session;
        if (s && !s.isRunning) {
            @try { [s startRunning]; } @catch (NSException *e) {}
        }
    });
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_recordingTimer invalidate];
    [_countdownTimer invalidate];
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
}

- (CocxacePillButton *)makePillWithTitle:(NSString *)title action:(SEL)action {
    CocxacePillButton *button = [[CocxacePillButton alloc] initWithFrame:CGRectZero title:title];
    if (action) {
        [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    }
    [self.view addSubview:button];
    return button;
}

- (void)buildInterface {
    self.previewContainer = [[UIView alloc] initWithFrame:self.view.bounds];
    self.previewContainer.backgroundColor = [UIColor blackColor];
    self.previewContainer.clipsToBounds = YES;
    self.previewContainer.userInteractionEnabled = YES;
    [self.view addSubview:self.previewContainer];

    self.previewLayer = [AVCaptureVideoPreviewLayer layer];
    self.previewLayer.videoGravity = AVLayerVideoGravityResizeAspectFill;
    self.previewLayer.frame = self.previewContainer.bounds;
    [self.previewContainer.layer addSublayer:self.previewLayer];

    self.gridLayer = [CAShapeLayer layer];
    self.gridLayer.fillColor = [UIColor clearColor].CGColor;
    self.gridLayer.strokeColor = [UIColor colorWithWhite:1.0 alpha:0.32].CGColor;
    self.gridLayer.lineWidth = 0.7;
    self.gridLayer.hidden = YES;
    [self.previewContainer.layer addSublayer:self.gridLayer];

    // Top glass pills
    self.flashButton = [self makePillWithTitle:@"FLASH AUTO" action:@selector(flashButtonTapped)];
    self.timerButton = [self makePillWithTitle:@"TIMER OFF" action:@selector(timerButtonTapped)];
    self.gridButton = [self makePillWithTitle:@"GRID OFF" action:@selector(gridButtonTapped)];
    self.fpsButton = [self makePillWithTitle:@"8MP MAX" action:@selector(fpsButtonTapped)];
    self.settingsButton = [self makePillWithTitle:@"SET" action:@selector(openSettings)];

    // Zoom bar (focal length pills)
    self.zoomBar = [[UIView alloc] initWithFrame:CGRectZero];
    self.zoomBar.backgroundColor = [UIColor clearColor];
    [self.view addSubview:self.zoomBar];

    // Recording control panel (glass round buttons), replaces zoom bar while recording
    self.recordingPanel = [[UIView alloc] initWithFrame:CGRectZero];
    self.recordingPanel.backgroundColor = [UIColor clearColor];
    self.recordingPanel.hidden = YES;
    [self.view addSubview:self.recordingPanel];

    self.recordingTorchButton = [[CocxacePillButton alloc] initWithFrame:CGRectZero title:@"TORCH"];
    self.recordingTorchButton.glassCornerRadius = 22.0;
    self.recordingTorchButton.titleLabel.font = [UIFont boldSystemFontOfSize:8.5];
    [self.recordingTorchButton addTarget:self action:@selector(flashButtonTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.recordingPanel addSubview:self.recordingTorchButton];

    self.recordingGridButton = [[CocxacePillButton alloc] initWithFrame:CGRectZero title:@"GRID"];
    self.recordingGridButton.glassCornerRadius = 22.0;
    self.recordingGridButton.titleLabel.font = [UIFont boldSystemFontOfSize:8.5];
    [self.recordingGridButton addTarget:self action:@selector(gridButtonTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.recordingPanel addSubview:self.recordingGridButton];

    // Recording indicator pill
    self.recordingPill = [[CocxaceGlassView alloc] initWithFrame:CGRectZero];
    self.recordingPill.cornerRadius = 14.0;
    self.recordingPill.hidden = YES;
    self.recordingPill.userInteractionEnabled = NO;
    [self.view addSubview:self.recordingPill];

    self.recordingDot = [[UIView alloc] initWithFrame:CGRectZero];
    self.recordingDot.backgroundColor = [UIColor colorWithRed:1.0 green:0.23 blue:0.19 alpha:1.0];
    self.recordingDot.layer.cornerRadius = 4.0;
    [self.recordingPill addSubview:self.recordingDot];

    self.recordingTimeLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.recordingTimeLabel.text = @"00:00";
    self.recordingTimeLabel.textColor = [UIColor whiteColor];
    self.recordingTimeLabel.font = [UIFont monospacedDigitSystemFontOfSize:13.0 weight:UIFontWeightSemibold];
    [self.recordingPill addSubview:self.recordingTimeLabel];

    // Status toast
    self.statusLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.statusLabel.textColor = [UIColor whiteColor];
    self.statusLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightSemibold];
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    self.statusLabel.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.5];
    self.statusLabel.layer.cornerRadius = 13.0;
    self.statusLabel.layer.masksToBounds = YES;
    self.statusLabel.adjustsFontSizeToFitWidth = YES;
    self.statusLabel.minimumScaleFactor = 0.7;
    self.statusLabel.hidden = YES;
    [self.view addSubview:self.statusLabel];

    // Self-timer countdown
    self.countdownLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.countdownLabel.textColor = [UIColor whiteColor];
    self.countdownLabel.font = [UIFont boldSystemFontOfSize:72.0];
    self.countdownLabel.textAlignment = NSTextAlignmentCenter;
    self.countdownLabel.shadowColor = [UIColor blackColor];
    self.countdownLabel.shadowOffset = CGSizeMake(0.0, 2.0);
    self.countdownLabel.alpha = 0.0;
    self.countdownLabel.hidden = YES;
    self.countdownLabel.userInteractionEnabled = NO;
    [self.view addSubview:self.countdownLabel];

    // Permission / error message
    self.messageLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.messageLabel.textColor = [UIColor whiteColor];
    self.messageLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightMedium];
    self.messageLabel.textAlignment = NSTextAlignmentCenter;
    self.messageLabel.numberOfLines = 0;
    [self.view addSubview:self.messageLabel];

    // Tap-to-focus box
    self.focusBox = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 64.0, 64.0)];
    self.focusBox.backgroundColor = [UIColor clearColor];
    self.focusBox.layer.borderColor = CocxaceAccentColor().CGColor;
    self.focusBox.layer.borderWidth = 1.5;
    self.focusBox.layer.cornerRadius = 4.0;
    self.focusBox.hidden = YES;
    self.focusBox.userInteractionEnabled = NO;
    [self.view addSubview:self.focusBox];

    // Shutter button (white circle, turns into red stop square while recording)
    self.shutterButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.shutterButton.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.14];
    self.shutterButton.layer.cornerRadius = 39.0;
    self.shutterButton.layer.borderWidth = 3.0;
    self.shutterButton.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.92].CGColor;
    [self.shutterButton addTarget:self action:@selector(shutterTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.shutterButton];

    self.shutterWhiteCircle = [[UIView alloc] initWithFrame:CGRectZero];
    self.shutterWhiteCircle.backgroundColor = [UIColor whiteColor];
    self.shutterWhiteCircle.layer.cornerRadius = 30.0;
    self.shutterWhiteCircle.userInteractionEnabled = NO;
    [self.shutterButton addSubview:self.shutterWhiteCircle];

    self.shutterRedSquare = [[UIView alloc] initWithFrame:CGRectZero];
    self.shutterRedSquare.backgroundColor = [UIColor colorWithRed:1.0 green:0.23 blue:0.19 alpha:1.0];
    self.shutterRedSquare.layer.cornerRadius = 8.0;
    self.shutterRedSquare.userInteractionEnabled = NO;
    self.shutterRedSquare.alpha = 0.0;
    [self.shutterButton addSubview:self.shutterRedSquare];

    // Thumbnail (round-corner glass square)
    self.thumbnailButton = [[CocxacePillButton alloc] initWithFrame:CGRectZero title:@""];
    self.thumbnailButton.glassCornerRadius = 13.0;
    self.thumbnailButton.clipsToBounds = YES;
    self.thumbnailButton.layer.cornerRadius = 13.0;
    self.thumbnailButton.layer.masksToBounds = YES;
    self.thumbnailButton.layer.borderWidth = 1.0;
    self.thumbnailButton.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.34].CGColor;
    self.thumbnailButton.imageView.contentMode = UIViewContentModeScaleAspectFill;
    [self.thumbnailButton addTarget:self action:@selector(thumbnailTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.thumbnailButton];

    self.thumbnailBadge = [[UILabel alloc] initWithFrame:CGRectZero];
    self.thumbnailBadge.text = @"VIDEO";
    self.thumbnailBadge.textColor = [UIColor whiteColor];
    self.thumbnailBadge.font = [UIFont boldSystemFontOfSize:6.5];
    self.thumbnailBadge.textAlignment = NSTextAlignmentCenter;
    self.thumbnailBadge.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.72];
    self.thumbnailBadge.layer.cornerRadius = 3.0;
    self.thumbnailBadge.layer.masksToBounds = YES;
    self.thumbnailBadge.hidden = YES;
    self.thumbnailBadge.userInteractionEnabled = NO;
    [self.thumbnailButton addSubview:self.thumbnailBadge];

    // Flip camera
    self.flipButton = [[CocxacePillButton alloc] initWithFrame:CGRectZero title:@"FLIP"];
    self.flipButton.glassCornerRadius = 24.0;
    [self.flipButton addTarget:self action:@selector(toggleCamera) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.flipButton];

    // Mode tabs: VIDEO (left) / PHOTO (right)
    self.videoTab = [UIButton buttonWithType:UIButtonTypeCustom];
    [self.videoTab setTitle:@"VIDEO" forState:UIControlStateNormal];
    self.videoTab.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
    self.videoTab.tag = 1;
    [self.videoTab addTarget:self action:@selector(modeTabTapped:) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.videoTab];

    self.photoTab = [UIButton buttonWithType:UIButtonTypeCustom];
    [self.photoTab setTitle:@"PHOTO" forState:UIControlStateNormal];
    self.photoTab.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
    self.photoTab.tag = 0;
    [self.photoTab addTarget:self action:@selector(modeTabTapped:) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.photoTab];

    // Photo capture flash overlay
    self.flashView = [[UIView alloc] initWithFrame:self.view.bounds];
    self.flashView.backgroundColor = [UIColor whiteColor];
    self.flashView.alpha = 0.0;
    self.flashView.userInteractionEnabled = NO;
    [self.view addSubview:self.flashView];

    // Gestures on the viewfinder
    UITapGestureRecognizer *singleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleSingleTap:)];
    singleTap.numberOfTapsRequired = 1;
    UITapGestureRecognizer *doubleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleDoubleTap:)];
    doubleTap.numberOfTapsRequired = 2;
    [singleTap requireGestureRecognizerToFail:doubleTap];
    UIPinchGestureRecognizer *pinch = [[UIPinchGestureRecognizer alloc] initWithTarget:self action:@selector(handlePinch:)];
    [self.previewContainer addGestureRecognizer:singleTap];
    [self.previewContainer addGestureRecognizer:doubleTap];
    [self.previewContainer addGestureRecognizer:pinch];

    [self updateModeTabs];
    [self updateTopControls];
    [self updateRecordingUI];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (self.sessionConfigured) {
        [self runSession];
    }
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self cancelCountdown];
    [self endZoomDialInteraction];
    [self.recordingTimer invalidate];
    self.recordingTimer = nil;
    if (self.torchOn) {
        [self setTorchMode:NO];
        self.torchOn = NO;
        [self updateTopControls];
    }
    AVCaptureSession *session = self.session;
    if (session && session.isRunning) {
        dispatch_async(self.sessionQueue, ^{
            [session stopRunning];
        });
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];

    UIEdgeInsets safe = UIEdgeInsetsZero;
    // Runtime safe-area check without @available: the Theos clang-11
    // toolchain does not link ___isOSVersionAtLeast for @available.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunguarded-availability"
#pragma clang diagnostic ignored "-Wunguarded-availability-new"
#pragma clang diagnostic ignored "-Wpartial-availability"
    if ([self.view respondsToSelector:NSSelectorFromString(@"safeAreaInsets")]) {
        safe = self.view.safeAreaInsets;
    }
#pragma clang diagnostic pop
    CGFloat W = self.view.bounds.size.width;
    CGFloat H = self.view.bounds.size.height;

    self.previewContainer.frame = self.view.bounds;
    self.previewLayer.frame = self.previewContainer.bounds;
    self.flashView.frame = self.view.bounds;

    // Rule-of-thirds grid
    UIBezierPath *path = [UIBezierPath bezierPath];
    for (int i = 1; i <= 2; i++) {
        CGFloat x = self.previewContainer.bounds.size.width * (CGFloat)i / 3.0;
        [path moveToPoint:CGPointMake(x, 0.0)];
        [path addLineToPoint:CGPointMake(x, self.previewContainer.bounds.size.height)];
        CGFloat y = self.previewContainer.bounds.size.height * (CGFloat)i / 3.0;
        [path moveToPoint:CGPointMake(0.0, y)];
        [path addLineToPoint:CGPointMake(self.previewContainer.bounds.size.width, y)];
    }
    self.gridLayer.frame = self.previewContainer.bounds;
    self.gridLayer.path = path.CGPath;
    self.gridLayer.hidden = !self.gridEnabled;

    // Top glass pills: Flash/Torch, Timer, Grid, FPS, Settings
    CGFloat margin = 8.0;
    CGFloat topY = safe.top + 10.0;
    CGFloat pillH = 30.0;
    CGFloat gap = 4.0;
    CGFloat usable = W - margin * 2.0 - gap * 4.0;
    CGFloat widths[5] = { 0.27, 0.24, 0.19, 0.15, 0.15 };
    NSArray *pills = @[ self.flashButton, self.timerButton, self.gridButton, self.fpsButton, self.settingsButton ];
    CGFloat px = margin;
    for (NSUInteger i = 0; i < pills.count; i++) {
        UIButton *button = pills[i];
        CGFloat pw = floor(usable * widths[i]);
        button.frame = CGRectMake(px, topY, pw, pillH);
        px += pw + gap;
    }

    // Recording indicator pill
    self.recordingPill.frame = CGRectMake((W - 96.0) / 2.0, topY + pillH + 8.0, 96.0, 28.0);
    self.recordingDot.frame = CGRectMake(14.0, 10.0, 8.0, 8.0);
    self.recordingTimeLabel.frame = CGRectMake(28.0, 0.0, 60.0, 28.0);

    // Bottom controls
    CGFloat bottom = H - safe.bottom;
    CGFloat modeH = 32.0;
    CGFloat modeY = bottom - modeH - 10.0;
    self.videoTab.frame = CGRectMake(W / 2.0 - 80.0, modeY, 72.0, modeH);
    self.photoTab.frame = CGRectMake(W / 2.0 + 8.0, modeY, 72.0, modeH);

    CGFloat rowCenterY = bottom - 112.0;
    self.shutterButton.frame = CGRectMake((W - 78.0) / 2.0, rowCenterY - 39.0, 78.0, 78.0);
    self.shutterWhiteCircle.frame = CGRectMake(9.0, 9.0, 60.0, 60.0);
    self.shutterRedSquare.frame = CGRectMake(24.0, 24.0, 30.0, 30.0);

    self.thumbnailButton.frame = CGRectMake(20.0, rowCenterY - 24.0, 48.0, 48.0);
    self.thumbnailBadge.frame = CGRectMake(21.0, 33.0, 25.0, 11.0);
    self.flipButton.frame = CGRectMake(W - 20.0 - 48.0, rowCenterY - 24.0, 48.0, 48.0);

    CGFloat zoomY = rowCenterY - 39.0 - 10.0 - 32.0;
    self.zoomBar.frame = CGRectMake(0.0, zoomY, W, 32.0);
    [self layoutZoomPills];

    self.recordingPanel.frame = CGRectMake(0.0, zoomY - 6.0, W, 44.0);
    self.recordingTorchButton.frame = CGRectMake(W / 2.0 - 54.0, 0.0, 44.0, 44.0);
    self.recordingGridButton.frame = CGRectMake(W / 2.0 + 10.0, 0.0, 44.0, 44.0);

    self.statusLabel.frame = CGRectMake((W - 196.0) / 2.0, zoomY - 36.0, 196.0, 26.0);
    self.countdownLabel.frame = CGRectMake(0.0, H * 0.27, W, 90.0);
    self.messageLabel.frame = CGRectMake(24.0, H * 0.32, W - 48.0, 130.0);
}

- (void)layoutZoomPills {
    NSUInteger count = self.zoomPills.count;
    if (count == 0) return;
    CGFloat barWidth = self.zoomBar.bounds.size.width;
    CGFloat pillH = 32.0;
    CGFloat pillW = (count >= 4) ? 46.0 : 52.0;
    CGFloat gap = 8.0;
    CGFloat total = count * pillW + (count - 1) * gap;
    CGFloat x = floor((barWidth - total) / 2.0);
    for (UIButton *button in self.zoomPills) {
        button.frame = CGRectMake(x, 0.0, pillW, pillH);
        x += pillW + gap;
    }
}

#pragma mark - Session

- (void)requestAccessAndStart {
    AVAuthorizationStatus status = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo];
    if (status == AVAuthorizationStatusAuthorized) {
        [self startSession];
    } else if (status == AVAuthorizationStatusNotDetermined) {
        __weak CocxaceCameraViewController *weakSelf = self;
        [AVCaptureDevice requestAccessForMediaType:AVMediaTypeVideo completionHandler:^(BOOL granted) {
            dispatch_async(dispatch_get_main_queue(), ^{
                CocxaceCameraViewController *strongSelf = weakSelf;
                if (!strongSelf) return;
                if (granted) {
                    [strongSelf startSession];
                } else {
                    strongSelf.messageLabel.text = @"Camera access is disabled. Enable it in Settings > Privacy > Camera.";
                    CocxaceLog(@"Cam60", @"error", @"permission", @"camera access denied");
                }
            });
        }];
    } else {
        self.messageLabel.text = @"Camera access is disabled. Enable it in Settings > Privacy > Camera.";
        CocxaceLog(@"Cam60", @"error", @"permission", @"camera access restricted");
    }
}

#pragma mark - Capture formats

// Highest-resolution still format: 3264x2448 (8 MP) on the iPhone 5s back
// camera. Used in Photo mode so stills are captured at full sensor resolution.
- (AVCaptureDeviceFormat *)bestStillFormatForDevice:(AVCaptureDevice *)device {
    if (!device) return nil;
    AVCaptureDeviceFormat *best = nil;
    long long bestScore = 0;
    for (AVCaptureDeviceFormat *format in device.formats) {
        CMVideoDimensions dims = CMVideoFormatDescriptionGetDimensions(format.formatDescription);
        long long pixels = (long long)dims.width * (long long)dims.height;
        if (pixels <= 0) continue;
        double maxFps = 0.0;
        for (AVFrameRateRange *range in format.videoSupportedFrameRateRanges) {
            if (range.maxFrameRate > maxFps) maxFps = range.maxFrameRate;
        }
        // Resolution dominates; a usable frame rate breaks ties.
        long long score = pixels * 1000 + (long long)llround(MIN(maxFps, 60.0) * 10.0);
        if (maxFps < 15.0) score /= 2;
        if (score > bestScore) {
            bestScore = score;
            best = format;
        }
    }
    return best;
}

// Video format selector honoring videoPresetMode:
//  0 = 1080p60, 1 = 1080p30, 2 = 720p60, 3 = 720p120 (Slow-Mo on A7)
- (AVCaptureDeviceFormat *)bestVideoFormatForDevice:(AVCaptureDevice *)device targetFPS:(int *)outFPS {
    if (!device) return nil;
    NSInteger mode = self.videoPresetMode;
    int wantW = (mode <= 1) ? 1920 : 1280;
    int wantH = (mode <= 1) ? 1080 : 720;
    int wantFPS = (mode == 0 || mode == 2) ? 60 : ((mode == 3) ? 120 : 30);

    AVCaptureDeviceFormat *exact = nil;
    AVCaptureDeviceFormat *exact60 = nil;
    AVCaptureDeviceFormat *fallback60 = nil;
    long long fallback60Pixels = 0;
    AVCaptureDeviceFormat *exact30 = nil;
    AVCaptureDeviceFormat *fallback30 = nil;
    long long fallback30Pixels = 0;

    for (AVCaptureDeviceFormat *format in device.formats) {
        CMVideoDimensions dims = CMVideoFormatDescriptionGetDimensions(format.formatDescription);
        long long pixels = (long long)dims.width * (long long)dims.height;
        if (dims.width < 640 || dims.height < 480) continue;
        BOOL is1080 = (dims.width == 1920 && dims.height == 1080);
        BOOL isVideoSized = (dims.width <= 1920 && dims.height <= 1080 && dims.width >= 1280 && dims.height >= 720);
        double fmtMax = 0.0;
        for (AVFrameRateRange *range in format.videoSupportedFrameRateRanges) {
            if (range.maxFrameRate > fmtMax) fmtMax = range.maxFrameRate;
        }
        if (dims.width == wantW && dims.height == wantH && fmtMax >= (double)wantFPS - 1.0) {
            if (!exact) exact = format;
        }
        if (fmtMax >= 59.0) {
            if (is1080) {
                if (!exact60) exact60 = format;
            } else if (isVideoSized && pixels > fallback60Pixels) {
                fallback60 = format;
                fallback60Pixels = pixels;
            }
        }
        if (fmtMax >= 29.0 && isVideoSized) {
            if (is1080) {
                if (!exact30) exact30 = format;
            } else if (pixels > fallback30Pixels) {
                fallback30 = format;
                fallback30Pixels = pixels;
            }
        }
    }
    if (exact) {
        if (outFPS) *outFPS = wantFPS;
        return exact;
    }
    AVCaptureDeviceFormat *chosen = exact60 ?: fallback60 ?: exact30 ?: fallback30 ?: device.activeFormat;
    if (outFPS) {
        double maxFps = 0.0;
        for (AVFrameRateRange *range in chosen.videoSupportedFrameRateRanges) {
            if (range.maxFrameRate > maxFps) maxFps = range.maxFrameRate;
        }
        if (wantFPS >= 120 && maxFps >= 119.0) *outFPS = 120;
        else if (wantFPS >= 60 && maxFps >= 59.0) *outFPS = 60;
        else if (maxFps >= 29.0) *outFPS = 30;
        else *outFPS = 0;
    }
    return chosen;
}

- (void)applyISPDefaultsToDevice:(AVCaptureDevice *)device {
    if (!device) return;
    NSError *error = nil;
    if (![device lockForConfiguration:&error]) {
        return;
    }
    @try {
        if ([device isFocusModeSupported:AVCaptureFocusModeContinuousAutoFocus]) {
            device.focusMode = AVCaptureFocusModeContinuousAutoFocus;
        }
        if ([device isExposureModeSupported:AVCaptureExposureModeContinuousAutoExposure]) {
            device.exposureMode = AVCaptureExposureModeContinuousAutoExposure;
        }
        if ([device isWhiteBalanceModeSupported:AVCaptureWhiteBalanceModeContinuousAutoWhiteBalance]) {
            device.whiteBalanceMode = AVCaptureWhiteBalanceModeContinuousAutoWhiteBalance;
        }
        if ([device respondsToSelector:@selector(setSubjectAreaChangeMonitoringEnabled:)]) {
            device.subjectAreaChangeMonitoringEnabled = YES;
        }
        if ([device respondsToSelector:@selector(isLowLightBoostSupported)] && device.isLowLightBoostSupported &&
            [device respondsToSelector:@selector(setAutomaticallyEnablesLowLightBoostWhenAvailable:)]) {
            device.automaticallyEnablesLowLightBoostWhenAvailable = YES;
        }
    } @catch (NSException *e) {
        CocxaceLog(@"Cam60", @"error", @"isp", @"applyISPDefaults failed: %@", e);
    }
    [device unlockForConfiguration];
}

- (void)applyFormatToDevice:(AVCaptureDevice *)device forMode:(CocxaceCaptureMode)mode {
    if (!device) return;
    if (mode == CocxaceCaptureModePhoto) {
        // Photo mode uses AVCaptureSessionPresetPhoto so the Apple ISP automatically
        // chooses the full 8 MP sensor still format, optical/digital stabilization,
        // and unrestricted low-light shutter times without conflicting with video outputs.
        [self applyISPDefaultsToDevice:device];
        return;
    }

    NSError *error = nil;
    if (![device lockForConfiguration:&error]) {
        CocxaceLog(@"Cam60", @"error", @"format", @"lock failed: %@", error ?: @"unknown");
        return;
    }
    @try {
        int requestedFPS = 30;
        AVCaptureDeviceFormat *chosen = [self bestVideoFormatForDevice:device targetFPS:&requestedFPS];
        if (chosen && device.activeFormat != chosen) {
            device.activeFormat = chosen;
        }

        AVCaptureDeviceFormat *active = device.activeFormat;
        double maxFps = 0.0;
        for (AVFrameRateRange *range in active.videoSupportedFrameRateRanges) {
            if (range.maxFrameRate > maxFps) maxFps = range.maxFrameRate;
        }
        int fps = requestedFPS;
        if (fps <= 0) fps = (maxFps >= 59.0) ? 60 : ((maxFps >= 29.0) ? 30 : 0);

        BOOL supported = NO;
        if (fps > 0) {
            for (AVFrameRateRange *range in active.videoSupportedFrameRateRanges) {
                if ((double)fps >= range.minFrameRate - 0.01 && (double)fps <= range.maxFrameRate + 0.01) {
                    supported = YES;
                    break;
                }
            }
        }
        if (fps > 0 && supported) {
            device.activeVideoMinFrameDuration = CMTimeMake(1, fps);
            device.activeVideoMaxFrameDuration = CMTimeMake(1, fps);
        }

        if ([device isFocusModeSupported:AVCaptureFocusModeContinuousAutoFocus]) {
            device.focusMode = AVCaptureFocusModeContinuousAutoFocus;
        }
        if ([device isExposureModeSupported:AVCaptureExposureModeContinuousAutoExposure]) {
            device.exposureMode = AVCaptureExposureModeContinuousAutoExposure;
        }
        if ([device isWhiteBalanceModeSupported:AVCaptureWhiteBalanceModeContinuousAutoWhiteBalance]) {
            device.whiteBalanceMode = AVCaptureWhiteBalanceModeContinuousAutoWhiteBalance;
        }
        if ([device respondsToSelector:@selector(setSubjectAreaChangeMonitoringEnabled:)]) {
            device.subjectAreaChangeMonitoringEnabled = YES;
        }
        if ([device respondsToSelector:@selector(isLowLightBoostSupported)] && device.isLowLightBoostSupported &&
            [device respondsToSelector:@selector(setAutomaticallyEnablesLowLightBoostWhenAvailable:)]) {
            device.automaticallyEnablesLowLightBoostWhenAvailable = YES;
        }

        CMVideoDimensions dims = CMVideoFormatDescriptionGetDimensions(active.formatDescription);
        CocxaceLog(@"Cam60", @"info", @"format", @"mode=video format=%dx%d fps=%d maxFps=%.0f",
                   dims.width, dims.height, fps, maxFps);
    } @catch (NSException *e) {
        CocxaceLog(@"Cam60", @"error", @"format", @"apply failed: %@", e);
    }
    [device unlockForConfiguration];
}

// Must be called on sessionQueue (or before session starts running).
- (void)configureSession:(AVCaptureSession *)session
                  device:(AVCaptureDevice *)device
                 forMode:(CocxaceCaptureMode)mode {
    if (!session || !device) return;
    @try {
        [session beginConfiguration];
        if (mode == CocxaceCaptureModePhoto) {
            if (self.movieOutput && [session.outputs containsObject:self.movieOutput]) {
                [session removeOutput:self.movieOutput];
            }
            if ([session canSetSessionPreset:AVCaptureSessionPresetPhoto]) {
                session.sessionPreset = AVCaptureSessionPresetPhoto;
            } else if ([session canSetSessionPreset:AVCaptureSessionPresetHigh]) {
                session.sessionPreset = AVCaptureSessionPresetHigh;
            }
            if (self.stillOutput && ![session.outputs containsObject:self.stillOutput] && [session canAddOutput:self.stillOutput]) {
                [session addOutput:self.stillOutput];
            }
            [self applyISPDefaultsToDevice:device];
        } else {
            if (self.stillOutput && [session.outputs containsObject:self.stillOutput]) {
                [session removeOutput:self.stillOutput];
            }
            if ([session canSetSessionPreset:AVCaptureSessionPresetInputPriority]) {
                session.sessionPreset = AVCaptureSessionPresetInputPriority;
            } else if ([session canSetSessionPreset:AVCaptureSessionPresetHigh]) {
                session.sessionPreset = AVCaptureSessionPresetHigh;
            }
            if (self.movieOutput && ![session.outputs containsObject:self.movieOutput] && [session canAddOutput:self.movieOutput]) {
                [session addOutput:self.movieOutput];
            }
            [self applyFormatToDevice:device forMode:CocxaceCaptureModeVideo];
        }
        [session commitConfiguration];
    } @catch (NSException *e) {
        CocxaceLog(@"Cam60", @"error", @"session", @"configureSession exception: %@", e);
        @try { [session commitConfiguration]; } @catch (NSException *ignored) {}
    }
}

- (void)updateFPSLabel:(AVCaptureDevice *)device {
    if (self.captureMode == CocxaceCaptureModePhoto) {
        if (device && device.activeFormat) {
            CMVideoDimensions dims = {0, 0};
            if ([device.activeFormat respondsToSelector:@selector(highResolutionStillImageDimensions)]) {
                dims = device.activeFormat.highResolutionStillImageDimensions;
            }
            if (dims.width <= 0 || dims.height <= 0) {
                dims = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription);
            }
            double mp = ((double)dims.width * (double)dims.height) / 1000000.0;
            NSString *label = (mp >= 2.0) ? [NSString stringWithFormat:@"%.0fMP MAX", mp]
                                          : [NSString stringWithFormat:@"%.1fMP", mp];
            [self.fpsButton setTitle:label forState:UIControlStateNormal];
        } else {
            [self.fpsButton setTitle:@"8MP MAX" forState:UIControlStateNormal];
        }
        [self.fpsButton setTitleColor:CocxaceAccentColor() forState:UIControlStateNormal];
        return;
    }

    double fps = 0.0;
    int height = 1080;
    if (device) {
        CMTime duration = device.activeVideoMinFrameDuration;
        double seconds = CMTimeGetSeconds(duration);
        if (CMTIME_IS_VALID(duration) && seconds > 0.0) {
            fps = 1.0 / seconds;
        }
        if (device.activeFormat) {
            CMVideoDimensions dims = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription);
            if (dims.height > 0) height = dims.height;
        }
    }
    if (fps >= 1.0) {
        NSString *resTag = (height >= 1080) ? @"HD" : [NSString stringWithFormat:@"%d", height];
        [self.fpsButton setTitle:[NSString stringWithFormat:@"%@ %.0f", resTag, fps] forState:UIControlStateNormal];
        UIColor *color = (fps >= 59.0) ? [UIColor colorWithRed:0.35 green:1.0 blue:0.55 alpha:1.0]
                                       : [UIColor colorWithRed:1.0 green:0.72 blue:0.25 alpha:1.0];
        [self.fpsButton setTitleColor:color forState:UIControlStateNormal];
    } else {
        [self.fpsButton setTitle:@"-- FPS" forState:UIControlStateNormal];
        [self.fpsButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    }
}

- (void)fpsButtonTapped {
    if (self.isRecording || self.isCapturingPhoto || self.countdownTimer) return;
    AVCaptureDevice *device = self.videoDevice;
    if (!device) return;
    if (self.captureMode == CocxaceCaptureModePhoto) {
        CMVideoDimensions dims = {0, 0};
        if (device.activeFormat && [device.activeFormat respondsToSelector:@selector(highResolutionStillImageDimensions)]) {
            dims = device.activeFormat.highResolutionStillImageDimensions;
        }
        if (dims.width <= 0 || dims.height <= 0) {
            dims = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription);
        }
        [self showStatus:[NSString stringWithFormat:@"Photo %dx%d Full Res", dims.width, dims.height]];
        return;
    }

    // Check whether device supports 120 fps slow-mo before including mode 3 in cycle.
    BOOL has120 = NO;
    for (AVCaptureDeviceFormat *f in device.formats) {
        for (AVFrameRateRange *r in f.videoSupportedFrameRateRanges) {
            if (r.maxFrameRate >= 119.0) { has120 = YES; break; }
        }
        if (has120) break;
    }
    NSInteger count = has120 ? 4 : 3;
    self.videoPresetMode = (self.videoPresetMode + 1) % count;
    [self reconfigureDeviceForCurrentModeWithCompletion:^{
        AVCaptureDevice *dev = self.videoDevice;
        if (!dev || !dev.activeFormat) return;
        CMVideoDimensions dims = CMVideoFormatDescriptionGetDimensions(dev.activeFormat.formatDescription);
        double seconds = CMTimeGetSeconds(dev.activeVideoMinFrameDuration);
        double actualFps = (seconds > 0.0) ? (1.0 / seconds) : 30.0;
        [self showStatus:[NSString stringWithFormat:@"%dp · %.0f FPS", dims.height, actualFps]];
    }];
}

- (void)subjectAreaDidChange:(NSNotification *)note {
    AVCaptureDevice *device = self.videoDevice;
    if (!device || self.isCapturingPhoto) return;
    NSError *err = nil;
    if ([device lockForConfiguration:&err]) {
        if ([device isFocusPointOfInterestSupported] && [device isFocusModeSupported:AVCaptureFocusModeContinuousAutoFocus]) {
            device.focusPointOfInterest = CGPointMake(0.5, 0.5);
            device.focusMode = AVCaptureFocusModeContinuousAutoFocus;
        }
        if ([device isExposurePointOfInterestSupported] && [device isExposureModeSupported:AVCaptureExposureModeContinuousAutoExposure]) {
            device.exposurePointOfInterest = CGPointMake(0.5, 0.5);
            device.exposureMode = AVCaptureExposureModeContinuousAutoExposure;
        }
        [device unlockForConfiguration];
    }
}

- (void)startSession {
    if (self.sessionConfigured) {
        [self runSession];
        return;
    }

    __weak CocxaceCameraViewController *weakSelf = self;
    dispatch_async(self.sessionQueue, ^{
        CocxaceCameraViewController *strongSelf = weakSelf;
        if (!strongSelf || strongSelf.sessionConfigured) return;

        @try {
            AVCaptureDevice *device = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
            if (!device) {
                CocxaceLog(@"Cam60", @"error", @"camera", @"no camera device");
                dispatch_async(dispatch_get_main_queue(), ^{
                    strongSelf.messageLabel.text = @"No camera is available on this device.";
                });
                return;
            }

            NSError *error = nil;
            AVCaptureDeviceInput *input = [AVCaptureDeviceInput deviceInputWithDevice:device error:&error];
            if (!input) {
                CocxaceLog(@"Cam60", @"error", @"camera", @"input failed: %@", error ?: @"unknown");
                NSString *msg = [NSString stringWithFormat:@"Camera could not start: %@", error.localizedDescription ?: @"unknown error"];
                dispatch_async(dispatch_get_main_queue(), ^{
                    strongSelf.messageLabel.text = msg;
                });
                return;
            }

            AVCaptureSession *session = [[AVCaptureSession alloc] init];
            [session beginConfiguration];
            if ([session canSetSessionPreset:AVCaptureSessionPresetPhoto]) {
                session.sessionPreset = AVCaptureSessionPresetPhoto;
            } else if ([session canSetSessionPreset:AVCaptureSessionPresetHigh]) {
                session.sessionPreset = AVCaptureSessionPresetHigh;
            }
            if (![session canAddInput:input]) {
                [session commitConfiguration];
                CocxaceLog(@"Cam60", @"error", @"camera", @"session rejected video input");
                dispatch_async(dispatch_get_main_queue(), ^{
                    strongSelf.messageLabel.text = @"Camera could not start: input rejected.";
                });
                return;
            }
            [session addInput:input];

            // IMPORTANT: AVCaptureStillImageOutput on iOS 10-12 ONLY allows AVVideoCodecKey
            // (passing AVVideoQualityKey throws NSInvalidArgumentException!). Final 0.97 JPEG
            // encoding is performed in CocxaceEnhanceCapturedJPEG via ImageIO.
            AVCaptureStillImageOutput *still = [[AVCaptureStillImageOutput alloc] init];
            still.outputSettings = @{ AVVideoCodecKey : AVVideoCodecJPEG };
            if ([still respondsToSelector:@selector(setHighResolutionStillImageOutputEnabled:)]) {
                still.highResolutionStillImageOutputEnabled = YES;
            }
            if ([still respondsToSelector:@selector(setAutomaticallyEnablesStillImageStabilizationWhenAvailable:)]) {
                still.automaticallyEnablesStillImageStabilizationWhenAvailable = YES;
            }

            AVCaptureMovieFileOutput *movie = [[AVCaptureMovieFileOutput alloc] init];

            strongSelf.videoDevice = device;
            strongSelf.videoInput = input;
            strongSelf.stillOutput = still;
            strongSelf.movieOutput = movie;
            strongSelf.session = session;

            if (strongSelf.captureMode == CocxaceCaptureModePhoto) {
                if ([session canAddOutput:still]) {
                    [session addOutput:still];
                }
                [strongSelf applyISPDefaultsToDevice:device];
            } else {
                if ([session canSetSessionPreset:AVCaptureSessionPresetInputPriority]) {
                    session.sessionPreset = AVCaptureSessionPresetInputPriority;
                }
                if ([session canAddOutput:movie]) {
                    [session addOutput:movie];
                }
                [strongSelf applyFormatToDevice:device forMode:CocxaceCaptureModeVideo];
            }
            [session commitConfiguration];

            strongSelf.sessionConfigured = YES;
            CocxaceLog(@"Cam60", @"info", @"camera", @"session configured (mode=%ld)", (long)strongSelf.captureMode);

            dispatch_async(dispatch_get_main_queue(), ^{
                strongSelf.previewLayer.session = session;
                strongSelf.messageLabel.text = @"";
                strongSelf.currentZoom = 1.0;
                strongSelf.baseZoom = 1.0;
                [strongSelf updateFPSLabel:device];
                [strongSelf rebuildZoomPills];
                [strongSelf updateTopControls];
            });

            if (!session.isRunning) {
                [session startRunning];
            }
            CocxaceLog(@"Cam60", @"info", @"camera", @"session running");
        } @catch (NSException *e) {
            CocxaceLog(@"Cam60", @"error", @"camera", @"startSession exception: %@", e);
            dispatch_async(dispatch_get_main_queue(), ^{
                strongSelf.messageLabel.text = @"Camera initialization failed. Please reopen Cam60.";
            });
        }
    });
}

- (void)runSession {
    AVCaptureSession *session = self.session;
    if (!session) return;
    dispatch_async(self.sessionQueue, ^{
        @try {
            if (!session.isRunning) {
                [session startRunning];
            }
        } @catch (NSException *e) {
            CocxaceLog(@"Cam60", @"error", @"camera", @"startRunning exception: %@", e);
        }
    });
}

- (void)toggleCamera {
    if (self.isRecording || self.isCapturingPhoto || self.countdownTimer) return;
    AVCaptureSession *session = self.session;
    AVCaptureDevice *currentDevice = self.videoDevice;
    if (!session || !currentDevice) return;

    AVCaptureDevicePosition currentPosition = currentDevice.position;
    AVCaptureDevice *newDevice = nil;
    for (AVCaptureDevice *candidate in [AVCaptureDevice devicesWithMediaType:AVMediaTypeVideo]) {
        if (candidate.position != currentPosition) {
            newDevice = candidate;
            break;
        }
    }
    if (!newDevice) return;

    if (self.torchOn) {
        [self setTorchMode:NO];
        self.torchOn = NO;
    }

    dispatch_async(self.sessionQueue, ^{
        @try {
            AVCaptureSession *s = self.session;
            AVCaptureDeviceInput *oldInput = self.videoInput;
            if (!s) return;
            [s beginConfiguration];
            if (oldInput) [s removeInput:oldInput];
            NSError *error = nil;
            AVCaptureDeviceInput *newInput = [AVCaptureDeviceInput deviceInputWithDevice:newDevice error:&error];
            BOOL added = NO;
            if (newInput && [s canAddInput:newInput]) {
                [s addInput:newInput];
                added = YES;
            }
            if (!added && oldInput && [s canAddInput:oldInput]) {
                [s addInput:oldInput];
            }
            if (added) {
                if (self.captureMode == CocxaceCaptureModePhoto) {
                    if ([s canSetSessionPreset:AVCaptureSessionPresetPhoto]) {
                        s.sessionPreset = AVCaptureSessionPresetPhoto;
                    }
                    [self applyISPDefaultsToDevice:newDevice];
                } else {
                    if ([s canSetSessionPreset:AVCaptureSessionPresetInputPriority]) {
                        s.sessionPreset = AVCaptureSessionPresetInputPriority;
                    }
                    [self applyFormatToDevice:newDevice forMode:CocxaceCaptureModeVideo];
                }
            }
            [s commitConfiguration];

            if (added) {
                NSError *zoomError = nil;
                if ([newDevice lockForConfiguration:&zoomError]) {
                    newDevice.videoZoomFactor = 1.0;
                    [newDevice unlockForConfiguration];
                }
            }

            dispatch_async(dispatch_get_main_queue(), ^{
                if (added) {
                    self.videoInput = newInput;
                    self.videoDevice = newDevice;
                    self.currentZoom = 1.0;
                    self.baseZoom = 1.0;
                    self.torchOn = NO;
                    [self updateFPSLabel:newDevice];
                    [self rebuildZoomPills];
                    [self updateTopControls];
                    CocxaceLog(@"Cam60", @"info", @"camera", @"switched to %@ camera", newDevice.position == AVCaptureDevicePositionFront ? @"front" : @"back");
                } else {
                    CocxaceLog(@"Cam60", @"error", @"camera", @"switch failed: %@", error ?: @"unknown");
                    [self showStatus:@"Could not switch camera"];
                }
            });
        } @catch (NSException *e) {
            CocxaceLog(@"Cam60", @"error", @"camera", @"toggleCamera exception: %@", e);
        }
    });
}

#pragma mark - Zoom

- (CGFloat)maxZoomFactor {
    AVCaptureDevice *device = self.videoDevice;
    if (!device || !device.activeFormat) return 1.0;
    // Up to 15x if the active format allows it; iPhone 5s formats typically
    // allow 5x, which is clamped here so videoZoomFactor never throws.
    return CocxaceClamp(device.activeFormat.videoMaxZoomFactor, 1.0, 15.0);
}

- (void)rebuildZoomPills {
    for (UIView *view in self.zoomPills) {
        [view removeFromSuperview];
    }
    [self.zoomPills removeAllObjects];
    [self.zoomFactors removeAllObjects];

    CGFloat maxZoom = [self maxZoomFactor];
    NSArray *candidates = @[ @1.0, @2.0, @3.0, @5.0 ];
    for (NSNumber *number in candidates) {
        CGFloat factor = number.doubleValue;
        if (factor > 1.0 && factor > maxZoom + 0.05) continue;
        if (factor >= 5.0 && maxZoom < 4.5) continue;
        CocxacePillButton *pill = [[CocxacePillButton alloc] initWithFrame:CGRectZero
                                                                   title:[NSString stringWithFormat:@"%ldx", (long)lround(factor)]];
        pill.glassCornerRadius = 16.0;
        pill.tag = (NSInteger)self.zoomFactors.count;
        [pill addTarget:self action:@selector(zoomPillTapped:) forControlEvents:UIControlEventTouchUpInside];
        // Long-press any zoom pill (e.g. 1x) to open the rotary zoom dial.
        UILongPressGestureRecognizer *dialPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self
                                                                                               action:@selector(handleZoomPillLongPress:)];
        dialPress.minimumPressDuration = 0.22;
        dialPress.allowableMovement = 18.0;
        dialPress.cancelsTouchesInView = YES;
        [pill addGestureRecognizer:dialPress];
        [self.zoomBar addSubview:pill];
        [self.zoomPills addObject:pill];
        [self.zoomFactors addObject:number];
    }
    [self updateZoomSelection];
    [self.view setNeedsLayout];
}

- (void)updateZoomSelection {
    for (NSUInteger i = 0; i < self.zoomPills.count && i < self.zoomFactors.count; i++) {
        CocxacePillButton *pill = self.zoomPills[i];
        CGFloat factor = [self.zoomFactors[i] doubleValue];
        pill.pillSelected = (fabs(factor - self.currentZoom) < 0.12);
    }
}

- (void)zoomPillTapped:(CocxacePillButton *)sender {
    if (self.isRecording || self.countdownTimer) return;
    NSInteger index = sender.tag;
    if (index < 0 || (NSUInteger)index >= self.zoomFactors.count) return;
    CGFloat factor = [self.zoomFactors[(NSUInteger)index] doubleValue];
    [self applyZoomFactor:factor animated:YES];
}

- (void)applyZoomFactor:(CGFloat)factor animated:(BOOL)animated {
    AVCaptureDevice *device = self.videoDevice;
    if (!device) return;
    factor = CocxaceClamp(factor, 1.0, [self maxZoomFactor]);
    NSError *error = nil;
    if (![device lockForConfiguration:&error]) {
        CocxaceLog(@"Cam60", @"error", @"zoom", @"lock failed: %@", error ?: @"unknown");
        return;
    }
    [device cancelVideoZoomRamp];
    if (fabs(device.videoZoomFactor - factor) > 0.001) {
        if (animated) {
            [device rampToVideoZoomFactor:factor withRate:3.0];
        } else {
            device.videoZoomFactor = factor;
        }
    }
    [device unlockForConfiguration];
    self.currentZoom = factor;
    if (self.zoomDial && self.zoomDial.isShown) {
        self.zoomDial.factor = factor;
    }
    [self updateZoomSelection];
}

#pragma mark - Rotary zoom dial

- (void)ensureZoomDial {
    if (self.zoomDial) return;
    self.zoomDial = [[CocxaceZoomDialView alloc] initWithFrame:self.view.bounds];
    self.zoomDial.mmBase = 26.0;
    self.zoomDial.dialScaleMax = 15.0;
    __weak CocxaceCameraViewController *weakSelf = self;
    self.zoomDial.onZoomFactorChanged = ^(CGFloat newFactor) {
        CocxaceCameraViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf applyZoomFactor:newFactor animated:NO];
    };
    self.zoomDial.onRequestDismiss = ^{
        CocxaceCameraViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf endZoomDialInteraction];
    };
}

- (void)handleZoomPillLongPress:(UILongPressGestureRecognizer *)recognizer {
    if (self.isRecording || self.countdownTimer || self.isCapturingPhoto) return;
    AVCaptureDevice *device = self.videoDevice;
    if (!device) return;

    if (recognizer.state == UIGestureRecognizerStateBegan) {
        [self ensureZoomDial];
        self.zoomDialDragged = NO;
        self.zoomDialStartPoint = [recognizer locationInView:self.view];
        self.zoomDialStartProgress = [CocxaceZoomDialView progressForFactor:self.currentZoom dialScaleMax:15.0];
        self.zoomDial.maxZoom = [self maxZoomFactor];
        self.zoomDial.factor = self.currentZoom;
        [self.zoomDial showInView:self.view animated:YES];
        CocxaceLog(@"Cam60", @"info", @"zoomdial", @"opened at %.2fx (max %.2fx)", (double)self.currentZoom, (double)[self maxZoomFactor]);
    } else if (recognizer.state == UIGestureRecognizerStateChanged) {
        if (!self.zoomDial || !self.zoomDial.isShown) return;
        CGPoint p = [recognizer locationInView:self.view];
        CGFloat dx = p.x - self.zoomDialStartPoint.x;
        CGFloat dy = self.zoomDialStartPoint.y - p.y;
        if (fabs(dx) > 4.0 || fabs(dy) > 4.0) self.zoomDialDragged = YES;
        CGFloat progress = self.zoomDialStartProgress + (dx * 0.82 + dy * 0.50) / 220.0;
        progress = CocxaceClamp(progress, 0.0, 1.0);
        CGFloat maxZoom = [self maxZoomFactor];
        CGFloat factor = [CocxaceZoomDialView factorForDialProgress:progress dialScaleMax:15.0 maxZoom:maxZoom];
        [self applyZoomFactor:factor animated:NO];
    } else if (recognizer.state == UIGestureRecognizerStateEnded) {
        // Keep the watch dial open briefly so the user can spin it directly or release to close.
        if (self.zoomDial && self.zoomDial.isShown) {
            [self.zoomDial scheduleAutoHideAfter:(self.zoomDialDragged ? 1.1 : 2.8)];
        }
    } else {
        [self endZoomDialInteraction];
    }
}

- (void)endZoomDialInteraction {
    if (self.zoomDial) {
        [self.zoomDial hideAnimated:YES];
    }
}

// Photo mode uses AVCaptureSessionPresetPhoto (8 MP still); video mode uses InputPriority (1080p60 / 720p120).
- (void)reconfigureDeviceForCurrentMode {
    [self reconfigureDeviceForCurrentModeWithCompletion:nil];
}

- (void)reconfigureDeviceForCurrentModeWithCompletion:(void (^)(void))completion {
    [self endZoomDialInteraction];
    AVCaptureSession *session = self.session;
    AVCaptureDevice *device = self.videoDevice;
    if (!session || !device) {
        if (completion) completion();
        return;
    }
    CocxaceCaptureMode mode = self.captureMode;
    __weak CocxaceCameraViewController *weakSelf = self;
    dispatch_async(self.sessionQueue, ^{
        CocxaceCameraViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf configureSession:session device:device forMode:mode];
        NSError *error = nil;
        if ([device lockForConfiguration:&error]) {
            [device cancelVideoZoomRamp];
            if (fabs(device.videoZoomFactor - 1.0) > 0.001) {
                device.videoZoomFactor = 1.0;
            }
            [device unlockForConfiguration];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            strongSelf.currentZoom = 1.0;
            strongSelf.baseZoom = 1.0;
            [strongSelf updateFPSLabel:device];
            [strongSelf rebuildZoomPills];
            [strongSelf updateTopControls];
            if (completion) completion();
        });
    });
}

- (void)handlePinch:(UIPinchGestureRecognizer *)pinch {
    if (self.isRecording || self.countdownTimer || self.isCapturingPhoto) return;
    AVCaptureDevice *device = self.videoDevice;
    if (!device) return;

    if (pinch.state == UIGestureRecognizerStateBegan) {
        NSError *error = nil;
        if ([device lockForConfiguration:&error]) {
            [device cancelVideoZoomRamp];
            [device unlockForConfiguration];
        }
        self.baseZoom = MAX(1.0, device.videoZoomFactor);
    } else if (pinch.state == UIGestureRecognizerStateChanged) {
        if (pinch.scale <= 0.0) return;
        [self applyZoomFactor:self.baseZoom * pinch.scale animated:NO];
    }
}

- (void)handleDoubleTap:(UITapGestureRecognizer *)recognizer {
    if (recognizer.state != UIGestureRecognizerStateEnded) return;
    if (self.isRecording || self.countdownTimer || self.isCapturingPhoto) return;
    if (!self.videoDevice) return;
    CGFloat target = (self.currentZoom > 1.08) ? 1.0 : 2.0;
    target = MIN(target, [self maxZoomFactor]);
    [self applyZoomFactor:target animated:YES];
}

- (void)handleSingleTap:(UITapGestureRecognizer *)recognizer {
    if (recognizer.state != UIGestureRecognizerStateEnded) return;
    AVCaptureDevice *device = self.videoDevice;
    if (!device || !self.previewLayer) return;

    CGPoint point = [recognizer locationInView:self.previewContainer];
    CGPoint devicePoint = [self.previewLayer captureDevicePointOfInterestForPoint:point];
    NSError *error = nil;
    if ([device lockForConfiguration:&error]) {
        if ([device isFocusPointOfInterestSupported] && [device isFocusModeSupported:AVCaptureFocusModeAutoFocus]) {
            device.focusPointOfInterest = devicePoint;
            device.focusMode = AVCaptureFocusModeAutoFocus;
        }
        if ([device isExposurePointOfInterestSupported] && [device isExposureModeSupported:AVCaptureExposureModeAutoExpose]) {
            device.exposurePointOfInterest = devicePoint;
            device.exposureMode = AVCaptureExposureModeAutoExpose;
        }
        [device unlockForConfiguration];
    } else {
        CocxaceLog(@"Cam60", @"error", @"focus", @"lock failed: %@", error ?: @"unknown");
    }

    CGFloat half = 32.0;
    CGPoint center = point;
    center.x = CocxaceClamp(center.x, half, self.view.bounds.size.width - half);
    center.y = CocxaceClamp(center.y, half, self.view.bounds.size.height - half);

    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideFocusBox) object:nil];
    self.focusBox.hidden = NO;
    self.focusBox.alpha = 1.0;
    self.focusBox.center = center;
    self.focusBox.transform = CGAffineTransformMakeScale(1.3, 1.3);
    [UIView animateWithDuration:0.15 animations:^{
        self.focusBox.transform = CGAffineTransformIdentity;
    }];
    [self performSelector:@selector(hideFocusBox) withObject:nil afterDelay:0.9];
}

- (void)hideFocusBox {
    [UIView animateWithDuration:0.25 animations:^{
        self.focusBox.alpha = 0.0;
    } completion:^(BOOL finished) {
        self.focusBox.hidden = YES;
    }];
}

#pragma mark - Controls

- (void)updateTopControls {
    AVCaptureDevice *device = self.videoDevice;
    if (self.captureMode == CocxaceCaptureModeVideo) {
        BOOL hasTorch = device && device.hasTorch && [device isTorchModeSupported:AVCaptureTorchModeOn];
        NSString *title = @"TORCH OFF";
        if (hasTorch && self.torchOn) title = @"TORCH ON";
        [self.flashButton setTitle:title forState:UIControlStateNormal];
    } else {
        if (device && device.hasFlash) {
            NSString *title = @"FLASH AUTO";
            if (self.flashChoice == 1) title = @"FLASH ON";
            else if (self.flashChoice == 2) title = @"FLASH OFF";
            [self.flashButton setTitle:title forState:UIControlStateNormal];
        } else {
            [self.flashButton setTitle:@"FLASH OFF" forState:UIControlStateNormal];
        }
    }

    NSString *timerTitle = @"TIMER OFF";
    if (self.timerChoice == 1) timerTitle = @"TIMER 3S";
    else if (self.timerChoice == 2) timerTitle = @"TIMER 10S";
    [self.timerButton setTitle:timerTitle forState:UIControlStateNormal];

    [self.gridButton setTitle:self.gridEnabled ? @"GRID ON" : @"GRID OFF" forState:UIControlStateNormal];
    [self.recordingTorchButton setPillSelected:self.torchOn];
    [self.recordingGridButton setPillSelected:self.gridEnabled];
}

- (void)updateModeTabs {
    BOOL photo = (self.captureMode == CocxaceCaptureModePhoto);
    UIColor *accent = CocxaceAccentColor();
    UIColor *inactive = [UIColor colorWithWhite:1.0 alpha:0.85];
    [self.photoTab setTitleColor:photo ? accent : inactive forState:UIControlStateNormal];
    [self.videoTab setTitleColor:photo ? inactive : accent forState:UIControlStateNormal];
}

- (void)modeTabTapped:(UIButton *)sender {
    if (self.isRecording || self.isCapturingPhoto || self.countdownTimer) return;
    CocxaceCaptureMode mode = (sender.tag == 1) ? CocxaceCaptureModeVideo : CocxaceCaptureModePhoto;
    if (mode == self.captureMode) return;
    if (self.torchOn) {
        [self setTorchMode:NO];
        self.torchOn = NO;
    }
    self.captureMode = mode;
    [self updateModeTabs];
    // Photo -> 8 MP still format, Video -> 1080p60 format.
    [self reconfigureDeviceForCurrentMode];
}

- (void)gridButtonTapped {
    self.gridEnabled = !self.gridEnabled;
    self.gridLayer.hidden = !self.gridEnabled;
    [self updateTopControls];
}

- (void)timerButtonTapped {
    if (self.isRecording || self.countdownTimer) return;
    self.timerChoice = (self.timerChoice + 1) % 3;
    [self updateTopControls];
}

- (BOOL)setTorchMode:(BOOL)on {
    AVCaptureDevice *device = self.videoDevice;
    if (!device || !device.hasTorch) return NO;
    AVCaptureTorchMode mode = on ? AVCaptureTorchModeOn : AVCaptureTorchModeOff;
    if (![device isTorchModeSupported:mode]) return NO;
    NSError *error = nil;
    if (![device lockForConfiguration:&error]) {
        CocxaceLog(@"Cam60", @"error", @"torch", @"lock failed: %@", error ?: @"unknown");
        return NO;
    }
    device.torchMode = mode;
    [device unlockForConfiguration];
    return YES;
}

- (void)flashButtonTapped {
    if (self.captureMode == CocxaceCaptureModeVideo) {
        AVCaptureDevice *device = self.videoDevice;
        if (!device || !device.hasTorch || ![device isTorchModeSupported:AVCaptureTorchModeOn]) {
            [self updateTopControls];
            return;
        }
        BOOL want = !self.torchOn;
        if ([self setTorchMode:want]) {
            self.torchOn = want;
            CocxaceLog(@"Cam60", @"info", @"torch", want ? @"on" : @"off");
        }
    } else {
        AVCaptureDevice *device = self.videoDevice;
        if (device && device.hasFlash) {
            self.flashChoice = (self.flashChoice + 1) % 3;
        }
    }
    [self updateTopControls];
}

#pragma mark - Self-timer & shutter

- (void)showCountdownNumber:(NSInteger)number {
    self.countdownLabel.text = [NSString stringWithFormat:@"%ld", (long)MAX(number, 1)];
    self.countdownLabel.hidden = NO;
    self.countdownLabel.alpha = 0.0;
    self.countdownLabel.transform = CGAffineTransformMakeScale(1.25, 1.25);
    [UIView animateWithDuration:0.2 animations:^{
        self.countdownLabel.alpha = 1.0;
        self.countdownLabel.transform = CGAffineTransformIdentity;
    }];
}

- (void)startCountdownWithAction:(NSString *)action seconds:(NSInteger)seconds {
    [self cancelCountdown];
    self.countdownAction = action;
    self.countdownRemaining = seconds;
    [self showCountdownNumber:self.countdownRemaining];
    self.countdownTimer = [NSTimer scheduledTimerWithTimeInterval:1.0
                                                           target:self
                                                         selector:@selector(countdownTick:)
                                                         userInfo:nil
                                                          repeats:YES];
}

- (void)countdownTick:(NSTimer *)timer {
    self.countdownRemaining -= 1;
    if (self.countdownRemaining <= 0) {
        NSString *action = self.countdownAction;
        [self cancelCountdown];
        if ([action isEqualToString:@"photo"]) {
            [self capturePhotoNow];
        } else if ([action isEqualToString:@"video"]) {
            [self startRecordingFlow];
        }
        return;
    }
    [self showCountdownNumber:self.countdownRemaining];
}

- (void)cancelCountdown {
    if (self.countdownTimer) {
        [self.countdownTimer invalidate];
        self.countdownTimer = nil;
    }
    self.countdownAction = nil;
    self.countdownRemaining = 0;
    if (!self.countdownLabel.hidden) {
        [UIView animateWithDuration:0.15 animations:^{
            self.countdownLabel.alpha = 0.0;
        } completion:^(BOOL finished) {
            self.countdownLabel.hidden = YES;
            self.countdownLabel.transform = CGAffineTransformIdentity;
        }];
    }
}

- (void)shutterTapped {
    if (self.countdownTimer) {
        [self cancelCountdown];
        [self showStatus:@"Timer cancelled"];
        return;
    }
    if (self.isCapturingPhoto) return;

    if (self.captureMode == CocxaceCaptureModePhoto) {
        if (self.timerChoice == 0) {
            [self capturePhotoNow];
        } else {
            NSInteger seconds = (self.timerChoice == 1) ? 3 : 10;
            [self startCountdownWithAction:@"photo" seconds:seconds];
        }
    } else {
        if (self.isRecording) {
            [self stopRecording];
        } else if (self.timerChoice == 0) {
            [self startRecordingFlow];
        } else {
            NSInteger seconds = (self.timerChoice == 1) ? 3 : 10;
            [self startCountdownWithAction:@"video" seconds:seconds];
        }
    }
}

#pragma mark - Photo capture

- (void)capturePhotoNow {
    [self endZoomDialInteraction];
    AVCaptureStillImageOutput *output = self.stillOutput;
    if (!output || !self.session || self.isCapturingPhoto) return;

    AVCaptureConnection *connection = [output connectionWithMediaType:AVMediaTypeVideo];
    if (!connection) {
        [self showStatus:@"Capture unavailable"];
        CocxaceLog(@"Cam60", @"error", @"photo", @"no video connection for still output");
        return;
    }
    if ([connection isVideoOrientationSupported]) {
        connection.videoOrientation = AVCaptureVideoOrientationPortrait;
    }
    if ([connection isVideoMirroringSupported]) {
        connection.videoMirrored = NO;
    }

    self.isCapturingPhoto = YES;

    AVCaptureDevice *device = self.videoDevice;
    if (device && device.hasFlash) {
        AVCaptureFlashMode flash = AVCaptureFlashModeAuto;
        if (self.flashChoice == 1) flash = AVCaptureFlashModeOn;
        else if (self.flashChoice == 2) flash = AVCaptureFlashModeOff;
        if ([device isFlashModeSupported:flash]) {
            NSError *flashError = nil;
            if ([device lockForConfiguration:&flashError]) {
                device.flashMode = flash;
                [device unlockForConfiguration];
            }
        }
    }

    // Brief non-blocking AF/AE settle window (<=180ms) when hidden Auto AI is on
    // so photos are never snapped mid-focus-hunt or mid-exposure-sweep.
    if ([C60AutoAI isEnabled] && device && (device.isAdjustingFocus || device.isAdjustingExposure)) {
        [self waitForISPSettleAndCapture:connection attemptsLeft:6];
    } else {
        [self fireStillCaptureFromConnection:connection];
    }
}

- (void)waitForISPSettleAndCapture:(AVCaptureConnection *)connection attemptsLeft:(NSInteger)attempts {
    AVCaptureDevice *device = self.videoDevice;
    if (attempts <= 0 || !device || (!device.isAdjustingFocus && !device.isAdjustingExposure)) {
        [self fireStillCaptureFromConnection:connection];
        return;
    }
    __weak CocxaceCameraViewController *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.03 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        CocxaceCameraViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf waitForISPSettleAndCapture:connection attemptsLeft:(attempts - 1)];
    });
}

- (void)fireStillCaptureFromConnection:(AVCaptureConnection *)connection {
    AVCaptureStillImageOutput *output = self.stillOutput;
    if (!output || !connection) {
        self.isCapturingPhoto = NO;
        return;
    }
    __weak CocxaceCameraViewController *weakSelf = self;
    [output captureStillImageAsynchronouslyFromConnection:connection
                                        completionHandler:^(CMSampleBufferRef imageDataSampleBuffer, NSError *error) {
        NSData *jpeg = nil;
        if (imageDataSampleBuffer) {
            jpeg = [AVCaptureStillImageOutput jpegStillImageNSDataRepresentation:imageDataSampleBuffer];
        }
        if (!jpeg.length) {
            CocxaceLog(@"Cam60", @"error", @"photo", @"capture failed: %@", error ?: @"no image data");
            dispatch_async(dispatch_get_main_queue(), ^{
                CocxaceCameraViewController *strongSelf = weakSelf;
                if (!strongSelf) return;
                strongSelf.isCapturingPhoto = NO;
                [strongSelf showStatus:@"Capture failed"];
            });
            return;
        }

        // Full-resolution Auto AI (CoreImage) + JPEG 0.97 re-encode (ImageIO)
        // runs off the main thread on a dedicated serial queue.
        CocxaceCameraViewController *vc = weakSelf;
        dispatch_queue_t processQueue = vc ? vc.photoProcessingQueue
                                           : dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0);
        dispatch_async(processQueue, ^{
            @autoreleasepool {
                NSString *summary = nil;
                NSData *finalData = CocxaceEnhanceCapturedJPEG(jpeg, &summary);
                UIImage *thumb = CocxaceThumbnailFromJPEGData(finalData, 1280);
                if (!finalData.length || !thumb) {
                    CocxaceLog(@"Cam60", @"error", @"photo", @"processing failed");
                    dispatch_async(dispatch_get_main_queue(), ^{
                        CocxaceCameraViewController *strongSelf = weakSelf;
                        if (!strongSelf) return;
                        strongSelf.isCapturingPhoto = NO;
                        [strongSelf showStatus:@"Could not process photo"];
                    });
                    return;
                }
                CocxaceLog(@"Cam60", @"info", @"photo", @"full-res capture %@", summary ?: @"raw");

                dispatch_async(dispatch_get_main_queue(), ^{
                    CocxaceCameraViewController *strongSelf = weakSelf;
                    if (!strongSelf) return;
                    [strongSelf flash];
                    [strongSelf setThumbnailImage:thumb isVideo:NO];

                    // Request Photos permission cleanly before writing so the first capture never fails.
                    void (^savePhotoBlock)(void) = ^{
                        [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
                            PHAssetCreationRequest *request = [PHAssetCreationRequest creationRequestForAsset];
                            [request addResourceWithType:PHAssetResourceTypePhoto data:finalData options:nil];
                        } completionHandler:^(BOOL success, NSError *saveError) {
                            if (success) {
                                CocxaceLog(@"Cam60", @"info", @"photo", @"saved to Photos (full-res JPEG)");
                            } else {
                                CocxaceLog(@"Cam60", @"error", @"photo", @"save failed: %@", saveError ?: @"unknown");
                            }
                            dispatch_async(dispatch_get_main_queue(), ^{
                                CocxaceCameraViewController *mainSelf = weakSelf;
                                if (!mainSelf) return;
                                mainSelf.isCapturingPhoto = NO;
                                [mainSelf showStatus:success ? @"Saved to Photos" : @"Could not save photo"];
                            });
                        }];
                    };
                    PHAuthorizationStatus phStatus = [PHPhotoLibrary authorizationStatus];
                    if (phStatus == PHAuthorizationStatusAuthorized) {
                        savePhotoBlock();
                    } else if (phStatus == PHAuthorizationStatusNotDetermined) {
                        [PHPhotoLibrary requestAuthorization:^(PHAuthorizationStatus newStatus) {
                            if (newStatus == PHAuthorizationStatusAuthorized) {
                                savePhotoBlock();
                            } else {
                                dispatch_async(dispatch_get_main_queue(), ^{
                                    CocxaceCameraViewController *mainSelf = weakSelf;
                                    if (!mainSelf) return;
                                    mainSelf.isCapturingPhoto = NO;
                                    [mainSelf showStatus:@"Enable Photos access in Settings"];
                                });
                            }
                        }];
                    } else {
                        strongSelf.isCapturingPhoto = NO;
                        [strongSelf showStatus:@"Enable Photos access in Settings"];
                    }
                });
            }
        });
    }];
}

- (void)flash {
    [self.flashView.layer removeAllAnimations];
    self.flashView.alpha = 0.85;
    [UIView animateWithDuration:0.28 animations:^{
        self.flashView.alpha = 0.0;
    }];
}

- (void)setThumbnailImage:(UIImage *)image isVideo:(BOOL)isVideo {
    self.thumbnailImage = image;
    self.thumbnailIsVideo = isVideo;
    if (image) {
        [self.thumbnailButton setImage:image forState:UIControlStateNormal];
        self.thumbnailButton.imageView.contentMode = UIViewContentModeScaleAspectFill;
        self.thumbnailButton.glass.hidden = YES;
    } else {
        [self.thumbnailButton setImage:nil forState:UIControlStateNormal];
        self.thumbnailButton.glass.hidden = NO;
    }
    self.thumbnailBadge.hidden = !(image && isVideo);
    [self.thumbnailButton bringSubviewToFront:self.thumbnailBadge];
}

- (void)thumbnailTapped {
    if (!self.thumbnailImage) {
        [self showStatus:@"No photos yet"];
        return;
    }
    CocxacePhotoViewerController *viewer = [[CocxacePhotoViewerController alloc] init];
    viewer.image = self.thumbnailImage;
    viewer.modalPresentationStyle = UIModalPresentationOverFullScreen;
    viewer.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    [self presentViewController:viewer animated:YES completion:nil];
}

#pragma mark - Video recording

- (void)startRecordingFlow {
    if (self.isRecording) return;
    if (!self.sessionConfigured || !self.movieOutput) {
        [self showStatus:@"Video recording unavailable"];
        CocxaceLog(@"Cam60", @"error", @"video", @"movie output not configured");
        return;
    }

    AVAuthorizationStatus audioStatus = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio];
    if (audioStatus == AVAuthorizationStatusNotDetermined) {
        __weak CocxaceCameraViewController *weakSelf = self;
        [AVCaptureDevice requestAccessForMediaType:AVMediaTypeAudio completionHandler:^(BOOL granted) {
            dispatch_async(dispatch_get_main_queue(), ^{
                CocxaceCameraViewController *strongSelf = weakSelf;
                if (!strongSelf) return;
                [strongSelf beginRecordingWithAudio:granted];
            });
        }];
        return;
    }
    [self beginRecordingWithAudio:(audioStatus == AVAuthorizationStatusAuthorized)];
}

- (void)beginRecordingWithAudio:(BOOL)withAudio {
    if (self.isRecording) return;
    if (!self.sessionConfigured || !self.movieOutput) {
        [self showStatus:@"Video recording unavailable"];
        return;
    }

    NSString *fileName = [NSString stringWithFormat:@"Cam60-%@.mov", [[NSUUID UUID] UUIDString]];
    NSURL *url = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:fileName]];
    [[NSFileManager defaultManager] removeItemAtURL:url error:NULL];
    self.tempVideoPath = url.path;
    self.stopRequested = NO;
    self.isRecording = YES;
    [self updateRecordingUI];
    [self startRecordingTimer];

    dispatch_async(self.sessionQueue, ^{
        AVCaptureSession *session = self.session;
        AVCaptureMovieFileOutput *movie = self.movieOutput;
        if (!session || !movie) {
            CocxaceLog(@"Cam60", @"error", @"video", @"session or movie output missing");
            dispatch_async(dispatch_get_main_queue(), ^{
                [self finishRecordingUIWithMessage:@"Recording failed"];
            });
            return;
        }
        if (!session.isRunning) [session startRunning];

        if (withAudio && !self.audioInput) {
            AVCaptureDevice *audioDevice = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeAudio];
            NSError *audioError = nil;
            AVCaptureDeviceInput *audioInput = audioDevice ? [AVCaptureDeviceInput deviceInputWithDevice:audioDevice error:&audioError] : nil;
            if (audioInput) {
                [session beginConfiguration];
                if ([session canAddInput:audioInput]) {
                    [session addInput:audioInput];
                    self.audioInput = audioInput;
                }
                [session commitConfiguration];
            } else {
                CocxaceLog(@"Cam60", @"error", @"audio", @"input failed: %@", audioError ?: @"no audio device");
            }
        }

        if (self.stopRequested) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self finishRecordingUIWithMessage:nil];
            });
            return;
        }

        AVCaptureConnection *connection = [movie connectionWithMediaType:AVMediaTypeVideo];
        if (connection && [connection isVideoOrientationSupported]) {
            connection.videoOrientation = AVCaptureVideoOrientationPortrait;
        }
        if (connection && [connection isVideoMirroringSupported]) {
            connection.videoMirrored = NO;
        }
        [movie startRecordingToOutputFileURL:url recordingDelegate:self];
    });
}

- (void)stopRecording {
    if (!self.isRecording) return;
    self.stopRequested = YES;
    AVCaptureMovieFileOutput *movie = self.movieOutput;
    dispatch_async(self.sessionQueue, ^{
        if (movie.isRecording) {
            [movie stopRecording];
        }
    });
}

- (void)startRecordingTimer {
    [self.recordingTimer invalidate];
    self.recordingStartTime = [NSDate timeIntervalSinceReferenceDate];
    self.recordingTimeLabel.text = @"00:00";
    self.recordingTimer = [NSTimer scheduledTimerWithTimeInterval:0.5
                                                           target:self
                                                         selector:@selector(recordingTimerTick:)
                                                         userInfo:nil
                                                          repeats:YES];
}

- (void)recordingTimerTick:(NSTimer *)timer {
    NSInteger elapsed = (NSInteger)([NSDate timeIntervalSinceReferenceDate] - self.recordingStartTime);
    if (elapsed < 0) elapsed = 0;
    self.recordingTimeLabel.text = [NSString stringWithFormat:@"%02ld:%02ld", (long)(elapsed / 60), (long)(elapsed % 60)];
}

- (void)captureOutput:(AVCaptureFileOutput *)captureOutput
didStartRecordingToOutputFileAtURL:(NSURL *)fileURL
                   fromConnections:(NSArray *)connections {
    CocxaceLog(@"Cam60", @"info", @"video", @"recording started");
}

- (void)captureOutput:(AVCaptureFileOutput *)captureOutput
didFinishRecordingToOutputFileAtURL:(NSURL *)outputFileURL
                   fromConnections:(NSArray *)connections
                             error:(NSError *)error {
    BOOL success = (error == nil);
    if (!success && error && [error.userInfo[AVErrorRecordingSuccessfullyFinishedKey] boolValue]) {
        success = YES;
    }
    if (!success) {
        CocxaceLog(@"Cam60", @"error", @"video", @"recording failed: %@", error ?: @"unknown");
        [[NSFileManager defaultManager] removeItemAtURL:outputFileURL error:NULL];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self finishRecordingUIWithMessage:@"Recording failed"];
        });
        return;
    }

    __weak CocxaceCameraViewController *weakSelf = self;
    [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
        (void)[PHAssetCreationRequest creationRequestForAssetFromVideoAtFileURL:outputFileURL];
    } completionHandler:^(BOOL saved, NSError *saveError) {
        if (saved) {
            CocxaceLog(@"Cam60", @"info", @"video", @"saved to Photos");
        } else {
            CocxaceLog(@"Cam60", @"error", @"video", @"save failed: %@", saveError ?: @"unknown");
        }
        CocxaceCameraViewController *strongSelf = weakSelf;
        UIImage *thumb = strongSelf ? [strongSelf thumbnailForVideoAtURL:outputFileURL] : nil;
        [[NSFileManager defaultManager] removeItemAtURL:outputFileURL error:NULL];
        dispatch_async(dispatch_get_main_queue(), ^{
            CocxaceCameraViewController *mainSelf = weakSelf;
            if (!mainSelf) return;
            if (thumb) [mainSelf setThumbnailImage:thumb isVideo:YES];
            [mainSelf finishRecordingUIWithMessage:saved ? @"Saved to Photos" : @"Could not save video"];
        });
    }];
}

- (UIImage *)thumbnailForVideoAtURL:(NSURL *)url {
    if (!url) return nil;
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
    AVAssetImageGenerator *generator = [[AVAssetImageGenerator alloc] initWithAsset:asset];
    generator.appliesPreferredTrackTransform = YES;
    NSError *error = nil;
    CGImageRef imageRef = [generator copyCGImageAtTime:CMTimeMakeWithSeconds(0.1, 600) actualTime:NULL error:&error];
    if (!imageRef) {
        CocxaceLog(@"Cam60", @"error", @"thumbnail", @"generation failed: %@", error ?: @"unknown");
        return nil;
    }
    UIImage *image = [UIImage imageWithCGImage:imageRef];
    CGImageRelease(imageRef);
    return image;
}

- (void)finishRecordingUIWithMessage:(NSString *)message {
    [self.recordingTimer invalidate];
    self.recordingTimer = nil;
    self.isRecording = NO;
    self.stopRequested = NO;
    if (self.torchOn) {
        [self setTorchMode:NO];
        self.torchOn = NO;
    }
    [self updateRecordingUI];
    [self updateTopControls];
    if (message.length > 0) {
        [self showStatus:message];
    }
}

- (void)updateRecordingUI {
    BOOL recording = self.isRecording;
    [UIView animateWithDuration:0.2 animations:^{
        self.zoomBar.alpha = recording ? 0.0 : 1.0;
        self.recordingPanel.alpha = recording ? 1.0 : 0.0;
        self.photoTab.alpha = recording ? 0.35 : 1.0;
        self.videoTab.alpha = recording ? 0.35 : 1.0;
        self.flipButton.alpha = recording ? 0.35 : 1.0;
        self.timerButton.alpha = recording ? 0.35 : 1.0;
        self.settingsButton.alpha = recording ? 0.35 : 1.0;
        self.thumbnailButton.alpha = recording ? 0.35 : 1.0;
        self.shutterWhiteCircle.alpha = recording ? 0.0 : 1.0;
        self.shutterRedSquare.alpha = recording ? 1.0 : 0.0;
    }];
    self.zoomBar.userInteractionEnabled = !recording;
    self.recordingPanel.userInteractionEnabled = recording;
    self.flipButton.userInteractionEnabled = !recording;
    self.timerButton.userInteractionEnabled = !recording;
    self.settingsButton.userInteractionEnabled = !recording;
    self.thumbnailButton.userInteractionEnabled = !recording;
    self.recordingPill.hidden = !recording;
}

#pragma mark - Status, settings, lifecycle

- (void)showStatus:(NSString *)text {
    self.statusLabel.text = text ?: @"";
    self.statusLabel.hidden = (self.statusLabel.text.length == 0);
    self.statusToken += 1;
    NSInteger token = self.statusToken;
    if (self.statusLabel.hidden) return;
    __weak CocxaceCameraViewController *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        CocxaceCameraViewController *strongSelf = weakSelf;
        if (strongSelf && strongSelf.statusToken == token) {
            strongSelf.statusLabel.hidden = YES;
            strongSelf.statusLabel.text = @"";
        }
    });
}

- (void)appWillResignActive:(NSNotification *)notification {
    [self endZoomDialInteraction];
    if (self.countdownTimer) [self cancelCountdown];
    if (self.isRecording) [self stopRecording];
    if (self.torchOn) {
        [self setTorchMode:NO];
        self.torchOn = NO;
        [self updateTopControls];
    }
}

- (void)openSettings {
    if (self.isRecording) return;
    [self endZoomDialInteraction];
    NSDictionary *defaults = @{
        @"enabled": @NO,
        @"slowmo": @NO,
        @"f4k60": @NO,
        @"proraw": @NO,
        @"cine": @NO,
        @"bitrate": @(50.0),
        @"quality": @(85.0),
        @"thermal": @YES,
        @"autodis": @YES,
        @"aiEnabled": @YES,
        @"profile": @(-1),
        @"safetyDisabled": @NO
    };
    CocxacePresetHandler presetHandler = ^(NSInteger profile, NSString *domain) {
        NSDictionary *m = nil;
        if (profile == 0) {
            m = @{@"enabled":@YES,@"slowmo":@YES,@"bitrate":@(80.0),@"quality":@(100.0),@"thermal":@YES,@"autodis":@YES};
        } else if (profile == 1) {
            m = @{@"enabled":@YES,@"slowmo":@NO,@"bitrate":@(50.0),@"quality":@(85.0),@"thermal":@YES,@"autodis":@YES};
        } else if (profile == 2) {
            m = @{@"enabled":@NO,@"slowmo":@NO,@"bitrate":@(30.0),@"quality":@(70.0),@"thermal":@YES,@"autodis":@YES};
        }
        if (m) {
            for (NSString *k in m) {
                CFPreferencesSetAppValue((__bridge CFStringRef)k, (__bridge CFPropertyListRef)m[k], (__bridge CFStringRef)domain);
            }
            CFPreferencesAppSynchronize((__bridge CFStringRef)domain);
        }
    };
    CocxaceSettingsController *root = [[CocxaceSettingsController alloc] initWithTitle:@"Cam60 Settings"
                                                                                domain:@"com.cocxace.cam60enabler5s"
                                                                            bundlePath:@"/Library/PreferenceBundles/Cam60Prefs.bundle"
                                                                    reloadNotification:@"com.cocxace.cam60enabler5s/reload"
                                                                                 modal:YES
                                                                         resetDefaults:defaults
                                                                         presetHandler:presetHandler];
    __weak CocxaceCameraViewController *weakSelf = self;
    root.onDismiss = ^{
        CocxaceCameraViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf updateFPSLabel:strongSelf.videoDevice];
        [strongSelf updateTopControls];
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:root];
    [self presentViewController:nav animated:YES completion:nil];
    CocxaceLog(@"Cam60", @"info", @"settings", @"opened native Cam60 settings modal");
}

@end

#pragma mark - App delegate

@interface CocxaceCameraAppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation CocxaceCameraAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
    self.window.backgroundColor = [UIColor blackColor];
    self.window.rootViewController = [[CocxaceCameraViewController alloc] init];
    [self.window makeKeyAndVisible];
    CocxaceLog(@"Cam60", @"info", @"launch", @"Cam60Camera didFinishLaunching");
    return YES;
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, @"CocxaceCameraAppDelegate");
    }
}
