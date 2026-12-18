#import "MintBoxInstaller.h"
#import "MintBoxCatalog.h"
#import "MintBoxTLS.h"
#import "../CocxaceLog.h"
#import <CoreFoundation/CoreFoundation.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <spawn.h>
#import <sys/stat.h>
#import <sys/wait.h>
#import <unistd.h>
#import <zlib.h>

extern char **environ;

static NSString *MintBoxDownloadsDir(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *preferred = @"/var/mobile/Media/Downloads/MintBox";
    if (![fm fileExistsAtPath:preferred]) {
        [fm createDirectoryAtPath:preferred withIntermediateDirectories:YES attributes:nil error:NULL];
    }
    if ([fm isWritableFileAtPath:preferred]) {
        chmod([preferred fileSystemRepresentation], 0755);
        return preferred;
    }
    NSString *fallback = [@"/tmp" stringByAppendingPathComponent:@"MintBox"];
    if (![fm fileExistsAtPath:fallback]) {
        [fm createDirectoryAtPath:fallback withIntermediateDirectories:YES attributes:nil error:NULL];
    }
    chmod([fallback fileSystemRepresentation], 0777);
    return fallback;
}

static BOOL MintBoxAutoCleanIPA(void) {
    CFTypeRef raw = CFPreferencesCopyAppValue(CFSTR("autoCleanIPA"), CFSTR("com.cocxace.mintbox"));
    BOOL clean = YES;
    if (raw) {
        if (CFGetTypeID(raw) == CFBooleanGetTypeID()) clean = CFBooleanGetValue((CFBooleanRef)raw);
        else if (CFGetTypeID(raw) == CFNumberGetTypeID()) {
            NSInteger n = 0; CFNumberGetValue((CFNumberRef)raw, kCFNumberNSIntegerType, &n); clean = (n != 0);
        }
        CFRelease(raw);
    }
    return clean;
}

static uint16_t MBReadLE16(const uint8_t *p) { return (uint16_t)(p[0] | ((uint16_t)p[1] << 8)); }
static uint32_t MBReadLE32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static BOOL MintBoxFileLooksLikeZIP(NSString *path) {
    NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:path];
    if (!fh) return NO;
    NSData *head = [fh readDataOfLength:4];
    [fh closeFile];
    if (head.length < 4) return NO;
    const uint8_t *b = (const uint8_t *)head.bytes;
    return (b[0] == 'P' && b[1] == 'K' && b[2] == 0x03 && b[3] == 0x04);
}

