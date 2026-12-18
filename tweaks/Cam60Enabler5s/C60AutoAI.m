#import "C60AutoAI.h"
#import <CoreFoundation/CoreFoundation.h>
#import <ImageIO/ImageIO.h>
#import <stdlib.h>
#import <math.h>

#define C60_AI_APP_ID CFSTR("com.cocxace.cam60enabler5s")

static double C60AIClamp(double v, double lo, double hi) {
    return (v < lo) ? lo : ((v > hi) ? hi : v);
}

static double C60ExtractISO(NSDictionary *metadata) {
    if (![metadata isKindOfClass:[NSDictionary class]]) return 0.0;
    NSDictionary *exif = metadata[(__bridge NSString *)kCGImagePropertyExifDictionary];
    if (![exif isKindOfClass:[NSDictionary class]]) return 0.0;
    id isos = exif[(__bridge NSString *)kCGImagePropertyExifISOSpeedRatings];
    if ([isos isKindOfClass:[NSArray class]] && [(NSArray *)isos count] > 0) {
        id first = [(NSArray *)isos objectAtIndex:0];
        if ([first respondsToSelector:@selector(doubleValue)]) return [first doubleValue];
    } else if ([isos respondsToSelector:@selector(doubleValue)]) {
        return [isos doubleValue];
    }
    return 0.0;
}

@implementation C60AutoAIResult
@end

@implementation C60AutoAI

+ (BOOL)isEnabled {
    BOOL enabled = YES;
    CFTypeRef raw = CFPreferencesCopyAppValue(CFSTR("aiEnabled"), C60_AI_APP_ID);
    if (raw) {
        if (CFGetTypeID(raw) == CFBooleanGetTypeID()) {
            enabled = CFBooleanGetValue((CFBooleanRef)raw);
        } else if (CFGetTypeID(raw) == CFNumberGetTypeID()) {
            NSInteger v = 0;
            CFNumberGetValue((CFNumberRef)raw, kCFNumberNSIntegerType, &v);
            enabled = (v != 0);
        }
        CFRelease(raw);
    }
    return enabled;
}

+ (C60AutoAIResult *)analyzeImage:(CGImageRef)image {
    return [self analyzeImage:image metadata:nil];
}

