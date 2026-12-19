#import "MintBoxInstaller.h"
#import "MintBoxCatalog.h"
#import "MintBoxTLS.h"
#import "MintBoxZip.h"
#import "../CocxaceLog.h"
#import <CoreFoundation/CoreFoundation.h>
#import <UIKit/UIKit.h>
#import <fcntl.h>
#import <objc/message.h>
#import <pthread.h>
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

static NSString *MintBoxFormatSpeedAndETA(double bps, int64_t written, int64_t total, NSInteger streams) {
    double mbDone = (double)written / 1048576.0;
    double mbTot  = (double)total / 1048576.0;
    NSString *spd = (bps >= 1048576.0)
        ? [NSString stringWithFormat:@"%.1f МБ/с", bps / 1048576.0]
        : [NSString stringWithFormat:@"%.0f КБ/с", MAX(0.0, bps / 1024.0)];
    NSString *eta = @"";
    if (total > written && bps > 4096.0) {
        int secs = (int)ceil((double)(total - written) / bps);
        if (secs >= 60) eta = [NSString stringWithFormat:@" · ~%dм %02dс", secs / 60, secs % 60];
        else eta = [NSString stringWithFormat:@" · ~%dс", secs];
    }
    NSString *tag = (streams > 1) ? [NSString stringWithFormat:@"⚡ %ld пот. · ", (long)streams] : @"> ";
    if (total > 0) {
        return [NSString stringWithFormat:@"%@%.1f / %.1f МБ (%@)%@", tag, mbDone, mbTot, spd, eta];
    }
    return [NSString stringWithFormat:@"%@%.1f МБ (%@)", tag, mbDone, spd];
}

#pragma mark - Independent TCP Chunk Worker (True Multi-Socket Turbo Stream)

@class MBChunkWorker;

@protocol MBChunkWorkerDelegate <NSObject>
- (void)chunkWorker:(MBChunkWorker *)worker didReceiveBytes:(int64_t)byteCount;
- (void)chunkWorkerDidFinish:(MBChunkWorker *)worker;
- (void)chunkWorker:(MBChunkWorker *)worker didFailWithError:(NSString *)errMsg;
@end

@interface MBChunkWorker : NSObject <NSURLSessionDataDelegate>
@property (nonatomic, weak) id<MBChunkWorkerDelegate> delegate;
@property (nonatomic, strong) NSURL *targetURL;
@property (nonatomic, assign) int outFD;
@property (nonatomic, assign) int64_t startOffset;
@property (nonatomic, assign) int64_t endOffset;
@property (nonatomic, assign) int64_t receivedBytes;
@property (nonatomic, assign) NSInteger retries;
@property (nonatomic, assign) BOOL cancelled;
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, strong) NSURLSessionDataTask *task;
- (void)start;
- (void)cancel;
@end

@implementation MBChunkWorker

- (void)start {
    if (self.cancelled) return;
    int64_t curStart = self.startOffset + self.receivedBytes;
    if (curStart > self.endOffset) {
        [self.delegate chunkWorkerDidFinish:self];
        return;
    }

    // Separate ephemeral NSURLSession per worker => guaranteed dedicated TCP connection (no HTTP/2 single-socket bottleneck!)
    NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    cfg.timeoutIntervalForRequest = 25.0;
    cfg.timeoutIntervalForResource = 600.0;
    cfg.HTTPMaximumConnectionsPerHost = 1;
    cfg.URLCache = nil;
    cfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    cfg.networkServiceType = NSURLNetworkServiceTypeResponsiveData;
    cfg.allowsCellularAccess = YES;

    self.session = [NSURLSession sessionWithConfiguration:cfg delegate:self delegateQueue:nil];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:self.targetURL];
    req.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    [req setValue:@"MintBox95/1.9 (iPhone; iOS 10.3.3)" forHTTPHeaderField:@"User-Agent"];
    [req setValue:@"identity" forHTTPHeaderField:@"Accept-Encoding"];
    [req setValue:[NSString stringWithFormat:@"bytes=%lld-%lld", curStart, self.endOffset] forHTTPHeaderField:@"Range"];

    self.task = [self.session dataTaskWithRequest:req];
    self.task.priority = NSURLSessionTaskPriorityHigh;
    [self.task resume];
}