// Pure-C zlib IPA extractor: extracts Payload/<App>.app to outExtractDir and returns path to <App>.app.
// Avoids depending on external /usr/bin/unzip and guarantees iOS 10.3.3 LSApplicationWorkspace compatibility!
static NSString *MintBoxExtractAppFromIPA(NSString *ipaPath, NSString *extractDir, NSString **outBundleId, NSString **outMinOS) {
    NSData *zipData = [NSData dataWithContentsOfFile:ipaPath options:NSDataReadingMappedIfSafe error:NULL];
    if (!zipData || zipData.length < 22) return nil;
    const uint8_t *bytes = (const uint8_t *)zipData.bytes;
    size_t len = zipData.length;

    // Locate End of Central Directory (PK\x05\x06)
    size_t searchStart = (len > 65558) ? (len - 65558) : 0;
    ssize_t eocdPos = -1;
    for (ssize_t i = (ssize_t)len - 22; i >= (ssize_t)searchStart; i--) {
        if (bytes[i] == 'P' && bytes[i+1] == 'K' && bytes[i+2] == 0x05 && bytes[i+3] == 0x06) {
            eocdPos = i;
            break;
        }
    }
    if (eocdPos < 0) return nil;

    uint32_t cdSize = MBReadLE32(bytes + eocdPos + 12);
    uint32_t cdOffset = MBReadLE32(bytes + eocdPos + 16);
    if ((uint64_t)cdOffset + (uint64_t)cdSize > len) return nil;

    NSFileManager *fm = [NSFileManager defaultManager];
    [fm removeItemAtPath:extractDir error:NULL];
    [fm createDirectoryAtPath:extractDir withIntermediateDirectories:YES attributes:nil error:NULL];
    chmod([extractDir fileSystemRepresentation], 0755);

    NSString *appBundlePath = nil;
    size_t pos = cdOffset;
    size_t cdEnd = cdOffset + cdSize;

    while (pos + 46 <= cdEnd) {
        if (bytes[pos] != 'P' || bytes[pos+1] != 'K' || bytes[pos+2] != 0x01 || bytes[pos+3] != 0x02) break;
        uint16_t method = MBReadLE16(bytes + pos + 10);
        uint32_t compSize = MBReadLE32(bytes + pos + 20);
        uint32_t uncompSize = MBReadLE32(bytes + pos + 24);
        uint16_t nameLen = MBReadLE16(bytes + pos + 28);
        uint16_t extraLen = MBReadLE16(bytes + pos + 30);
        uint16_t commentLen = MBReadLE16(bytes + pos + 32);
        uint32_t extAttr = MBReadLE32(bytes + pos + 38);
        uint32_t localOff = MBReadLE32(bytes + pos + 42);
        if (pos + 46 + nameLen > cdEnd) break;

        NSString *relPath = [[NSString alloc] initWithBytes:(bytes + pos + 46) length:nameLen encoding:NSUTF8StringEncoding];
        pos += 46 + nameLen + extraLen + commentLen;

        if (!relPath.length || [relPath rangeOfString:@".."].location != NSNotFound) continue;
        if (![relPath hasPrefix:@"Payload/"]) continue;

        NSArray<NSString *> *parts = [relPath pathComponents];
        if (parts.count >= 2 && [parts[1] hasSuffix:@".app"] && !appBundlePath) {
            appBundlePath = [[extractDir stringByAppendingPathComponent:@"Payload"] stringByAppendingPathComponent:parts[1]];
        }

        NSString *fullDest = [extractDir stringByAppendingPathComponent:relPath];
        if ([relPath hasSuffix:@"/"]) {
            [fm createDirectoryAtPath:fullDest withIntermediateDirectories:YES attributes:nil error:NULL];
            chmod([fullDest fileSystemRepresentation], 0755);
            continue;
        }

        if ((uint64_t)localOff + 30 > len) continue;
        uint16_t lNameLen = MBReadLE16(bytes + localOff + 26);
        uint16_t lExtraLen = MBReadLE16(bytes + localOff + 28);
        size_t dataStart = (size_t)localOff + 30 + lNameLen + lExtraLen;
        if (dataStart + compSize > len) continue;

        NSString *parentDir = [fullDest stringByDeletingLastPathComponent];
        [fm createDirectoryAtPath:parentDir withIntermediateDirectories:YES attributes:nil error:NULL];

        NSData *outData = nil;
        if (method == 0) {
            outData = [NSData dataWithBytes:(bytes + dataStart) length:compSize];
        } else if (method == 8) {
            NSMutableData *buf = [NSMutableData dataWithLength:(uncompSize > 0 ? uncompSize : 1)];
            z_stream strm;
            memset(&strm, 0, sizeof(strm));
            strm.next_in = (Bytef *)(bytes + dataStart);
            strm.avail_in = (uInt)compSize;
            strm.next_out = (Bytef *)buf.mutableBytes;
            strm.avail_out = (uInt)buf.length;
            if (inflateInit2(&strm, -MAX_WBITS) == Z_OK) {
                int zrc = Z_OK;
                while (zrc == Z_OK) {
                    if (strm.avail_out == 0) {
                        size_t oldLen = buf.length;
                        [buf increaseLengthBy:65536];
                        strm.next_out = (Bytef *)buf.mutableBytes + oldLen;
                        strm.avail_out = 65536;
                    }
                    zrc = inflate(&strm, Z_NO_FLUSH);
                }
                if (zrc == Z_STREAM_END) {
                    buf.length = strm.total_out;
                    outData = buf;
                }
                inflateEnd(&strm);
            }
        }
        if (outData) {
            [outData writeToFile:fullDest atomically:NO];
            mode_t unixMode = (mode_t)((extAttr >> 16) & 0777);
            if (unixMode == 0) unixMode = 0644;
            // Ensure app executable keeps +x bit
            chmod([fullDest fileSystemRepresentation], unixMode | 0444);
        }
    }

    if (appBundlePath.length) {
        NSString *plistPath = [appBundlePath stringByAppendingPathComponent:@"Info.plist"];
        NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:plistPath];
        if ([info isKindOfClass:[NSDictionary class]]) {
            NSString *bid = info[@"CFBundleIdentifier"];
            NSString *minOS = info[@"MinimumOSVersion"];
            NSString *exe = info[@"CFBundleExecutable"];
            if (outBundleId && [bid isKindOfClass:[NSString class]]) *outBundleId = bid;
            if (outMinOS && [minOS isKindOfClass:[NSString class]]) *outMinOS = minOS;
            if ([exe isKindOfClass:[NSString class]] && exe.length) {
                NSString *exePath = [appBundlePath stringByAppendingPathComponent:exe];
                chmod([exePath fileSystemRepresentation], 0755);
            }
        }
        chmod([appBundlePath fileSystemRepresentation], 0755);
    }
    return appBundlePath;
}