+ (C60AutoAIResult *)analyzeImage:(CGImageRef)image metadata:(NSDictionary *)metadata {
    if (!image) return nil;
    CGImageRef strongImage = CGImageRetain(image);
    C60AutoAIResult *result = [[C60AutoAIResult alloc] init];
    double iso = C60ExtractISO(metadata);

    // Downscale to a 96x96 RGBA buffer for accurate percentile + scene analysis.
    const size_t w = 96, h = 96;
    const size_t bytesPerRow = w * 4;
    uint8_t *pixels = (uint8_t *)calloc(h, bytesPerRow);
    if (!pixels) {
        CGImageRelease(strongImage);
        return result;
    }

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(pixels, w, h, 8, bytesPerRow, cs,
                                             kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (!ctx) {
        free(pixels);
        CGImageRelease(strongImage);
        return result;
    }
    CGContextSetInterpolationQuality(ctx, kCGInterpolationLow);
    CGContextSetBlendMode(ctx, kCGBlendModeCopy);
    CGContextDrawImage(ctx, CGRectMake(0.0, 0.0, (CGFloat)w, (CGFloat)h), strongImage);
    CGContextRelease(ctx);
    CGImageRelease(strongImage);

    unsigned long hist[256] = {0};
    double sumR = 0.0, sumG = 0.0, sumB = 0.0, sumL = 0.0, sumL2 = 0.0, sumSat = 0.0;
    double grayR = 0.0, grayG = 0.0, grayB = 0.0;
    long grayN = 0;
    double centerL = 0.0; long centerN = 0;
    double borderL = 0.0; long borderN = 0;
    double darkPx = 0.0, brightPx = 0.0, clipHi = 0.0, clipLo = 0.0;
    double satPx = 0.0, skinPx = 0.0, greenPx = 0.0, bluePx = 0.0;
    const long total = (long)(w * h);

    for (size_t y = 0; y < h; y++) {
        for (size_t x = 0; x < w; x++) {
            const uint8_t *p = pixels + y * bytesPerRow + x * 4;
            double r = p[0] / 255.0, g = p[1] / 255.0, b = p[2] / 255.0;
            double l = 0.2126 * r + 0.7152 * g + 0.0722 * b;
            int bin = (int)(l * 255.0 + 0.5);
            if (bin < 0) bin = 0;
            if (bin > 255) bin = 255;
            hist[bin]++;

            double mx = fmax(r, fmax(g, b));
            double mn = fmin(r, fmin(g, b));
            double sat = (mx > 0.02) ? ((mx - mn) / mx) : 0.0;

            sumR += r; sumG += g; sumB += b;
            sumL += l; sumL2 += l * l; sumSat += sat;

            // Neutral midtone pixels give a cleaner white-balance estimate than
            // saturated objects or clipped highlights.
            if (l > 0.14 && l < 0.88 && sat < 0.28) {
                grayR += r; grayG += g; grayB += b;
                grayN++;
            }

            if (l < 0.12) darkPx += 1.0;
            if (l > 0.88) brightPx += 1.0;
            if (r > 0.97 || g > 0.97 || b > 0.97) clipHi += 1.0;
            if (r < 0.03 && g < 0.03 && b < 0.03) clipLo += 1.0;
            if (sat > 0.45) satPx += 1.0;

            BOOL isCenter = (x >= w / 4 && x < (w * 3) / 4 && y >= h / 4 && y < (h * 3) / 4);
            if (isCenter) { centerL += l; centerN++; } else { borderL += l; borderN++; }

            if (r > 0.28 && r > g && g > b * 0.78 && (r - b) > 0.06 && (r - g) < 0.38 && l > 0.10) skinPx += 1.0;
            if (g > r * 1.06 && g > b * 1.06 && l > 0.10) greenPx += 1.0;
            if (b > r * 1.06 && b > g * 1.02 && l > 0.10) bluePx += 1.0;
        }
    }
    free(pixels);

    // Luminance percentiles (p5, p50, p95) for dynamic-range aware exposure & curve.
    unsigned long acc = 0;
    double p5 = 0.05, p50 = 0.45, p95 = 0.90;
    BOOL got5 = NO, got50 = NO, got95 = NO;
    for (int i = 0; i < 256; i++) {
        acc += hist[i];
        double frac = (double)acc / (double)total;
        if (!got5 && frac >= 0.05) { p5 = i / 255.0; got5 = YES; }
        if (!got50 && frac >= 0.50) { p50 = i / 255.0; got50 = YES; }
        if (!got95 && frac >= 0.95) { p95 = i / 255.0; got95 = YES; }
    }

    double invN = 1.0 / (double)total;
    double meanR = sumR * invN, meanG = sumG * invN, meanB = sumB * invN;
    double meanL = sumL * invN;
    double variance = fmax(0.0, sumL2 * invN - meanL * meanL);
    double stdL = sqrt(variance);
    double meanSat = sumSat * invN;
    double darkFrac = darkPx * invN, brightFrac = brightPx * invN;
    double clipHiFrac = clipHi * invN, clipLoFrac = clipLo * invN;
    double centerLuma = (centerN > 0) ? centerL / (double)centerN : meanL;
    double borderLuma = (borderN > 0) ? borderL / (double)borderN : meanL;
    double skinFrac = skinPx * invN, greenFrac = greenPx * invN, blueFrac = bluePx * invN;
    double satFrac = satPx * invN;
    double dynamicRange = fmax(0.05, p95 - p5);

    // Scene classification with EXIF ISO assist.
    BOOL highISO = (iso >= 400.0);
    BOOL isNight = (meanL < 0.19) || (iso >= 640.0 && meanL < 0.34) || (meanL < 0.24 && stdL < 0.09) || (clipLoFrac > 0.16 && meanL < 0.30);
    BOOL isBacklit = !isNight && ((borderLuma - centerLuma > 0.16) || (brightFrac > 0.18 && centerLuma < 0.42) || (p95 > 0.92 && p5 < 0.10));
    BOOL isPortrait = !isNight && !isBacklit && (skinFrac > 0.075) && (satFrac < 0.32);
    BOOL isLandscape = !isNight && !isBacklit && !isPortrait && ((greenFrac + blueFrac) > 0.36) && (meanSat > 0.18);
    BOOL isBright = !isNight && !isBacklit && !isPortrait && !isLandscape && (meanL > 0.62);

    NSString *scene = @"auto";
    NSString *styleName = @"SmartISP";
    double targetLuma = 0.47;
    double evFloor = -0.35, evCeil = 0.48;

    double exposureEV = 0.0, shadowAmount = 0.42, highlightAmount = 0.86;
    double curveStrength = 0.032;
    double saturation = 1.08, contrast = 1.04, vibrance = 0.22;
    double warmth = 0.02, lumaSharpen = 0.42, sharpenRadius = 1.4, sharpenIntensity = 0.34;
    double denoiseLevel = 0.0;
    BOOL denoise = NO;

    if (isNight) {
        scene = @"night"; styleName = @"NightISP"; targetLuma = 0.38;
        evFloor = 0.12; evCeil = 0.85;
        shadowAmount = 0.64; highlightAmount = 0.92;
        curveStrength = 0.018;
        saturation = 1.06; contrast = 1.02; vibrance = 0.14;
        warmth = 0.03; lumaSharpen = 0.22; sharpenRadius = 1.3; sharpenIntensity = 0.18;
        denoise = YES;
        denoiseLevel = (iso >= 800.0) ? 0.032 : 0.022;
    } else if (isBacklit) {
        scene = @"backlit"; styleName = @"SmartHDR"; targetLuma = 0.47;
        evFloor = 0.05; evCeil = 0.62;
        shadowAmount = 0.76; highlightAmount = 0.72;
        curveStrength = 0.026;
        saturation = 1.06; contrast = 1.03; vibrance = 0.18;
        warmth = 0.02; lumaSharpen = 0.38; sharpenRadius = 1.4; sharpenIntensity = 0.30;
    } else if (isPortrait) {
        scene = @"portrait"; styleName = @"PortraitISP"; targetLuma = 0.48;
        evFloor = -0.28; evCeil = 0.38;
        shadowAmount = 0.38; highlightAmount = 0.90;
        curveStrength = 0.024;
        saturation = 1.04; contrast = 1.03; vibrance = 0.12;
        warmth = 0.09; lumaSharpen = 0.28; sharpenRadius = 1.25; sharpenIntensity = 0.20;
    } else if (isLandscape) {
        scene = @"landscape"; styleName = @"VividISP"; targetLuma = 0.46;
        evFloor = -0.25; evCeil = 0.28;
        shadowAmount = 0.30; highlightAmount = 0.82;
        curveStrength = 0.040;
        saturation = 1.13; contrast = 1.06; vibrance = 0.28;
        warmth = -0.01; lumaSharpen = 0.50; sharpenRadius = 1.5; sharpenIntensity = 0.40;
    } else if (isBright) {
        scene = @"bright"; styleName = @"BrightHDR"; targetLuma = 0.54;
        evFloor = -0.45; evCeil = 0.05;
        shadowAmount = 0.32; highlightAmount = 0.74;
        curveStrength = 0.030;
        saturation = 1.08; contrast = 1.04; vibrance = 0.16;
        warmth = 0.01; lumaSharpen = 0.44; sharpenRadius = 1.4; sharpenIntensity = 0.32;
    }

    // Flat/hazy frame boost (low dynamic range) vs punchy frame restraint.
    if (dynamicRange < 0.52 && !isNight) {
        curveStrength += 0.016;
        contrast += 0.03;
    }

    // Moderate-to-high ISO indoor shots: add gentle noise cleanup and avoid sharpening grain.
    if (!denoise && highISO) {
        denoise = YES;
        denoiseLevel = C60AIClamp((iso - 250.0) / 30000.0 + 0.012, 0.012, 0.028);
        lumaSharpen *= 0.65;
        sharpenIntensity *= 0.65;
    }

    // Percentile + mean blended auto-exposure with highlight protection.
    double refLuma = 0.65 * meanL + 0.35 * p50;
    double baseEV = log2(targetLuma / fmax(refLuma, 0.03)) * 0.55;
    if (isNight) baseEV += 0.14;
    if (isBacklit) baseEV += 0.18;
    if (clipHiFrac > 0.08) baseEV = fmin(baseEV, -0.08);
    if (clipHiFrac > 0.22) baseEV = fmin(baseEV, -0.24);
    if (darkFrac > 0.42 && clipHiFrac < 0.03) baseEV += 0.10;
    exposureEV = C60AIClamp(baseEV, evFloor, evCeil);

    // Neutral-pixel gray-world white balance (falls back to global mean if few neutral pixels).
    double estR = (grayN > total / 16) ? (grayR / (double)grayN) : meanR;
    double estG = (grayN > total / 16) ? (grayG / (double)grayN) : meanG;
    double estB = (grayN > total / 16) ? (grayB / (double)grayN) : meanB;
    double avg = (estR + estG + estB) / 3.0;
    double wbR = avg / fmax(estR, 0.03);
    double wbG = avg / fmax(estG, 0.03);
    double wbB = avg / fmax(estB, 0.03);
    double wbStrength = 0.60 * C60AIClamp(1.0 - meanSat * 0.85, 0.28, 1.0);
    wbR = C60AIClamp(1.0 + (wbR - 1.0) * wbStrength, 0.85, 1.17);
    wbG = C60AIClamp(1.0 + (wbG - 1.0) * wbStrength, 0.86, 1.16);
    wbB = C60AIClamp(1.0 + (wbB - 1.0) * wbStrength, 0.85, 1.17);

    // Fold subtle stylistic warmth into the matrix while preserving luminance.
    wbR *= 1.0 + warmth * 0.10;
    wbB *= 1.0 - warmth * 0.10;
    double lum = 0.2126 * wbR + 0.7152 * wbG + 0.0722 * wbB;
    if (lum > 0.001) { wbR /= lum; wbG /= lum; wbB /= lum; }

    result.scene = scene;
    result.styleName = styleName;
    result.meanLuma = meanL;
    result.iso = iso;
    result.exposureEV = exposureEV;
    result.shadowAmount = shadowAmount;
    result.highlightAmount = highlightAmount;
    result.curveStrength = curveStrength;
    result.saturation = saturation;
    result.contrast = contrast;
    result.vibrance = vibrance;
    result.gainR = wbR;
    result.gainG = wbG;
    result.gainB = wbB;
    result.lumaSharpen = lumaSharpen;
    result.sharpenRadius = sharpenRadius;
    result.sharpenIntensity = sharpenIntensity;
    result.denoise = denoise;
    result.denoiseLevel = denoiseLevel;
    result.summary = [NSString stringWithFormat:@"scene=%@ style=%@ iso=%.0f luma=%.2f dr=%.2f EV=%+.2f WB=%.2f/%.2f/%.2f",
                      scene, styleName, iso, meanL, dynamicRange, exposureEV, wbR, wbG, wbB];
    return result;
}

static CIImage *C60ApplyFilter(NSString *name, CIImage *input, NSDictionary<NSString *, id> *params) {
    if (!input || !name.length) return input;
    @try {
        CIFilter *filter = [CIFilter filterWithName:name];
        if (!filter) return input;
        [filter setValue:input forKey:kCIInputImageKey];
        for (NSString *key in params) {
            [filter setValue:params[key] forKey:key];
        }
        CIImage *out = [filter outputImage];
        return out ?: input;
    } @catch (NSException *e) {
        return input;
    }
}

+ (CIImage *)applyResult:(C60AutoAIResult *)result toImage:(CIImage *)input {
    if (!input || !result) return input;
    CIImage *img = input;
    @try {
        // 1. White balance + warmth matrix.
        CIFilter *matrix = [CIFilter filterWithName:@"CIColorMatrix"];
        if (matrix) {
            [matrix setValue:img forKey:kCIInputImageKey];
            [matrix setValue:[CIVector vectorWithX:result.gainR Y:0.0 Z:0.0 W:0.0] forKey:@"inputRVector"];
            [matrix setValue:[CIVector vectorWithX:0.0 Y:result.gainG Z:0.0 W:0.0] forKey:@"inputGVector"];
            [matrix setValue:[CIVector vectorWithX:0.0 Y:0.0 Z:result.gainB W:0.0] forKey:@"inputBVector"];
            [matrix setValue:[CIVector vectorWithX:0.0 Y:0.0 Z:0.0 W:1.0] forKey:@"inputAVector"];
            [matrix setValue:[CIVector vectorWithX:0.0 Y:0.0 Z:0.0 W:0.0] forKey:@"inputBiasVector"];
            img = [matrix outputImage] ?: img;
        }

        // 2. Adaptive exposure.
        if (fabs(result.exposureEV) > 0.01) {
            img = C60ApplyFilter(@"CIExposureAdjust", img, @{ @"inputEV" : @(result.exposureEV) });
        }

        // 3. Smart HDR tone mapping (shadow lift + highlight recovery).
        if (result.shadowAmount > 0.01 || result.highlightAmount < 0.99) {
            img = C60ApplyFilter(@"CIHighlightShadowAdjust", img, @{
                @"inputShadowAmount" : @(result.shadowAmount),
                @"inputHighlightAmount" : @(result.highlightAmount)
            });
        }

        // 4. Filmic micro-contrast S-curve.
        if (result.curveStrength > 0.005) {
            double s = C60AIClamp(result.curveStrength, 0.0, 0.06);
            img = C60ApplyFilter(@"CIToneCurve", img, @{
                @"inputPoint0" : [CIVector vectorWithX:0.0 Y:0.0],
                @"inputPoint1" : [CIVector vectorWithX:0.25 Y:(0.25 - s)],
                @"inputPoint2" : [CIVector vectorWithX:0.50 Y:0.50],
                @"inputPoint3" : [CIVector vectorWithX:0.75 Y:(0.75 + s * 0.85)],
                @"inputPoint4" : [CIVector vectorWithX:1.0 Y:1.0]
            });
        }

        // 5. Contrast, saturation & skin-safe vibrance.
        img = C60ApplyFilter(@"CIColorControls", img, @{
            @"inputSaturation" : @(result.saturation),
            @"inputContrast" : @(result.contrast),
            @"inputBrightness" : @(0.0)
        });
        if (fabs(result.vibrance) > 0.005) {
            img = C60ApplyFilter(@"CIVibrance", img, @{ @"inputAmount" : @(result.vibrance) });
        }

        // 6. ISO-adaptive noise reduction, then luminance sharpening + local micro-detail.
        if (result.denoise) {
            img = C60ApplyFilter(@"CINoiseReduction", img, @{
                @"inputNoiseLevel" : @(MAX(0.005, result.denoiseLevel)),
                @"inputSharpness" : @(0.42)
            });
        }
        if (result.lumaSharpen > 0.02) {
            img = C60ApplyFilter(@"CISharpenLuminance", img, @{
                @"inputSharpness" : @(result.lumaSharpen)
            });
        }
        if (result.sharpenIntensity > 0.01) {
            img = C60ApplyFilter(@"CIUnsharpMask", img, @{
                @"inputRadius" : @(result.sharpenRadius),
                @"inputIntensity" : @(result.sharpenIntensity)
            });
        }
    } @catch (NSException *e) {
        return img;
    }
    return img;
}

@end
