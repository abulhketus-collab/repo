#import <Foundation/Foundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <math.h>
#import <stdint.h>
#import <string.h>

// Generates a tiny low-amplitude, soft crystal/velvet 16-bit PCM WAV once in /tmp
// and plays it via AudioServicesPlaySystemSound:
// - ZERO vibration motor buzz (safe for iPhone 5s ERM motor)
// - Quiet, smooth, pleasant to the ear (~11% peak amplitude, soft envelope)
// - Respects the hardware mute switch and never interrupts playing music.

static inline SystemSoundID CocxaceCreateSoftTapSound(NSString *fileName,
                                                      double f1,
                                                      double f2,
                                                      double f3,
                                                      double durationSec,
                                                      double peakGain) {
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:fileName];
    if (!path.length) path = [@"/tmp" stringByAppendingPathComponent:fileName];

    const uint32_t sampleRate = 44100;
    const uint32_t numSamples = (uint32_t)(sampleRate * durationSec);
    const uint32_t dataBytes = numSamples * sizeof(int16_t);
    const uint32_t fileBytes = 44 + dataBytes;

    NSMutableData *wav = [NSMutableData dataWithLength:fileBytes];
    uint8_t *b = (uint8_t *)wav.mutableBytes;
    if (!b) return 0;

    // RIFF WAVE header (44 bytes, little-endian)
    memcpy(b + 0, "RIFF", 4);
    uint32_t riffSize = fileBytes - 8;
    memcpy(b + 4, &riffSize, 4);
    memcpy(b + 8, "WAVE", 4);
    memcpy(b + 12, "fmt ", 4);
    uint32_t fmtSize = 16;
    uint16_t audioFormat = 1;
    uint16_t numChannels = 1;
    uint32_t byteRate = sampleRate * 2;
    uint16_t blockAlign = 2;
    uint16_t bitsPerSample = 16;
    memcpy(b + 16, &fmtSize, 4);
    memcpy(b + 20, &audioFormat, 2);
    memcpy(b + 22, &numChannels, 2);
    memcpy(b + 24, &sampleRate, 4);
    memcpy(b + 28, &byteRate, 4);
    memcpy(b + 32, &blockAlign, 2);
    memcpy(b + 34, &bitsPerSample, 2);
    memcpy(b + 36, "data", 4);
    memcpy(b + 40, &dataBytes, 4);

    int16_t *pcm = (int16_t *)(b + 44);
    const double twoPi = 6.283185307179586;
    const double attackSec = 0.0028;
    double phase1 = 0.0, phase2 = 0.0, phase3 = 0.0;

    for (uint32_t i = 0; i < numSamples; i++) {
        double t = (double)i / (double)sampleRate;
        double u = t / durationSec;
        // Smooth raised-cosine attack + silky exponential decay + clean tail fade
        double env = exp(-t * 74.0);
        if (t < attackSec) {
            env *= 0.5 * (1.0 - cos(M_PI * (t / attackSec)));
        }
        if (u > 0.82) {
            double tail = (1.0 - u) / 0.18;
            if (tail < 0.0) tail = 0.0;
            env *= tail;
        }
        // Subtle gentle pitch settle for organic glass/marimba warmth
        double bend = 1.0 - 0.035 * u;
        phase1 += twoPi * (f1 * bend) / (double)sampleRate;
        phase2 += twoPi * (f2 * bend) / (double)sampleRate;
        phase3 += twoPi * (f3 * bend) / (double)sampleRate;

        double s = 0.62 * sin(phase1) + 0.28 * sin(phase2) + 0.10 * sin(phase3);
        double sample = s * env * peakGain;
        if (sample > 0.95) sample = 0.95;
        if (sample < -0.95) sample = -0.95;
        pcm[i] = (int16_t)llround(sample * 32767.0);
    }

    @try {
        [wav writeToFile:path atomically:YES];
        NSURL *url = [NSURL fileURLWithPath:path];
        SystemSoundID sid = 0;
        OSStatus st = AudioServicesCreateSystemSoundID((__bridge CFURLRef)url, &sid);
        if (st == kAudioServicesNoError && sid != 0) {
            return sid;
        }
    } @catch (NSException *e) {
    }
    return 0;
}

static inline void CocxacePlaySoftGlintTap(void) {
    static SystemSoundID sid = 0;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // Soft, quiet crystal glass tap (G5 + D6 + G6, ~11% amplitude, 52ms)
        sid = CocxaceCreateSoftTapSound(@"cocxace_soft_glint_v1.wav", 784.0, 1174.66, 1567.98, 0.052, 0.11);
    });
    if (sid != 0) {
        AudioServicesPlaySystemSound(sid);
    }
}

static inline void CocxacePlaySoftAuraTap(void) {
    static SystemSoundID sid = 0;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // Soft, quiet velvet marimba tap (D5 + A5 + D6, ~11% amplitude, 48ms)
        sid = CocxaceCreateSoftTapSound(@"cocxace_soft_aura_v1.wav", 587.33, 880.0, 1174.66, 0.048, 0.11);
    });
    if (sid != 0) {
        AudioServicesPlaySystemSound(sid);
    }
}