static NSString *MintBoxFormatNSError(NSError *err) {
    if (!err) return @"rejected";
    NSMutableString *s = [NSMutableString string];
    NSError *cur = err;
    int depth = 0;
    while (cur && depth < 3) {
        if (depth > 0) [s appendString:@" / "];
        [s appendFormat:@"%@ (%@:%ld)", cur.localizedDescription ?: @"err", cur.domain ?: @"?", (long)cur.code];
        cur = cur.userInfo[NSUnderlyingErrorKey];
        depth++;
    }
    return s;
}

@interface MintBoxInstaller () <NSURLSessionDownloadDelegate>
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, strong) NSURLSessionDownloadTask *downloadTask;
@property (nonatomic, copy) NSString *activeEntryId;
@property (nonatomic, copy) NSString *activeBundleId;
@property (nonatomic, copy) MintBoxProgressBlock progressBlock;
@property (nonatomic, copy) MintBoxCompleteBlock completionBlock;
@property (nonatomic, assign) BOOL isBusy;
@property (nonatomic, assign) NSTimeInterval lastTickTime;
@property (nonatomic, assign) int64_t lastWrittenBytes;
@property (nonatomic, assign) double smoothedSpeedBps;
@end

@implementation MintBoxInstaller

- (void)downloadAndInstallURL:(NSString *)urlString
                      entryId:(NSString *)entryId
                     bundleId:(nullable NSString *)bundleId
                     progress:(MintBoxProgressBlock)progressBlock
                   completion:(MintBoxCompleteBlock)completionBlock {
    [self cancelCurrentTask];

    NSURL *url = [NSURL URLWithString:[urlString stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]];
    if (!url || (![url.scheme isEqualToString:@"http"] && ![url.scheme isEqualToString:@"https"])) {
        if (completionBlock) completionBlock(NO, nil, @"Некорректная ссылка на .ipa");
        return;
    }

    self.isBusy = YES;
    self.activeEntryId = entryId.length ? entryId : @"custom_app";
    self.activeBundleId = bundleId ?: @"";
    self.progressBlock = progressBlock;
    self.completionBlock = completionBlock;
    self.lastTickTime = [NSDate timeIntervalSinceReferenceDate];
    self.lastWrittenBytes = 0;
    self.smoothedSpeedBps = 0.0;

    if (self.progressBlock) {
        self.progressBlock(0.0f, 0, 0, @"> Подключение к серверу...");
    }

    NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration defaultSessionConfiguration];
    cfg.timeoutIntervalForRequest = 30.0;
    cfg.timeoutIntervalForResource = 600.0;
    self.session = [NSURLSession sessionWithConfiguration:cfg delegate:self delegateQueue:nil];

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    [req setValue:@"MintBox95/2.0 (iPhone; iOS 10.3.3)" forHTTPHeaderField:@"User-Agent"];
    self.downloadTask = [self.session downloadTaskWithRequest:req];
    [self.downloadTask resume];
    CocxaceLog(@"MintBox", @"info", @"download_start", @"id=%@ url=%@", self.activeEntryId, urlString);
}

- (void)cancelCurrentTask {
    if (self.downloadTask) {
        [self.downloadTask cancel];
        self.downloadTask = nil;
    }
    if (self.session) {
        [self.session invalidateAndCancel];
        self.session = nil;
    }
    self.isBusy = NO;
}