- (void)cancel {
    self.cancelled = YES;
    [self.task cancel];
    self.task = nil;
    [self.session invalidateAndCancel];
    self.session = nil;
}

- (void)URLSession:(NSURLSession *)session
didReceiveChallenge:(NSURLAuthenticationChallenge *)challenge
 completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition, NSURLCredential * _Nullable))completionHandler {
    [[MintBoxLegacyTLSDelegate shared] URLSession:session didReceiveChallenge:challenge completionHandler:completionHandler];
}

- (void)URLSession:(NSURLSession *)session
          dataTask:(NSURLSessionDataTask *)dataTask
didReceiveResponse:(NSURLResponse *)response
 completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler {
    if (self.cancelled) {
        completionHandler(NSURLSessionResponseCancel);
        return;
    }
    NSHTTPURLResponse *hr = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
    BOOL okStatus = (!hr) || (hr.statusCode == 206) || (hr.statusCode == 200 && (self.startOffset + self.receivedBytes) == 0);
    if (!okStatus) {
        completionHandler(NSURLSessionResponseCancel);
        [self retryOrFail:[NSString stringWithFormat:@"HTTP %ld", (long)hr.statusCode]];
        return;
    }
    completionHandler(NSURLSessionResponseAllow);
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)dataTask didReceiveData:(NSData *)data {
    if (self.cancelled || !data.length || self.outFD < 0) return;

    int64_t expectedMax = (self.endOffset - self.startOffset + 1) - self.receivedBytes;
    if (expectedMax <= 0) return;
    size_t toWrite = (size_t)MIN((int64_t)data.length, expectedMax);
    off_t writePos = (off_t)(self.startOffset + self.receivedBytes);

    const uint8_t *ptr = (const uint8_t *)data.bytes;
    size_t done = 0;
    while (done < toWrite) {
        ssize_t w = pwrite(self.outFD, ptr + done, toWrite - done, writePos + (off_t)done);
        if (w <= 0) {
            [self cancel];
            [self.delegate chunkWorker:self didFailWithError:@"Ошибка записи на диск (мало места?)"];
            return;
        }
        done += (size_t)w;
    }

    self.receivedBytes += (int64_t)toWrite;
    [self.delegate chunkWorker:self didReceiveBytes:(int64_t)toWrite];
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    [self.session finishTasksAndInvalidate];
    self.session = nil;
    self.task = nil;
    if (self.cancelled) return;

    int64_t expectedTotal = (self.endOffset - self.startOffset + 1);
    if (!error && self.receivedBytes >= expectedTotal) {
        [self.delegate chunkWorkerDidFinish:self];
        return;
    }
    NSString *reason = error ? (error.localizedDescription ?: @"network") : @"incomplete chunk";
    [self retryOrFail:reason];
}

- (void)retryOrFail:(NSString *)reason {
    if (self.cancelled) return;
    if (self.retries < 3) {
        self.retries++;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * self.retries * NSEC_PER_SEC)),
                       dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            [self start];
        });
    } else {
        [self.delegate chunkWorker:self didFailWithError:reason];
    }
}

@end

#pragma mark - MintBoxInstaller

@interface MintBoxInstaller () <NSURLSessionDownloadDelegate, MBChunkWorkerDelegate>
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, strong) NSURLSessionDownloadTask *downloadTask;
@property (nonatomic, strong) NSURLSession *probeSession;
@property (nonatomic, strong) NSURLSessionDataTask *probeTask;
@property (nonatomic, strong) NSMutableArray<MBChunkWorker *> *workers;
@property (nonatomic, copy) NSString *activeEntryId;
@property (nonatomic, copy) NSString *activeBundleId;
@property (nonatomic, strong) NSURL *resolvedURL;
@property (nonatomic, copy) NSString *destPath;
@property (nonatomic, copy) MintBoxProgressBlock progressBlock;
@property (nonatomic, copy) MintBoxCompleteBlock completionBlock;
@property (nonatomic, assign) BOOL isBusy;
@property (nonatomic, assign) BOOL cancelled;
@property (nonatomic, assign) BOOL turboFinished;
@property (nonatomic, assign) int outFD;
@property (nonatomic, assign) int64_t totalExpectedBytes;
@property (nonatomic, assign) int64_t totalReceivedBytes;
@property (nonatomic, assign) NSInteger activeStreamCount;
@property (nonatomic, assign) NSInteger completedWorkerCount;
@property (nonatomic, assign) NSTimeInterval lastTickTime;
@property (nonatomic, assign) int64_t lastWrittenBytes;
@property (nonatomic, assign) double smoothedSpeedBps;
@end

