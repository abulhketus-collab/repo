// C60AutoAI - hidden per-shot computational ISP for the Cam60 camera app.
//
// Runs entirely on-device with CoreGraphics + CoreImage (iOS 10-12 / A7 safe).
// Measures luminance percentiles, dynamic range, colour cast, backlight ratio,
// skin/sky/foliage coverage and EXIF ISO per shot, then configures white balance,
// exposure, HDR tone mapping, micro-contrast curve, vibrance, ISO-adaptive noise
// reduction and luminance sharpening with zero visible AI controls in Camera UI.
//
// The only switch is "aiEnabled" in Cam60Enabler5s Settings (default YES).

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreImage/CoreImage.h>

@interface C60AutoAIResult : NSObject

@property (nonatomic, copy) NSString *scene;
@property (nonatomic, copy) NSString *styleName;
@property (nonatomic, assign) double meanLuma;
@property (nonatomic, assign) double iso;
@property (nonatomic, assign) double exposureEV;
@property (nonatomic, assign) double shadowAmount;
@property (nonatomic, assign) double highlightAmount;
@property (nonatomic, assign) double curveStrength;
@property (nonatomic, assign) double saturation;
@property (nonatomic, assign) double contrast;
@property (nonatomic, assign) double vibrance;
@property (nonatomic, assign) double gainR;
@property (nonatomic, assign) double gainG;
@property (nonatomic, assign) double gainB;
@property (nonatomic, assign) double lumaSharpen;
@property (nonatomic, assign) double sharpenRadius;
@property (nonatomic, assign) double sharpenIntensity;
@property (nonatomic, assign) BOOL denoise;
@property (nonatomic, assign) double denoiseLevel;
@property (nonatomic, copy) NSString *summary;

@end

@interface C60AutoAI : NSObject

+ (BOOL)isEnabled;
+ (C60AutoAIResult *)analyzeImage:(CGImageRef)image;
+ (C60AutoAIResult *)analyzeImage:(CGImageRef)image metadata:(NSDictionary *)metadata;
+ (CIImage *)applyResult:(C60AutoAIResult *)result toImage:(CIImage *)input;

@end