// Accept modern GitHub Pages / GitHub Releases TLS certs on iOS 10.3.3 whose 2017 CA store expired.
- (void)URLSession:(NSURLSession *)session
didReceiveChallenge:(NSURLAuthenticationChallenge *)challenge
 completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition, NSURLCredential * _Nullable))completionHandler {
    [[MintBoxLegacyTLSDelegate shared] URLSession:session didReceiveChallenge:challenge completionHandler:completionHandler];
}

- (void)URLSession:(NSURLSession *)session
      downloadTask:(NSURLSessionDownloadTask *)downloadTask
      didWriteData:(int64_t)bytesWritten
 totalBytesWritten:(int64_t)totalBytesWritten
totalBytesExpectedToWrite:(int64_t)totalBytesExpectedToWrite {
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    NSTimeInterval dt = now - self.lastTickTime;
    if (dt >= 0.25) {
        double inst = (double)(totalBytesWritten - self.lastWrittenBytes) / dt;
        self.smoothedSpeedBps = (self.smoothedSpeedBps > 1.0) ? (0.65 * self.smoothedSpeedBps + 0.35 * inst) : inst;
        self.lastTickTime = now;
        self.lastWrittenBytes = totalBytesWritten;
    }

    float prog = (totalBytesExpectedToWrite > 0)
        ? (float)((double)totalBytesWritten / (double)totalBytesExpectedToWrite)
        : 0.0f;
    if (prog < 0.0f) prog = 0.0f;
    if (prog > 1.0f) prog = 1.0f;

    double mbDone = (double)totalBytesWritten / 1048576.0;
    double mbTot = (double)totalBytesExpectedToWrite / 1048576.0;
    NSString *spdStr = (self.smoothedSpeedBps >= 1048576.0)
        ? [NSString stringWithFormat:@"%.1f MB/s", self.smoothedSpeedBps / 1048576.0]
        : [NSString stringWithFormat:@"%.0f KB/s", self.smoothedSpeedBps / 1024.0];
    NSString *line = (totalBytesExpectedToWrite > 0)
        ? [NSString stringWithFormat:@"> Загрузка: %.1f / %.1f MB (%@)", mbDone, mbTot, spdStr]
        : [NSString stringWithFormat:@"> Загрузка: %.1f MB (%@)", mbDone, spdStr];

    MintBoxProgressBlock pb = self.progressBlock;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (pb) pb(prog * 0.80f, totalBytesWritten, totalBytesExpectedToWrite, line);
    });
}

- (void)URLSession:(NSURLSession *)session
      downloadTask:(NSURLSessionDownloadTask *)downloadTask