@implementation MintBoxInstaller {
    pthread_mutex_t _lock;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _outFD = -1;
        pthread_mutex_init(&_lock, NULL);
    }
    return self;
}

- (void)dealloc {
    [self cancelCurrentTask];
    pthread_mutex_destroy(&_lock);
}

- (NSString *)buildDestPathForEntryId:(NSString *)entryId {
    NSString *dir = MintBoxDownloadsDir();
    NSString *safeName = [[entryId componentsSeparatedByCharactersInSet:[[NSCharacterSet alphanumericCharacterSet] invertedSet]] componentsJoinedByString:@"_"];
    if (!safeName.length) safeName = @"app";
    return [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.ipa", safeName]];
}

- (void)downloadAndInstallURL:(NSString *)urlString
                      entryId:(NSString *)entryId
                     bundleId:(nullable NSString *)bundleId
                     progress:(MintBoxProgressBlock)progressBlock
                   completion:(MintBoxCompleteBlock)completionBlock {
    [self cancelCurrentTask];

    NSString *trimmed = [urlString stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSURL *url = [NSURL URLWithString:trimmed];
    if (!url || (![url.scheme isEqualToString:@"http"] && ![url.scheme isEqualToString:@"https"])) {
        if (completionBlock) completionBlock(NO, nil, @"Некорректная ссылка на .ipa");
        return;
    }

    self.isBusy = YES;
    self.cancelled = NO;
    self.turboFinished = NO;
    self.activeEntryId = entryId.length ? entryId : @"custom_app";
    self.activeBundleId = bundleId ?: @"";
    self.destPath = [self buildDestPathForEntryId:self.activeEntryId];
    self.progressBlock = progressBlock;
    self.completionBlock = completionBlock;
    self.totalExpectedBytes = 0;
    self.totalReceivedBytes = 0;
    self.activeStreamCount = 1;
    self.completedWorkerCount = 0;
    self.lastTickTime = [NSDate timeIntervalSinceReferenceDate];
    self.lastWrittenBytes = 0;
    self.smoothedSpeedBps = 0.0;

    if (self.progressBlock) {
        self.progressBlock(0.01f, 0, 0, @"> ⚡ Подключение (турбо-ускоритель)...");
    }

    CocxaceLog(@"MintBox", @"info", @"download_start", @"id=%@ url=%@", self.activeEntryId, trimmed);

    // Small native GitHub Pages ports (~50-95 KB): 1 instant direct stream with zero probe overhead!
    if ([url.host isEqualToString:@"abulhketus-collab.github.io"]) {
        [self startSingleStreamDownload:url];
        return;
    }

    // For archive.org & external IPAs: fast Range: bytes=0-0 probe to resolve CDN redirect + total size -> launch 4-6 parallel TCP streams!
    NSURLSessionConfiguration *pcfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    pcfg.timeoutIntervalForRequest = 14.0;
    pcfg.timeoutIntervalForResource = 20.0;
    pcfg.URLCache = nil;
    pcfg.networkServiceType = NSURLNetworkServiceTypeResponsiveData;

    self.probeSession = [NSURLSession sessionWithConfiguration:pcfg
                                                      delegate:[MintBoxLegacyTLSDelegate shared]
                                                 delegateQueue:nil];
    NSMutableURLRequest *preq = [NSMutableURLRequest requestWithURL:url];
    preq.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    [preq setValue:@"MintBox95/1.9 (iPhone; iOS 10.3.3)" forHTTPHeaderField:@"User-Agent"];
    [preq setValue:@"bytes=0-0" forHTTPHeaderField:@"Range"];
    [preq setValue:@"identity" forHTTPHeaderField:@"Accept-Encoding"];

    __weak typeof(self) weakSelf = self;
    self.probeTask = [self.probeSession dataTaskWithRequest:preq completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        MintBoxInstaller *s = weakSelf;
        if (!s || s.cancelled) return;
        [s.probeSession finishTasksAndInvalidate];
        s.probeSession = nil;
        s.probeTask = nil;

        NSHTTPURLResponse *hr = [resp isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)resp : nil;
        NSURL *finalURL = resp.URL ?: url;
        int64_t totalLen = 0;
        if (!err && hr && hr.statusCode == 206) {
            NSString *cr = hr.allHeaderFields[@"Content-Range"] ?: hr.allHeaderFields[@"content-range"];
            if ([cr isKindOfClass:[NSString class]]) {
                NSRange slash = [cr rangeOfString:@"/"];
                if (slash.location != NSNotFound) {
                    totalLen = [[cr substringFromIndex:slash.location + 1] longLongValue];
                }
            }
        }

        // Launch 4-6 true parallel TCP workers when server supports HTTP 206 and file >= 512 KB!
        if (totalLen >= 524288LL) {
            NSInteger streams = (totalLen >= 8LL * 1048576LL) ? 6 : 4;
            [s startTurboParallelDownload:finalURL totalBytes:totalLen streams:streams];
        } else {
            [s startSingleStreamDownload:finalURL];
        }
    }];
    self.probeTask.priority = NSURLSessionTaskPriorityHigh;
    [self.probeTask resume];
}

- (void)startTurboParallelDownload:(NSURL *)finalURL totalBytes:(int64_t)totalBytes streams:(NSInteger)streams {
    if (self.cancelled) return;

    [[NSFileManager defaultManager] removeItemAtPath:self.destPath error:NULL];
    int fd = open([self.destPath fileSystemRepresentation], O_RDWR | O_CREAT | O_TRUNC, 0644);
    if (fd < 0) {
        [self startSingleStreamDownload:finalURL];
        return;
    }
    if (ftruncate(fd, (off_t)totalBytes) != 0) {
        close(fd);
        [[NSFileManager defaultManager] removeItemAtPath:self.destPath error:NULL];
        [self finishWithSuccess:NO path:nil message:@"Недостаточно свободного места на диске для создания файла .ipa."];
        return;
    }

    self.resolvedURL = finalURL;
    pthread_mutex_lock(&_lock);
    self.outFD = fd;
    self.totalExpectedBytes = totalBytes;
    self.totalReceivedBytes = 0;
    self.activeStreamCount = streams;
    self.completedWorkerCount = 0;
    self.lastTickTime = [NSDate timeIntervalSinceReferenceDate];
    self.lastWrittenBytes = 0;
    self.smoothedSpeedBps = 0.0;
    self.workers = [NSMutableArray arrayWithCapacity:(NSUInteger)streams];
    pthread_mutex_unlock(&_lock);

    MintBoxProgressBlock pb = self.progressBlock;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (pb) pb(0.02f, 0, totalBytes, [NSString stringWithFormat:@"⚡ Запуск %ld параллельных потоков (%.1f МБ)...", (long)streams, (double)totalBytes / 1048576.0]);
    });

    int64_t chunkSize = totalBytes / streams;
    for (NSInteger i = 0; i < streams; i++) {
        int64_t st = i * chunkSize;
        int64_t en = (i == streams - 1) ? (totalBytes - 1) : ((i + 1) * chunkSize - 1);
        MBChunkWorker *w = [[MBChunkWorker alloc] init];
        w.delegate = self;
        w.targetURL = finalURL;
        w.outFD = fd;
        w.startOffset = st;
        w.endOffset = en;
        [self.workers addObject:w];
    }
    for (MBChunkWorker *w in self.workers) {
        [w start];
    }
}

