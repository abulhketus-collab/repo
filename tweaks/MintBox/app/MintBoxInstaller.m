#import "MintBoxInstaller.h"
#import "MintBoxCatalog.h"
#import "MintBoxTLS.h"
#import "MintBoxZip.h"
#import "../CocxaceLog.h"
#import <CoreFoundation/CoreFoundation.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <spawn.h>
#import <sys/stat.h>
#import <sys/wait.h>
#import <unistd.h>

extern char **environ;

static NSString * const kMintBoxInstHelperPath = @"/Applications/MintBox.app/MintBoxInst";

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

static int MintBoxRunHelperCapture(NSArray<NSString *> *args, NSString **outStdout) {
    if (![[NSFileManager defaultManager] isExecutableFileAtPath:kMintBoxInstHelperPath]) return -1;

    int pipefd[2] = { -1, -1 };
    if (pipe(pipefd) != 0) return -1;

    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_addclose(&actions, pipefd[0]);
    posix_spawn_file_actions_adddup2(&actions, pipefd[1], STDOUT_FILENO);
    posix_spawn_file_actions_adddup2(&actions, pipefd[1], STDERR_FILENO);
    posix_spawn_file_actions_addclose(&actions, pipefd[1]);

    NSUInteger argc = args.count + 1;
    char **argv = (char **)calloc(argc + 1, sizeof(char *));
    argv[0] = (char *)"MintBoxInst";
    for (NSUInteger i = 0; i < args.count; i++) {
        argv[i + 1] = (char *)[args[i] fileSystemRepresentation];
    }
    argv[argc] = NULL;

    pid_t pid = 0;
    int spawnRC = posix_spawn(&pid, [kMintBoxInstHelperPath fileSystemRepresentation], &actions, NULL, argv, environ);
    posix_spawn_file_actions_destroy(&actions);
    free(argv);
    close(pipefd[1]);

    if (spawnRC != 0 || pid <= 0) {
        close(pipefd[0]);
        return -1;
    }

    NSMutableData *buf = [NSMutableData data];
    char chunk[512];
    ssize_t n = 0;
    while ((n = read(pipefd[0], chunk, sizeof(chunk))) > 0) {
        [buf appendBytes:chunk length:(NSUInteger)n];
    }
    close(pipefd[0]);

    int status = 0;
    waitpid(pid, &status, 0);

    if (outStdout) {
        NSString *s = [[NSString alloc] initWithData:buf encoding:NSUTF8StringEncoding];
        *outStdout = [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
    }
    if (WIFEXITED(status)) return WEXITSTATUS(status);
    return -1;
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
    [req setValue:@"MintBox95/1.2 (iPhone; iOS 10.3.3)" forHTTPHeaderField:@"User-Agent"];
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
        if (pb) pb(prog * 0.78f, totalBytesWritten, totalBytesExpectedToWrite, line);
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

    if (!MBZipLooksLikeArchive(destPath)) {
        [fm removeItemAtPath:destPath error:NULL];
        [self finishWithSuccess:NO path:nil message:@"Скачанный файл повреждён (не .ipa архив)."];
        return;
    }

    MintBoxProgressBlock pb = self.progressBlock;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (pb) pb(0.84f, 0, 0, @"> Проверка Info.plist и версии iOS...");
    });

    NSDictionary *info = MBZipReadIPAInfoPlist(destPath);
    NSString *parsedBid = ([info[@"CFBundleIdentifier"] isKindOfClass:[NSString class]]) ? info[@"CFBundleIdentifier"] : nil;
    NSString *parsedMinOS = ([info[@"MinimumOSVersion"] isKindOfClass:[NSString class]]) ? info[@"MinimumOSVersion"] : nil;
    NSString *effectiveBid = parsedBid.length ? parsedBid : self.activeBundleId;

    if (parsedMinOS.length && ![MintBoxCatalog isMinOSCompatibleWithDevice:parsedMinOS]) {
        NSString *cur = [[UIDevice currentDevice] systemVersion] ?: @"10.3.3";
        [self finishWithSuccess:NO path:destPath message:[NSString stringWithFormat:@"Это приложение требует iOS %@+, а у вас iOS %@. Файл .ipa сохранён.", parsedMinOS, cur]];
        return;
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        if (pb) pb(0.91f, 0, 0, @"> Установка приложения (AppSync / Direct JB)...");
    });

    NSString *installMode = nil;
    NSString *installErrMsg = nil;
    BOOL installed = [self installIPAAtPath:destPath bundleId:effectiveBid modeOut:&installMode errorMessage:&installErrMsg];

    if (installed) {
        CocxaceLog(@"MintBox", @"info", @"install_ok", @"id=%@ bid=%@ mode=%@", self.activeEntryId, effectiveBid ?: @"", installMode ?: @"");
        if (MintBoxAutoCleanIPA()) {
            [fm removeItemAtPath:destPath error:NULL];
            destPath = nil;
        }
        NSString *okMsg = [installMode isEqualToString:@"DIRECT"]
            ? @"Установлено! Иконка появилась на рабочем столе (Direct JB — удалить можно кнопкой «Удалить» в MintBox)."
            : @"Установлено через AppSync Unified! Иконка появилась на рабочем столе.";
        [self finishWithSuccess:YES path:destPath message:okMsg];
    } else {
        CocxaceLog(@"MintBox", @"error", @"install_fail", @"id=%@ err=%@", self.activeEntryId, installErrMsg ?: @"unknown");
        BOOL hasAppSync = [MintBoxCatalog isAppSyncUnifiedInstalled];
        NSString *hint = hasAppSync
            ? [NSString stringWithFormat:@"Ошибка установки (%@). Файл .ipa сохранён — можно открыть в Filza.", installErrMsg ?: @"installd"]
            : [NSString stringWithFormat:@"Установите AppSync Unified из cydia.akemi.ai или перезапустите MintBox после обновления. Детали: %@", installErrMsg ?: @"signature"];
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

#pragma mark - Multi-Tier iOS 10-12 Installer (MintBoxInst Root Helper + AppSync + Direct JB)

- (BOOL)installIPAAtPath:(NSString *)ipaPath
                bundleId:(NSString *)bundleId
                 modeOut:(NSString **)outMode
            errorMessage:(NSString **)outError {
    NSMutableArray<NSString *> *errors = [NSMutableArray array];

    // Tier 1: Built-in setuid-root MintBoxInst helper
    // Runs: (1) exact Karen appinst LSApplicationWorkspace, (2) installd refresh if AppSync exists,
    //       (3) automatic Direct Jailbreak fallback into /Applications/<App>.app + uicache!
    NSString *helperOut = nil;
    int rc = MintBoxRunHelperCapture(@[ @"install", ipaPath, bundleId ?: @"" ], &helperOut);
    if (rc == 0 && [helperOut rangeOfString:@"OK:"].location != NSNotFound) {
        if (outMode) {
            if ([helperOut rangeOfString:@"OK:DIRECT"].location != NSNotFound) *outMode = @"DIRECT";
            else *outMode = @"APPSYNC";
        }
        return YES;
    }
    if (helperOut.length) [errors addObject:helperOut];

    // Tier 2: /usr/bin/appinst (Karen's AppSync Unified CLI tool, if installed)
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
                    if (outMode) *outMode = @"APPSYNC";
                    return YES;
                }
                [errors addObject:[NSString stringWithFormat:@"appinst=%d", WEXITSTATUS(status)]];
            }
        } @catch (NSException *e) {}
    }

    // Tier 3: In-process Karen appinst protocol via LSApplicationWorkspace (with InstallForLaunchServices entitlement)
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *tmpDir = @"/tmp/mintbox_inst";
    [fm createDirectoryAtPath:tmpDir withIntermediateDirectories:YES attributes:nil error:NULL];
    chmod([tmpDir fileSystemRepresentation], 0777);
    NSString *tmpIPA = [tmpDir stringByAppendingPathComponent:[NSString stringWithFormat:@"mb_app_%u.ipa", arc4random()]];
    [fm removeItemAtPath:tmpIPA error:NULL];
    if ([fm copyItemAtPath:ipaPath toPath:tmpIPA error:NULL]) {
        chmod([tmpIPA fileSystemRepresentation], 0666);
        __block BOOL ok = NO;
        __block NSString *lsErr = nil;
        dispatch_block_t work = ^{
            @try {
                Class wsCls = NSClassFromString(@"LSApplicationWorkspace");
                if (wsCls && [wsCls respondsToSelector:@selector(defaultWorkspace)]) {
                    id ws = ((id (*)(id, SEL))objc_msgSend)(wsCls, @selector(defaultWorkspace));
                    NSDictionary *opts = bundleId.length ? @{ @"CFBundleIdentifier": bundleId } : @{ @"PackageType": @"User" };
                    SEL selErr = NSSelectorFromString(@"installApplication:withOptions:error:");
                    NSError *nsErr = nil;
                    if ([ws respondsToSelector:selErr]) {
                        ok = ((BOOL (*)(id, SEL, id, id, NSError **))objc_msgSend)(ws, selErr, [NSURL fileURLWithPath:tmpIPA], opts, &nsErr);
                    }
                    if (!ok) lsErr = MintBoxFormatNSError(nsErr);
                }
            } @catch (NSException *e) {
                lsErr = [NSString stringWithFormat:@"exc:%@", e.reason];
            }
        };
        if ([NSThread isMainThread]) work();
        else dispatch_sync(dispatch_get_main_queue(), work);
        [fm removeItemAtPath:tmpIPA error:NULL];
        if (ok) {
            if (outMode) *outMode = @"APPSYNC";
            return YES;
        }
        if (lsErr.length) [errors addObject:lsErr];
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

+ (void)uninstallBundleId:(NSString *)bundleId completion:(MintBoxUninstallBlock)completion {
    if (!bundleId.length) {
        if (completion) completion(NO, @"Неизвестный Bundle ID");
        return;
    }
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSString *out = nil;
        int rc = MintBoxRunHelperCapture(@[ @"uninstall", bundleId ], &out);
        BOOL ok = (rc == 0 && [out rangeOfString:@"OK:"].location != NSNotFound);
        if (!ok) {
            // Fallback in-process uninstall for User apps
            __block BOOL wsOK = NO;
            dispatch_sync(dispatch_get_main_queue(), ^{
                @try {
                    Class wsCls = NSClassFromString(@"LSApplicationWorkspace");
                    if (wsCls && [wsCls respondsToSelector:@selector(defaultWorkspace)]) {
                        id ws = ((id (*)(id, SEL))objc_msgSend)(wsCls, @selector(defaultWorkspace));
                        SEL sel = NSSelectorFromString(@"uninstallApplication:withOptions:");
                        if (ws && [ws respondsToSelector:sel]) {
                            wsOK = ((BOOL (*)(id, SEL, id, id))objc_msgSend)(ws, sel, bundleId, nil);
                        }
                    }
                } @catch (NSException *e) {}
            });
            ok = wsOK;
        }
        NSString *msg = ok ? @"Приложение удалено с устройства." : [NSString stringWithFormat:@"Не удалось удалить (%@).", out.length ? out : @"err"];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(ok, msg);
        });
    });
}

@end
