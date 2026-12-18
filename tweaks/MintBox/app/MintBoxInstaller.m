#import "MintBoxInstaller.h"
#import "MintBoxCatalog.h"
#import "../CocxaceLog.h"
#import <CoreFoundation/CoreFoundation.h>
#import <objc/message.h>
#import <spawn.h>
#import <sys/stat.h>
#import <sys/wait.h>
#import <unistd.h>

extern char **environ;

static NSString *MintBoxDownloadsDir(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    // /var/mobile/Media/Downloads/MintBox is readable by installd (mobile) on iOS 10-12!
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
            NSInteger n = 0;
            CFNumberGetValue((CFNumberRef)raw, kCFNumberNSIntegerType, &n);
            clean = (n != 0);
        }
        CFRelease(raw);
    }
    return clean;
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
        self.progressBlock(0.0f, 0, 0, @"> ПОДКЛЮЧЕНИЕ К СЕРВЕРУ...");
    }

    NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration defaultSessionConfiguration];
    cfg.timeoutIntervalForRequest = 30.0;
    cfg.timeoutIntervalForResource = 600.0;
    self.session = [NSURLSession sessionWithConfiguration:cfg delegate:self delegateQueue:nil];

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    [req setValue:@"MintBox95/1.0 (iPhone; iOS 12)" forHTTPHeaderField:@"User-Agent"];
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
        ? [NSString stringWithFormat:@"> ЗАГРУЗКА: %.1f / %.1f MB (%@)", mbDone, mbTot, spdStr]
        : [NSString stringWithFormat:@"> ЗАГРУЗКА: %.1f MB (%@)", mbDone, spdStr];

    MintBoxProgressBlock pb = self.progressBlock;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (pb) pb(prog * 0.85f, totalBytesWritten, totalBytesExpectedToWrite, line);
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
        [self finishWithSuccess:NO path:nil message:[NSString stringWithFormat:@"Ошибка сохранения .ipa: %@", moveErr.localizedDescription ?: @"IO error"]];
        return;
    }
    chmod([destPath fileSystemRepresentation], 0644);

    if (!MintBoxFileLooksLikeZIP(destPath)) {
        [fm removeItemAtPath:destPath error:NULL];
        [self finishWithSuccess:NO path:nil message:@"Скачанный файл не является корректным .ipa архивом (ZIP)."];
        return;
    }

    MintBoxProgressBlock pb = self.progressBlock;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (pb) pb(0.90f, 0, 0, @"> УСТАНОВКА ЧЕРЕЗ APPSYNC UNIFIED...");
    });

    NSString *installErrMsg = nil;
    BOOL installed = [self installIPAAtPath:destPath bundleId:self.activeBundleId errorMessage:&installErrMsg];

    if (installed) {
        CocxaceLog(@"MintBox", @"info", @"install_ok", @"id=%@ path=%@", self.activeEntryId, destPath);
        if (MintBoxAutoCleanIPA()) {
            [fm removeItemAtPath:destPath error:NULL];
            destPath = nil;
        }
        [self finishWithSuccess:YES path:destPath message:@"УСТАНОВЛЕНО! Иконка приложения появилась на рабочем столе."];
    } else {
        CocxaceLog(@"MintBox", @"error", @"install_fail", @"id=%@ err=%@", self.activeEntryId, installErrMsg ?: @"unknown");
        BOOL hasAppSync = [MintBoxCatalog isAppSyncUnifiedInstalled];
        NSString *hint = hasAppSync
            ? [NSString stringWithFormat:@"Не удалось установить автоматически (%@). Файл .ipa сохранён — можно открыть через Filza / ReProvision.", installErrMsg ?: @"installd error"]
            : [NSString stringWithFormat:@"Требуется твик AppSync Unified! Установите AppSync Unified из Cydia/Sileo (https://cydia.akemi.ai/), иначе iOS блокирует установку .ipa. Детали: %@", installErrMsg ?: @"signature rejected"];
        [self finishWithSuccess:NO path:destPath message:hint];
    }
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (!error) return;
    if (error.code == NSURLErrorCancelled) {
        [self finishWithSuccess:NO path:nil message:@"Загрузка отменена."];
        return;
    }
    [self finishWithSuccess:NO path:nil message:[NSString stringWithFormat:@"Ошибка сети: %@", error.localizedDescription ?: @"timeout"]];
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