- (void)startSingleStreamDownload:(NSURL *)url {
    if (self.cancelled) return;
    NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    cfg.timeoutIntervalForRequest = 30.0;
    cfg.timeoutIntervalForResource = 600.0;
    cfg.URLCache = nil;
    cfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    cfg.networkServiceType = NSURLNetworkServiceTypeResponsiveData;
    cfg.allowsCellularAccess = YES;

    self.activeStreamCount = 1;
    self.session = [NSURLSession sessionWithConfiguration:cfg delegate:self delegateQueue:nil];

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    [req setValue:@"MintBox95/1.9 (iPhone; iOS 10.3.3)" forHTTPHeaderField:@"User-Agent"];
    [req setValue:@"identity" forHTTPHeaderField:@"Accept-Encoding"];
    self.downloadTask = [self.session downloadTaskWithRequest:req];
    self.downloadTask.priority = NSURLSessionTaskPriorityHigh;
    [self.downloadTask resume];
}

- (void)closeOutputFD {
    pthread_mutex_lock(&_lock);
    if (self.outFD >= 0) {
        close(self.outFD);
        self.outFD = -1;
    }
    pthread_mutex_unlock(&_lock);
}

- (void)cancelCurrentTask {
    self.cancelled = YES;
    if (self.probeTask) {
        [self.probeTask cancel];
        self.probeTask = nil;
    }
    if (self.probeSession) {
        [self.probeSession invalidateAndCancel];
        self.probeSession = nil;
    }
    if (self.workers.count > 0) {
        for (MBChunkWorker *w in self.workers) [w cancel];
        [self.workers removeAllObjects];
    }
    [self closeOutputFD];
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

#pragma mark - MBChunkWorkerDelegate (Parallel Turbo Progress & Completion)

- (void)chunkWorker:(MBChunkWorker *)worker didReceiveBytes:(int64_t)byteCount {
    pthread_mutex_lock(&_lock);
    if (self.cancelled || self.turboFinished) {
        pthread_mutex_unlock(&_lock);
        return;
    }
    self.totalReceivedBytes += byteCount;
    int64_t done  = self.totalReceivedBytes;
    int64_t total = self.totalExpectedBytes;
    NSInteger streams = self.activeStreamCount;

    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    NSTimeInterval dt = now - self.lastTickTime;
    BOOL emit = NO;
    double speed = self.smoothedSpeedBps;
    if (dt >= 0.22 || done >= total) {
        if (dt > 0.05) {
            double inst = (double)(done - self.lastWrittenBytes) / dt;
            speed = (speed > 1.0) ? (0.62 * speed + 0.38 * inst) : inst;
            self.smoothedSpeedBps = speed;
            self.lastTickTime = now;
            self.lastWrittenBytes = done;
        }
        emit = YES;
    }
    pthread_mutex_unlock(&_lock);

    if (emit) {
        float prog = (total > 0) ? (float)MIN(1.0, MAX(0.0, (double)done / (double)total)) : 0.0f;
        NSString *line = MintBoxFormatSpeedAndETA(speed, done, total, streams);
        MintBoxProgressBlock pb = self.progressBlock;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (pb) pb(prog * 0.78f, done, total, line);
        });
    }
}

