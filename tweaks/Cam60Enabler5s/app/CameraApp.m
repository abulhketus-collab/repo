// Cam60 Camera — standalone camera app bundled with Cam60Enabler5s.
// Uses AVCaptureSession with the 60 FPS format when the device supports it,
// captures JPEG stills into Photos, and can open Cam60 settings.

#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <Photos/Photos.h>
#import <CoreMedia/CoreMedia.h>
#import <dlfcn.h>

@interface CocxaceCameraViewController : UIViewController
@property (nonatomic, strong) AVCaptureSession *session;
@property (nonatomic, strong) AVCaptureStillImageOutput *stillOutput;
@property (nonatomic, strong) AVCaptureVideoPreviewLayer *previewLayer;
@property (nonatomic, strong) AVCaptureDevice *videoDevice;
@property (nonatomic, strong) UILabel *fpsLabel;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *messageLabel;
@property (nonatomic, strong) UIButton *shutterButton;
@property (nonatomic, strong) UIView *flashView;
@property (nonatomic, assign) BOOL sessionConfigured;
@end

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

    self.previewLayer = [AVCaptureVideoPreviewLayer layer];
    self.previewLayer.videoGravity = AVLayerVideoGravityResizeAspectFill;
    self.previewLayer.frame = self.view.bounds;
    [self.view.layer addSublayer:self.previewLayer];

    CGFloat W = self.view.bounds.size.width;
    CGFloat H = self.view.bounds.size.height;

    self.fpsLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 24, 96, 28)];
    self.fpsLabel.text = @"-- FPS";
    self.fpsLabel.textColor = [UIColor whiteColor];
    self.fpsLabel.font = [UIFont boldSystemFontOfSize:13.0];
    self.fpsLabel.textAlignment = NSTextAlignmentCenter;
    self.fpsLabel.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.18];
    self.fpsLabel.layer.cornerRadius = 14.0;
    self.fpsLabel.layer.masksToBounds = YES;
    [self.view addSubview:self.fpsLabel];

    UIButton *settingsButton = [UIButton buttonWithType:UIButtonTypeCustom];
    settingsButton.frame = CGRectMake(W - 100, 22, 88, 32);
    settingsButton.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.18];
    settingsButton.layer.cornerRadius = 16.0;
    settingsButton.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
    [settingsButton setTitle:@"Settings" forState:UIControlStateNormal];
    [settingsButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [settingsButton addTarget:self action:@selector(openSettings) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:settingsButton];

    UIButton *flipButton = [UIButton buttonWithType:UIButtonTypeCustom];
    flipButton.frame = CGRectMake(W - 88, H - 96, 72, 44);
    flipButton.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.18];
    flipButton.layer.cornerRadius = 22.0;
    flipButton.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
    [flipButton setTitle:@"Flip" forState:UIControlStateNormal];
    [flipButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [flipButton addTarget:self action:@selector(toggleCamera) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:flipButton];

    self.shutterButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.shutterButton.frame = CGRectMake((W - 76.0) / 2.0, H - 112.0, 76.0, 76.0);
    self.shutterButton.backgroundColor = [UIColor whiteColor];
    self.shutterButton.layer.cornerRadius = 38.0;
    self.shutterButton.layer.borderWidth = 4.0;
    self.shutterButton.layer.borderColor = [[UIColor colorWithWhite:1.0 alpha:0.55] CGColor];
    [self.shutterButton addTarget:self action:@selector(capturePhoto) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.shutterButton];

    self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(24, H - 156, W - 48, 24)];
    self.statusLabel.textColor = [UIColor whiteColor];
    self.statusLabel.font = [UIFont systemFontOfSize:13.0];
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:self.statusLabel];

    self.messageLabel = [[UILabel alloc] initWithFrame:CGRectMake(28, H * 0.40, W - 56, 90)];
    self.messageLabel.textColor = [UIColor whiteColor];
    self.messageLabel.font = [UIFont systemFontOfSize:16.0];
    self.messageLabel.textAlignment = NSTextAlignmentCenter;
    self.messageLabel.numberOfLines = 0;
    [self.view addSubview:self.messageLabel];

    self.flashView = [[UIView alloc] initWithFrame:self.view.bounds];
    self.flashView.backgroundColor = [UIColor whiteColor];
    self.flashView.alpha = 0.0;
    self.flashView.userInteractionEnabled = NO;
    [self.view addSubview:self.flashView];

    [self requestAccessAndStart];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.previewLayer.frame = self.view.bounds;
    self.flashView.frame = self.view.bounds;
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    AVCaptureSession *session = self.session;
    if (session && session.isRunning) {
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            [session stopRunning];
        });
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
                }
            });
        }];
    } else if (status == AVAuthorizationStatusDenied || status == AVAuthorizationStatusRestricted) {
        self.messageLabel.text = @"Camera access is disabled. Enable it in Settings > Privacy > Camera.";
    }
}