didFinishDownloadingToURL:(NSURL *)location {
    NSHTTPURLResponse *http = [downloadTask.response isKindOfClass:[NSHTTPURLResponse class]]
        ? (NSHTTPURLResponse *)downloadTask.response : nil;
    if (http && (http.statusCode < 200 || http.statusCode >= 300)) {
        [self finishWithSuccess:NO path:nil message:[NSString stringWithFormat:@"Сервер вернул HTTP %ld", (long)http.statusCode]];
        return;
    }

    NSString *dir = MintBoxDownloadsDir();
    NSString *safeName = [[self.activeEntryId componentsSeparatedByCharactersInSet:[[NSCharacterSet alphanumericCharacterSet] invertedSet]] componentsJoinedByString:@"_"];
    if (!safeName.length) safeName = @"app";
    NSString *destPath = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.ipa", safeName]];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm removeItemAtPath:destPath error:NULL];

    NSError *moveErr = nil;
    if (![fm moveItemAtURL:location toURL:[NSURL fileURLWithPath:destPath] error:&moveErr]) {
        [self finishWithSuccess:NO path:nil message:[NSString stringWithFormat:@"Ошибка сохранения .ipa: %@", moveErr.localizedDescription ?: @"IO"]];
        return;
    }
    chmod([destPath fileSystemRepresentation], 0644);

    if (!MintBoxFileLooksLikeZIP(destPath)) {
        [fm removeItemAtPath:destPath error:NULL];
        [self finishWithSuccess:NO path:nil message:@"Скачанный файл повреждён (не .ipa архив)."];
        return;
    }

    MintBoxProgressBlock pb = self.progressBlock;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (pb) pb(0.86f, 0, 0, @"> Распаковка и проверка Info.plist...");
    });

    NSString *extractDir = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"_ext_%@", safeName]];
    NSString *parsedBid = nil;
    NSString *parsedMinOS = nil;
    NSString *appPath = MintBoxExtractAppFromIPA(destPath, extractDir, &parsedBid, &parsedMinOS);
    NSString *effectiveBid = parsedBid.length ? parsedBid : self.activeBundleId;

    // Warn clearly if this IPA requires a newer iOS version than the device
    if (parsedMinOS.length && ![MintBoxCatalog isMinOSCompatibleWithDevice:parsedMinOS]) {
        [fm removeItemAtPath:extractDir error:NULL];
        NSString *cur = [[UIDevice currentDevice] systemVersion];
        [self finishWithSuccess:NO path:destPath message:[NSString stringWithFormat:@"Это приложение требует iOS %@+, а у вас iOS %@. Файл .ipa сохранён.", parsedMinOS, cur]];
        return;
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        if (pb) pb(0.92f, 0, 0, @"> Установка через AppSync Unified...");
    });

    NSString *installErrMsg = nil;
    BOOL installed = [self installIPAAtPath:destPath extractedAppPath:appPath bundleId:effectiveBid errorMessage:&installErrMsg];
    [fm removeItemAtPath:extractDir error:NULL];

    if (installed) {
        CocxaceLog(@"MintBox", @"info", @"install_ok", @"id=%@ bid=%@", self.activeEntryId, effectiveBid ?: @"");
        if (MintBoxAutoCleanIPA()) {
            [fm removeItemAtPath:destPath error:NULL];
            destPath = nil;
        }
        [self finishWithSuccess:YES path:destPath message:@"Установлено! Иконка появилась на рабочем столе."];
    } else {
        CocxaceLog(@"MintBox", @"error", @"install_fail", @"id=%@ err=%@", self.activeEntryId, installErrMsg ?: @"unknown");
        BOOL hasAppSync = [MintBoxCatalog isAppSyncUnifiedInstalled];
        NSString *hint = hasAppSync
            ? [NSString stringWithFormat:@"Ошибка установки (%@). Файл .ipa сохранён — можно открыть в Filza.", installErrMsg ?: @"installd"]
            : [NSString stringWithFormat:@"Требуется AppSync Unified! Установите его в Cydia/Sileo (cydia.akemi.ai). Ошибка: %@", installErrMsg ?: @"signature"];
        [self finishWithSuccess:NO path:destPath message:hint];
    }
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (!error) return;
    if (error.code == NSURLErrorCancelled) {
        [self finishWithSuccess:NO path:nil message:@"Загрузка отменена."];
        return;
    }
    [self finishWithSuccess:NO path:nil message:[NSString stringWithFormat:@"Ошибка сети (%ld): %@", (long)error.code, error.localizedDescription ?: @"timeout"]];
}

- (void)finishWithSuccess:(BOOL)success path:(nullable NSString *)path message:(NSString *)message {
    MintBoxCompleteBlock cb = self.completionBlock;
    self.isBusy = NO;
    self.downloadTask = nil;
    [self.session finishTasksAndInvalidate];
    self.session = nil;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (cb) cb(success, path, message);
    });
}

#pragma mark - Multi-Tier iOS 10-12 Installer (AppSync Unified)

- (BOOL)tryWorkspaceInstallURL:(NSURL *)targetURL options:(NSDictionary *)options errorOut:(NSString **)outErr {
    __block BOOL ok = NO;
    __block NSString *errText = nil;
    dispatch_block_t work = ^{
        @try {
            Class wsCls = NSClassFromString(@"LSApplicationWorkspace");
            if (!wsCls || ![wsCls respondsToSelector:@selector(defaultWorkspace)]) {
                errText = @"LSApplicationWorkspace unavailable";
                return;
            }
            id ws = ((id (*)(id, SEL))objc_msgSend)(wsCls, @selector(defaultWorkspace));
            SEL selErr = NSSelectorFromString(@"installApplication:withOptions:error:");
            SEL selBlock = NSSelectorFromString(@"installApplication:withOptions:error:usingBlock:");
            NSError *nsErr = nil;
            if ([ws respondsToSelector:selErr]) {
                ok = ((BOOL (*)(id, SEL, id, id, NSError **))objc_msgSend)(ws, selErr, targetURL, options, &nsErr);
            } else if ([ws respondsToSelector:selBlock]) {
                ok = ((BOOL (*)(id, SEL, id, id, NSError **, id))objc_msgSend)(ws, selBlock, targetURL, options, &nsErr, nil);
            }
            if (!ok) {
                errText = MintBoxFormatNSError(nsErr);
            }
        } @catch (NSException *e) {
            errText = [NSString stringWithFormat:@"exc:%@", e.reason];
        }
    };
    if ([NSThread isMainThread]) work();
    else dispatch_sync(dispatch_get_main_queue(), work);
    if (!ok && outErr && errText) *outErr = errText;
    return ok;
}