- (void)chunkWorkerDidFinish:(MBChunkWorker *)worker {
    BOOL allDone = NO;
    pthread_mutex_lock(&_lock);
    if (!self.cancelled && !self.turboFinished) {
        self.completedWorkerCount++;
        if (self.completedWorkerCount >= (NSInteger)self.workers.count) {
            self.turboFinished = YES;
            allDone = YES;
        }
    }
    pthread_mutex_unlock(&_lock);

    if (allDone) {
        [self closeOutputFD];
        chmod([self.destPath fileSystemRepresentation], 0644);
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            [self verifyAndInstallDownloadedIPA:self.destPath];
        });
    }
}

- (void)chunkWorker:(MBChunkWorker *)worker didFailWithError:(NSString *)errMsg {
    BOOL shouldHandle = NO;
    pthread_mutex_lock(&_lock);
    if (!self.cancelled && !self.turboFinished) {
        self.turboFinished = YES;
        shouldHandle = YES;
    }
    pthread_mutex_unlock(&_lock);

    if (shouldHandle) {
        for (MBChunkWorker *w in self.workers) [w cancel];
        [self.workers removeAllObjects];
        [self closeOutputFD];
        [[NSFileManager defaultManager] removeItemAtPath:self.destPath error:NULL];
        // Graceful auto-fallback to high-priority single stream if server throttled parallel sockets (e.g. HTTP 429/503)
        if (self.resolvedURL && [errMsg rangeOfString:@"диск"].location == NSNotFound) {
            MintBoxProgressBlock pb = self.progressBlock;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (pb) pb(0.02f, 0, 0, @"> Переключение на прямой поток...");
            });
            [self startSingleStreamDownload:self.resolvedURL];
            return;
        }
        [self finishWithSuccess:NO path:nil message:[NSString stringWithFormat:@"Ошибка сети (турбо): %@", errMsg ?: @"timeout"]];
    }
}