#pragma mark - Multi-Tier AppSync Unified Installer

- (BOOL)installIPAAtPath:(NSString *)ipaPath bundleId:(NSString *)bundleId errorMessage:(NSString **)outError {
    NSURL *fileURL = [NSURL fileURLWithPath:ipaPath];
    NSMutableArray<NSString *> *errors = [NSMutableArray array];

    // Tier 1: /usr/bin/appinst CLI (Karen's official AppSync Unified companion if present)
    if ([[NSFileManager defaultManager] isExecutableFileAtPath:@"/usr/bin/appinst"]) {
        @try {
            pid_t pid = 0;
            const char *cPath = [ipaPath fileSystemRepresentation];
            const char *argv[] = { "appinst", cPath, NULL };
            int spawnRC = posix_spawn(&pid, "/usr/bin/appinst", NULL, NULL, (char *const *)argv, environ);
            if (spawnRC == 0 && pid > 0) {
                int status = 0;
                waitpid(pid, &status, 0);
                if (WIFEXITED(status) && WEXITSTATUS(status) == 0) {
                    return YES;
                }
                [errors addObject:[NSString stringWithFormat:@"appinst exit=%d", WEXITSTATUS(status)]];
            }
        } @catch (NSException *e) {
            [errors addObject:[NSString stringWithFormat:@"appinst exc: %@", e.reason]];
        }
    }

    // Tier 2: LSApplicationWorkspace (ABI-safe ObjC API across iOS 10-12 with MobileInstallation entitlements)
    @try {
        Class wsCls = NSClassFromString(@"LSApplicationWorkspace");
        if (wsCls && [wsCls respondsToSelector:@selector(defaultWorkspace)]) {
            id ws = ((id (*)(id, SEL))objc_msgSend)(wsCls, @selector(defaultWorkspace));
            NSMutableDictionary *opts = [NSMutableDictionary dictionary];
            if (bundleId.length) opts[@"CFBundleIdentifier"] = bundleId;

            SEL selBlock = NSSelectorFromString(@"installApplication:withOptions:error:usingBlock:");
            SEL selSimple = NSSelectorFromString(@"installApplication:withOptions:error:");
            SEL selLegacy = NSSelectorFromString(@"installApplication:withOptions:");
            NSError *wsErr = nil;
            BOOL ok = NO;
            if (ws && [ws respondsToSelector:selBlock]) {
                ok = ((BOOL (*)(id, SEL, id, id, NSError **, id))objc_msgSend)(ws, selBlock, fileURL, opts, &wsErr, nil);
            } else if (ws && [ws respondsToSelector:selSimple]) {
                ok = ((BOOL (*)(id, SEL, id, id, NSError **))objc_msgSend)(ws, selSimple, fileURL, opts, &wsErr);
            } else if (ws && [ws respondsToSelector:selLegacy]) {
                ok = ((BOOL (*)(id, SEL, id, id))objc_msgSend)(ws, selLegacy, fileURL, opts);
            }
            if (ok) return YES;
            if (wsErr) [errors addObject:[NSString stringWithFormat:@"LS: %@", wsErr.localizedDescription]];
            else [errors addObject:@"LS: install rejected"];
        }
    } @catch (NSException *e) {
        [errors addObject:[NSString stringWithFormat:@"LS exc: %@", e.reason]];
    }

    if (outError) {
        *outError = errors.count ? [errors componentsJoinedByString:@" | "] : @"Installer unavailable";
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
    } @catch (NSException *e) {
    }
    return NO;
}

@end