- (BOOL)installIPAAtPath:(NSString *)ipaPath
        extractedAppPath:(nullable NSString *)appPath
                bundleId:(NSString *)bundleId
            errorMessage:(NSString **)outError {
    NSMutableArray<NSString *> *errors = [NSMutableArray array];

    // Tier 1: /usr/bin/appinst (Karen's AppSync Unified CLI tool, if installed)
    if ([[NSFileManager defaultManager] isExecutableFileAtPath:@"/usr/bin/appinst"]) {
        @try {
            pid_t pid = 0;
            const char *cPath = [ipaPath fileSystemRepresentation];
            const char *argv[] = { "appinst", cPath, NULL };
            int spawnRC = posix_spawn(&pid, "/usr/bin/appinst", NULL, NULL, (char *const *)argv, environ);
            if (spawnRC == 0 && pid > 0) {
                int status = 0;
                waitpid(pid, &status, 0);
                if (WIFEXITED(status) && WEXITSTATUS(status) == 0) return YES;
                [errors addObject:[NSString stringWithFormat:@"appinst=%d", WEXITSTATUS(status)]];
            }
        } @catch (NSException *e) {}
    }

    // Tier 2: Extracted .app bundle with PackageType=User / Developer (most reliable on iOS 10.3.3!)
    if (appPath.length && [[NSFileManager defaultManager] fileExistsAtPath:appPath]) {
        NSURL *appURL = [NSURL fileURLWithPath:appPath];
        NSArray<NSString *> *pkgTypes = @[ @"User", @"Developer", @"Customer" ];
        for (NSString *pt in pkgTypes) {
            NSMutableDictionary *opts = [NSMutableDictionary dictionaryWithObject:pt forKey:@"PackageType"];
            if (bundleId.length) opts[@"CFBundleIdentifier"] = bundleId;
            NSString *e = nil;
            if ([self tryWorkspaceInstallURL:appURL options:opts errorOut:&e]) return YES;
            if (e) [errors addObject:[NSString stringWithFormat:@"app(%@):%@", pt, e]];
        }
    }

    // Tier 3: Direct .ipa URL with PackageType=Customer / User / Developer
    NSURL *ipaURL = [NSURL fileURLWithPath:ipaPath];
    for (NSString *pt in @[ @"Customer", @"User", @"Developer" ]) {
        NSMutableDictionary *opts = [NSMutableDictionary dictionaryWithObject:pt forKey:@"PackageType"];
        if (bundleId.length) opts[@"CFBundleIdentifier"] = bundleId;
        NSString *e = nil;
        if ([self tryWorkspaceInstallURL:ipaURL options:opts errorOut:&e]) return YES;
        if (e) [errors addObject:[NSString stringWithFormat:@"ipa(%@):%@", pt, e]];
    }

    if (outError) {
        *outError = errors.count ? errors.firstObject : @"Installer unavailable";
    }
    return NO;
}

+ (BOOL)launchBundleId:(NSString *)bundleId {
    if (!bundleId.length) return NO;
    @try {
        Class wsCls = NSClassFromString(@"LSApplicationWorkspace");
        if (wsCls && [wsCls respondsToSelector:@selector(defaultWorkspace)]) {
            id ws = ((id (*)(id, SEL))objc_msgSend)(wsCls, @selector(defaultWorkspace));
            SEL openSel = NSSelectorFromString(@"openApplicationWithBundleID:");
            if (ws && [ws respondsToSelector:openSel]) {
                return ((BOOL (*)(id, SEL, id))objc_msgSend)(ws, openSel, bundleId);
            }
        }
    } @catch (NSException *e) {}
    return NO;
}

@end