#pragma mark - Single-Stream Fallback Delegate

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
    if (dt >= 0.22) {
        double inst = (double)(totalBytesWritten - self.lastWrittenBytes) / dt;
        self.smoothedSpeedBps = (self.smoothedSpeedBps > 1.0) ? (0.65 * self.smoothedSpeedBps + 0.35 * inst) : inst;
        self.lastTickTime = now;
        self.lastWrittenBytes = totalBytesWritten;
    }

    float prog = (totalBytesExpectedToWrite > 0)
        ? (float)MIN(1.0, MAX(0.0, (double)totalBytesWritten / (double)totalBytesExpectedToWrite))
        : 0.0f;
    NSString *line = MintBoxFormatSpeedAndETA(self.smoothedSpeedBps, totalBytesWritten, totalBytesExpectedToWrite, 1);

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

    NSFileManager *fm = [NSFileManager defaultManager];
    [fm removeItemAtPath:self.destPath error:NULL];
    NSError *moveErr = nil;
    if (![fm moveItemAtURL:location toURL:[NSURL fileURLWithPath:self.destPath] error:&moveErr]) {
        [self finishWithSuccess:NO path:nil message:[NSString stringWithFormat:@"Ошибка сохранения .ipa: %@", moveErr.localizedDescription ?: @"IO"]];
        return;
    }
    chmod([self.destPath fileSystemRepresentation], 0644);
    [self verifyAndInstallDownloadedIPA:self.destPath];
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (!error) return;
    if (error.code == NSURLErrorCancelled) {
        if (!self.cancelled) [self finishWithSuccess:NO path:nil message:@"Загрузка отменена."];
        return;
    }
    [self finishWithSuccess:NO path:nil message:[NSString stringWithFormat:@"Ошибка сети (%ld): %@", (long)error.code, error.localizedDescription ?: @"timeout"]];
}

#pragma mark - Post-Download Verification & Fast Install

- (void)verifyAndInstallDownloadedIPA:(NSString *)destPath {
    if (self.cancelled) return;
    NSFileManager *fm = [NSFileManager defaultManager];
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

- (void)finishWithSuccess:(BOOL)success path:(nullable NSString *)path message:(NSString *)message {
    MintBoxCompleteBlock cb = self.completionBlock;
    self.isBusy = NO;
    self.downloadTask = nil;
    [self closeOutputFD];
    if (self.workers.count > 0) {
        for (MBChunkWorker *w in self.workers) [w cancel];
        [self.workers removeAllObjects];
    }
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

    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *tmpDir = @"/tmp/mintbox_inst";
    [fm createDirectoryAtPath:tmpDir withIntermediateDirectories:YES attributes:nil error:NULL];
    chmod([tmpDir fileSystemRepresentation], 0777);
    NSString *tmpIPA = [tmpDir stringByAppendingPathComponent:[NSString stringWithFormat:@"mb_app_%u.ipa", arc4random()]];
    [fm removeItemAtPath:tmpIPA error:NULL];
    BOOL staged = (link([ipaPath fileSystemRepresentation], [tmpIPA fileSystemRepresentation]) == 0)
               || [fm copyItemAtPath:ipaPath toPath:tmpIPA error:NULL];
    if (staged) {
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