- (void)configureFrameRate:(AVCaptureDevice *)device {
    NSError *error = nil;
    if (![device lockForConfiguration:&error]) return;

    AVCaptureDeviceFormat *best = nil;
    for (AVCaptureDeviceFormat *format in device.formats) {
        CMVideoDimensions dims = CMVideoFormatDescriptionGetDimensions(format.formatDescription);
        if (dims.width < 1280 || dims.height < 720) continue;
        for (AVFrameRateRange *range in format.videoSupportedFrameRateRanges) {
            if (range.maxFrameRate >= 59.0) {
                best = format;
                break;
            }
        }
        if (best) break;
    }

    if (best) {
        device.activeFormat = best;
        device.activeVideoMinFrameDuration = CMTimeMake(1, 60);
        device.activeVideoMaxFrameDuration = CMTimeMake(1, 60);
    } else {
        for (AVFrameRateRange *range in device.activeFormat.videoSupportedFrameRateRanges) {
            if (range.maxFrameRate >= 59.0) {
                device.activeVideoMinFrameDuration = CMTimeMake(1, 60);
                device.activeVideoMaxFrameDuration = CMTimeMake(1, 60);
                break;
            }
        }
    }
    [device unlockForConfiguration];
}

- (void)updateFPSLabel:(AVCaptureDevice *)device {
    double fps = 0.0;
    if (device) {
        CMTime duration = device.activeVideoMinFrameDuration;
        double seconds = CMTimeGetSeconds(duration);
        if (CMTIME_IS_VALID(duration) && seconds > 0.0) {
            fps = 1.0 / seconds;
        }
    }
    if (fps >= 1.0) {
        self.fpsLabel.text = [NSString stringWithFormat:@"%.0f FPS", fps];
        self.fpsLabel.textColor = (fps >= 59.0) ? [UIColor colorWithRed:0.35 green:1.0 blue:0.55 alpha:1.0]
                                                : [UIColor colorWithRed:1.0 green:0.72 blue:0.25 alpha:1.0];
    } else {
        self.fpsLabel.text = @"-- FPS";
    }
}

- (void)startSession {
    if (self.sessionConfigured) {
        [self runSession];
        return;
    }

    AVCaptureDevice *device = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
    if (!device) {
        self.messageLabel.text = @"No camera is available on this device.";
        return;
    }
    self.videoDevice = device;
    [self configureFrameRate:device];

    NSError *error = nil;
    AVCaptureDeviceInput *input = [AVCaptureDeviceInput deviceInputWithDevice:device error:&error];
    if (!input) {
        self.messageLabel.text = [NSString stringWithFormat:@"Camera could not start: %@", error.localizedDescription ?: @"unknown error"];
        return;
    }

    AVCaptureSession *session = [[AVCaptureSession alloc] init];
    session.sessionPreset = AVCaptureSessionPreset1280x720;
    if ([session canAddInput:input]) [session addInput:input];

    self.stillOutput = [[AVCaptureStillImageOutput alloc] init];
    self.stillOutput.outputSettings = @{ AVVideoCodecKey: AVVideoCodecJPEG };
    if ([session canAddOutput:self.stillOutput]) [session addOutput:self.stillOutput];

    // Deployment target is iOS 10.0, so AVCaptureSessionPresetInputPriority is
    // always available. It keeps our manual 60 FPS format instead of letting
    // the preset override it.
    session.sessionPreset = AVCaptureSessionPresetInputPriority;
    [self configureFrameRate:device];

    self.session = session;
    self.previewLayer.session = session;
    self.sessionConfigured = YES;
    self.messageLabel.text = @"";
    [self updateFPSLabel:device];
    [self runSession];
}

- (void)runSession {
    AVCaptureSession *session = self.session;
    if (!session) return;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        if (!session.isRunning) [session startRunning];
    });
}

#pragma mark - Actions

- (void)toggleCamera {
    AVCaptureSession *session = self.session;
    if (!session) return;

    AVCaptureDevicePosition current = self.videoDevice ? self.videoDevice.position : AVCaptureDevicePositionBack;
    AVCaptureDevice *newDevice = nil;
    for (AVCaptureDevice *d in [AVCaptureDevice devicesWithMediaType:AVMediaTypeVideo]) {
        if (d.position != current) {
            newDevice = d;
            break;
        }
    }
    if (!newDevice) return;

    __weak CocxaceCameraViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        CocxaceCameraViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        [session beginConfiguration];
        for (AVCaptureInput *oldInput in session.inputs) {
            [session removeInput:oldInput];
        }
        [strongSelf configureFrameRate:newDevice];
        NSError *error = nil;
        AVCaptureDeviceInput *newInput = [AVCaptureDeviceInput deviceInputWithDevice:newDevice error:&error];
        if (newInput && [session canAddInput:newInput]) {
            [session addInput:newInput];
        }
        [session commitConfiguration];
        dispatch_async(dispatch_get_main_queue(), ^{
            CocxaceCameraViewController *mainSelf = weakSelf;
            if (!mainSelf) return;
            if (newInput) {
                mainSelf.videoDevice = newDevice;
                [mainSelf updateFPSLabel:newDevice];
            } else {
                mainSelf.statusLabel.text = @"Could not switch camera";
            }
        });
    });
}

- (void)capturePhoto {
    AVCaptureStillImageOutput *output = self.stillOutput;
    if (!output || !self.session) return;

    AVCaptureConnection *connection = [output connectionWithMediaType:AVMediaTypeVideo];
    if (!connection) return;
    if ([connection isVideoOrientationSupported]) {
        connection.videoOrientation = AVCaptureVideoOrientationPortrait;
    }

    __weak CocxaceCameraViewController *weakSelf = self;
    [output captureStillImageAsynchronouslyFromConnection:connection completionHandler:^(CMSampleBufferRef imageDataSampleBuffer, NSError *error) {
        NSData *jpeg = nil;
        if (imageDataSampleBuffer) {
            jpeg = [AVCaptureStillImageOutput jpegStillImageNSDataRepresentation:imageDataSampleBuffer];
        }
        if (!jpeg) {
            dispatch_async(dispatch_get_main_queue(), ^{
                CocxaceCameraViewController *strongSelf = weakSelf;
                if (strongSelf) strongSelf.statusLabel.text = @"Capture failed";
            });
            return;
        }
        UIImage *image = [UIImage imageWithData:jpeg];
        [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
            if (image) [PHAssetCreationRequest creationRequestForAssetFromImage:image];
        } completionHandler:^(BOOL success, NSError *saveError) {
            dispatch_async(dispatch_get_main_queue(), ^{
                CocxaceCameraViewController *strongSelf = weakSelf;
                if (!strongSelf) return;
                [strongSelf flash];
                strongSelf.statusLabel.text = success ? @"Saved to Photos" : @"Could not save photo";
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    CocxaceCameraViewController *laterSelf = weakSelf;
                    if (laterSelf && [laterSelf.statusLabel.text isEqualToString:@"Saved to Photos"]) {
                        laterSelf.statusLabel.text = @"";
                    }
                });
            });
        }];
    }];
}

- (void)flash {
    self.flashView.alpha = 0.85;
    [UIView animateWithDuration:0.25 animations:^{
        self.flashView.alpha = 0.0;
    }];
}

- (void)openSettings {
    UIViewController *root = nil;
    @try {
        dlopen("/System/Library/PrivateFrameworks/Preferences.framework/Preferences", RTLD_NOW);
        NSBundle *prefBundle = [NSBundle bundleWithPath:@"/Library/PreferenceBundles/Cam60Prefs.bundle"];
        if ([prefBundle load]) {
            Class cls = [prefBundle principalClass];
            if (!cls) cls = NSClassFromString(@"Cam60RootListController");
            if (cls) {
                root = [[cls alloc] init];
                if ([root respondsToSelector:@selector(setBundle:)]) {
                    [root performSelector:@selector(setBundle:) withObject:prefBundle];
                }
                root.title = @"Cam60 Settings";
            }
        }
    } @catch (NSException *e) {
        root = nil;
    }
    if (!root) {
        self.statusLabel.text = @"Cam60 settings are not installed";
        return;
    }
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:root];
    [self presentViewController:nav animated:YES completion:nil];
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
    return YES;
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, @"CocxaceCameraAppDelegate");
    }
}
