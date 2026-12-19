#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <dirent.h>
#import <fcntl.h>
#import <objc/message.h>
#import <signal.h>
#import <spawn.h>
#import <sys/stat.h>
#import <sys/wait.h>
#import <unistd.h>
#import "../app/MintBoxZip.h"

extern char **environ;

static NSInteger MBVerWeight(NSString *ver) {
    if (!ver.length) return 0;
    NSArray<NSString *> *parts = [ver componentsSeparatedByString:@"."];
    NSInteger maj = (parts.count > 0) ? [parts[0] integerValue] : 0;
    NSInteger min = (parts.count > 1) ? [parts[1] integerValue] : 0;
    NSInteger pat = (parts.count > 2) ? [parts[2] integerValue] : 0;
    return maj * 10000 + min * 100 + pat;
}

static NSString *MBSystemVersion(void) {
    NSDictionary *sv = [NSDictionary dictionaryWithContentsOfFile:@"/System/Library/CoreServices/SystemVersion.plist"];
    NSString *v = sv[@"ProductVersion"];
    return ([v isKindOfClass:[NSString class]] && v.length) ? v : @"10.3.3";
}

static NSString *MBFormatErr(NSError *err) {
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

static int MBRunCmdWait(const char *path, char *const argv[], BOOL dropToMobile) {
    if (access(path, X_OK) != 0) return -1;
    pid_t pid = fork();
    if (pid < 0) return -1;
    if (pid == 0) {
        if (dropToMobile && geteuid() == 0) {
            setgid(501);
            setuid(501);
            setenv("HOME", "/var/mobile", 1);
            setenv("USER", "mobile", 1);
        }
        int devnull = open("/dev/null", O_WRONLY);
        if (devnull >= 0) {
            dup2(devnull, STDOUT_FILENO);
            dup2(devnull, STDERR_FILENO);
            close(devnull);
        }
        execve(path, argv, environ);
        _exit(127);
    }
    int status = 0;
    if (waitpid(pid, &status, 0) < 0) return -1;
    if (WIFEXITED(status)) return WEXITSTATUS(status);
    return -1;
}

static void MBFixPermissionsRecursive(const char *rootPath) {
    struct stat st;
    if (lstat(rootPath, &st) != 0) return;
    lchown(rootPath, 0, 0);
    if (S_ISLNK(st.st_mode)) return;
    if (S_ISDIR(st.st_mode)) {
        chmod(rootPath, 0755);
        DIR *d = opendir(rootPath);
        if (!d) return;
        struct dirent *ent = NULL;
        while ((ent = readdir(d)) != NULL) {
            if (strcmp(ent->d_name, ".") == 0 || strcmp(ent->d_name, "..") == 0) continue;
            char child[PATH_MAX];
            snprintf(child, sizeof(child), "%s/%s", rootPath, ent->d_name);
            MBFixPermissionsRecursive(child);
        }
        closedir(d);
    } else if (S_ISREG(st.st_mode)) {
        if (MBIsMachOBinaryFile(rootPath)) {
            chmod(rootPath, 0755);
        } else {
            chmod(rootPath, (st.st_mode & 0111) ? 0755 : 0644);
        }
    }
}

static void MBRunUICacheForApp(NSString *destAppPath, BOOL isUninstall) {
    // Try LaunchServices direct registration/unregistration first
    @try {
        Class wsCls = NSClassFromString(@"LSApplicationWorkspace");
        if (wsCls && [wsCls respondsToSelector:@selector(defaultWorkspace)]) {
            id ws = ((id (*)(id, SEL))objc_msgSend)(wsCls, @selector(defaultWorkspace));
            if (ws && destAppPath.length) {
                NSURL *u = [NSURL fileURLWithPath:destAppPath];
                SEL sel = isUninstall ? NSSelectorFromString(@"unregisterApplication:") : NSSelectorFromString(@"registerApplication:");
                if ([ws respondsToSelector:sel]) {
                    ((BOOL (*)(id, SEL, id))objc_msgSend)(ws, sel, u);
                }
            }
        }
    } @catch (NSException *e) {}

    // Modern uikittools-ng supports instant targeted -p / -u
    if (access("/usr/bin/uicache", X_OK) == 0) {
        if (destAppPath.length) {
            const char *flag = isUninstall ? "-u" : "-p";
            char *argvP[] = { (char *)"uicache", (char *)flag, (char *)[destAppPath fileSystemRepresentation], NULL };
            int rc = MBRunCmdWait("/usr/bin/uicache", argvP, NO);
            if (rc == 0) return;
        }
        // Classic Saurik iOS 10 uikittools requires running as mobile (uid 501) with no arguments
        char *argvLegacy[] = { (char *)"uicache", NULL };
        int rc2 = MBRunCmdWait("/usr/bin/uicache", argvLegacy, YES);
        if (rc2 != 0) {
            char *argvAll[] = { (char *)"uicache", (char *)"-a", NULL };
            MBRunCmdWait("/usr/bin/uicache", argvAll, NO);
        }
    }
}

static BOOL MBTryLSInstallIPA(NSString *ipaPath, NSString *bundleId, NSString **outErr) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *tmpDir = @"/tmp/mintbox_inst";
    [fm createDirectoryAtPath:tmpDir withIntermediateDirectories:YES attributes:nil error:NULL];
    chmod([tmpDir fileSystemRepresentation], 0777);
    if (geteuid() == 0) chown([tmpDir fileSystemRepresentation], 501, 501);

    NSString *tmpIPA = [tmpDir stringByAppendingPathComponent:[NSString stringWithFormat:@"mb_%d_%u.ipa", getpid(), arc4random()]];
    [fm removeItemAtPath:tmpIPA error:NULL];
    // Zero-copy hardlink first (instant 0ms & 0 extra disk space even for 500MB games); fallback to copy if cross-FS
    BOOL staged = (link([ipaPath fileSystemRepresentation], [tmpIPA fileSystemRepresentation]) == 0)
               || [fm copyItemAtPath:ipaPath toPath:tmpIPA error:NULL];
    if (!staged) {
        if (outErr) *outErr = @"Failed to stage temp IPA";
        return NO;
    }
    chmod([tmpIPA fileSystemRepresentation], 0666);
    if (geteuid() == 0) chown([tmpIPA fileSystemRepresentation], 501, 501);

    BOOL ok = NO;
    NSError *nsErr = nil;
    @try {
        Class wsCls = NSClassFromString(@"LSApplicationWorkspace");
        if (wsCls && [wsCls respondsToSelector:@selector(defaultWorkspace)]) {
            id ws = ((id (*)(id, SEL))objc_msgSend)(wsCls, @selector(defaultWorkspace));
            // Exact Karen appinst.m protocol: options = @{ @"CFBundleIdentifier": bundleId }
            NSDictionary *opts = bundleId.length
                ? @{ @"CFBundleIdentifier": bundleId }
                : @{ @"PackageType": @"User" };
            SEL selErr = NSSelectorFromString(@"installApplication:withOptions:error:");
            SEL selBlock = NSSelectorFromString(@"installApplication:withOptions:error:usingBlock:");
            NSURL *url = [NSURL fileURLWithPath:tmpIPA];
            if ([ws respondsToSelector:selErr]) {
                ok = ((BOOL (*)(id, SEL, id, id, NSError **))objc_msgSend)(ws, selErr, url, opts, &nsErr);
            } else if ([ws respondsToSelector:selBlock]) {
                ok = ((BOOL (*)(id, SEL, id, id, NSError **, id))objc_msgSend)(ws, selBlock, url, opts, &nsErr, nil);
            }
        }
    } @catch (NSException *e) {
        if (outErr) *outErr = [NSString stringWithFormat:@"exc:%@", e.reason];
    }

    [fm removeItemAtPath:tmpIPA error:NULL];
    if (!ok && outErr && !*outErr) *outErr = MBFormatErr(nsErr);
    return ok;
}

static NSString *MBFindExistingDirectAppForBundleId(NSString *bundleId) {
    if (!bundleId.length) return nil;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray<NSString *> *items = [fm contentsOfDirectoryAtPath:@"/Applications" error:NULL];
    for (NSString *item in items) {
        if (![item hasSuffix:@".app"]) continue;
        NSString *full = [@"/Applications" stringByAppendingPathComponent:item];
        NSString *marker = [full stringByAppendingPathComponent:@".mintbox_installed"];
        if ([fm fileExistsAtPath:marker]) {
            NSString *val = [[NSString stringWithContentsOfFile:marker encoding:NSUTF8StringEncoding error:NULL]
                             stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if ([val isEqualToString:bundleId]) return full;
        }
    }
    return nil;
}

static int MBDoInstall(NSString *ipaPath, NSString *fallbackBid) {
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:ipaPath] || !MBZipLooksLikeArchive(ipaPath)) {
        printf("ERR:INVALID_IPA\n");
        return 1;
    }

    NSDictionary *info = MBZipReadIPAInfoPlist(ipaPath);
    NSString *bid = ([info[@"CFBundleIdentifier"] isKindOfClass:[NSString class]] && [info[@"CFBundleIdentifier"] length])
        ? info[@"CFBundleIdentifier"] : fallbackBid;
    NSString *minOS = ([info[@"MinimumOSVersion"] isKindOfClass:[NSString class]]) ? info[@"MinimumOSVersion"] : nil;
    NSString *curOS = MBSystemVersion();

    if (minOS.length && MBVerWeight(minOS) > MBVerWeight(curOS)) {
        printf("ERR:MINOS:%s:%s\n", [minOS UTF8String], [curOS UTF8String]);
        return 2;
    }

    // Apps requiring unsandboxed /Applications placement (e.g. BootMode 95 for root recovery helper access)
    BOOL needsUnsandboxed = [info[@"MintBoxUnsandboxed"] respondsToSelector:@selector(boolValue)]
                         && [info[@"MintBoxUnsandboxed"] boolValue];

    NSString *lsErr = nil;
    if (!(needsUnsandboxed && geteuid() == 0)) {
        // Tier 1: Standard AppSync Unified via LSApplicationWorkspace (exact Karen appinst protocol)
        if (MBTryLSInstallIPA(ipaPath, bid, &lsErr)) {
            printf("OK:APPSYNC:%s\n", [(bid ?: @"") UTF8String]);
            return 0;
        }

        // Tier 2: If AppSync Unified dylib exists on disk and we have root, refresh installd once and retry
        BOOL hasAppSyncDylib = [fm fileExistsAtPath:@"/Library/MobileSubstrate/DynamicLibraries/AppSyncUnified-installd.dylib"] ||
                               [fm fileExistsAtPath:@"/usr/lib/TweakInject/AppSyncUnified-installd.dylib"];
        if (hasAppSyncDylib && geteuid() == 0) {
            if (access("/usr/bin/asu_inject", X_OK) == 0) {
                char *argvAsu[] = { (char *)"asu_inject", NULL };
                MBRunCmdWait("/usr/bin/asu_inject", argvAsu, NO);
            } else if (access("/usr/bin/killall", X_OK) == 0) {
                char *argvKill[] = { (char *)"killall", (char *)"-9", (char *)"installd", NULL };
                MBRunCmdWait("/usr/bin/killall", argvKill, NO);
            }
            sleep(1);
            NSString *lsErr2 = nil;
            if (MBTryLSInstallIPA(ipaPath, bid, &lsErr2)) {
                printf("OK:APPSYNC_REFRESH:%s\n", [(bid ?: @"") UTF8String]);
                return 0;
            }
            if (lsErr2.length) lsErr = lsErr2;
        }
    }

    // Tier 3: Direct Jailbreak Install Fallback into /Applications/<App>.app + uicache
    // Works on jailbroken iOS 10-12 even when AppSync Unified is missing or installd returns 0xe800801c!
    if (geteuid() == 0) {
        NSString *stageDir = [NSString stringWithFormat:@"/tmp/mintbox_stage_%d_%u", getpid(), arc4random()];
        NSString *extBid = nil;
        NSString *extMinOS = nil;
        NSString *extExe = nil;
        NSString *extractedApp = MBZipExtractAppFromIPA(ipaPath, stageDir, &extBid, &extMinOS, &extExe);
        if (extractedApp.length && [fm fileExistsAtPath:extractedApp]) {
            NSString *finalBid = extBid.length ? extBid : (bid.length ? bid : @"com.cocxace.mintbox.app");
            NSString *appFolderName = [extractedApp lastPathComponent];

            // Remove previous MintBox direct install of the same bundleId
            NSString *prevPath = MBFindExistingDirectAppForBundleId(finalBid);
            if (prevPath.length) {
                [fm removeItemAtPath:prevPath error:NULL];
            }

            // Protect system Apple apps from ever being overwritten
            NSString *destPath = [@"/Applications" stringByAppendingPathComponent:appFolderName];
            if ([fm fileExistsAtPath:destPath]) {
                NSString *marker = [destPath stringByAppendingPathComponent:@".mintbox_installed"];
                NSDictionary *existInfo = [NSDictionary dictionaryWithContentsOfFile:[destPath stringByAppendingPathComponent:@"Info.plist"]];
                NSString *existBid = existInfo[@"CFBundleIdentifier"];
                if (![fm fileExistsAtPath:marker] && ![existBid isEqualToString:finalBid]) {
                    NSString *safeBid = [[finalBid componentsSeparatedByCharactersInSet:[[NSCharacterSet alphanumericCharacterSet] invertedSet]] componentsJoinedByString:@"_"];
                    destPath = [NSString stringWithFormat:@"/Applications/MB_%@.app", safeBid];
                }
                [fm removeItemAtPath:destPath error:NULL];
            }

            NSError *mvErr = nil;
            if ([fm moveItemAtPath:extractedApp toPath:destPath error:&mvErr]) {
                // Tag as MintBox-managed so user can uninstall cleanly from MintBox
                NSString *markerPath = [destPath stringByAppendingPathComponent:@".mintbox_installed"];
                [[finalBid stringByAppendingString:@"\n"] writeToFile:markerPath atomically:YES encoding:NSUTF8StringEncoding error:NULL];

                // Fix ownership & executable permissions recursively (symlink-safe)
                MBFixPermissionsRecursive([destPath fileSystemRepresentation]);

                // If main binary lacks LC_CODE_SIGNATURE and ldid is present, apply ad-hoc signature
                if (extExe.length) {
                    NSString *exeFull = [destPath stringByAppendingPathComponent:extExe];
                    chmod([exeFull fileSystemRepresentation], 0755);
                    if (!MBMachOHasCodeSignature(exeFull) && access("/usr/bin/ldid", X_OK) == 0) {
                        char *argvLdid[] = { (char *)"ldid", (char *)"-S", (char *)[exeFull fileSystemRepresentation], NULL };
                        MBRunCmdWait("/usr/bin/ldid", argvLdid, NO);
                        chmod([exeFull fileSystemRepresentation], 0755);
                    }
                }

                [fm removeItemAtPath:stageDir error:NULL];
                MBRunUICacheForApp(destPath, NO);
                printf("OK:DIRECT:%s:%s\n", [destPath UTF8String], [finalBid UTF8String]);
                return 0;
            }
            [fm removeItemAtPath:stageDir error:NULL];
            printf("ERR:DIRECT_MOVE:%s\n", [(mvErr.localizedDescription ?: @"IO") UTF8String]);
            return 1;
        }
        [fm removeItemAtPath:stageDir error:NULL];
    }

    printf("ERR:%s\n", [(lsErr ?: @"install_failed") UTF8String]);
    return 1;
}

static int MBDoUninstall(NSString *bundleId) {
    if (!bundleId.length) {
        printf("ERR:NO_BUNDLE_ID\n");
        return 1;
    }
    NSFileManager *fm = [NSFileManager defaultManager];

    // Check MintBox Direct Install first
    NSString *directPath = MBFindExistingDirectAppForBundleId(bundleId);
    if (directPath.length && geteuid() == 0) {
        MBRunUICacheForApp(directPath, YES);
        NSError *rmErr = nil;
        if ([fm removeItemAtPath:directPath error:&rmErr]) {
            MBRunUICacheForApp(nil, NO);
            printf("OK:UNINSTALLED_DIRECT\n");
            return 0;
        }
        printf("ERR:RM_FAILED:%s\n", [(rmErr.localizedDescription ?: @"IO") UTF8String]);
        return 1;
    }

    // Standard LSApplicationWorkspace uninstall
    BOOL ok = NO;
    @try {
        Class wsCls = NSClassFromString(@"LSApplicationWorkspace");
        if (wsCls && [wsCls respondsToSelector:@selector(defaultWorkspace)]) {
            id ws = ((id (*)(id, SEL))objc_msgSend)(wsCls, @selector(defaultWorkspace));
            SEL sel = NSSelectorFromString(@"uninstallApplication:withOptions:");
            if (ws && [ws respondsToSelector:sel]) {
                ok = ((BOOL (*)(id, SEL, id, id))objc_msgSend)(ws, sel, bundleId, nil);
            }
        }
    } @catch (NSException *e) {}

    if (ok) {
        printf("OK:UNINSTALLED_LS\n");
        return 0;
    }
    printf("ERR:UNINSTALL_FAILED\n");
    return 1;
}

static int MBRunCmdCapture(const char *path, char *const argv[], NSString **outStr) {
    if (access(path, X_OK) != 0) return -1;
    int pfd[2] = { -1, -1 };
    if (pipe(pfd) != 0) return -1;
    pid_t pid = fork();
    if (pid < 0) { close(pfd[0]); close(pfd[1]); return -1; }
    if (pid == 0) {
        close(pfd[0]);
        dup2(pfd[1], STDOUT_FILENO);
        dup2(pfd[1], STDERR_FILENO);
        close(pfd[1]);
        execve(path, argv, environ);
        _exit(127);
    }
    close(pfd[1]);
    NSMutableData *buf = [NSMutableData data];
    char chunk[256];
    ssize_t n = 0;
    while ((n = read(pfd[0], chunk, sizeof(chunk))) > 0) {
        [buf appendBytes:chunk length:(NSUInteger)n];
    }
    close(pfd[0]);
    int status = 0;
    waitpid(pid, &status, 0);
    if (outStr) {
        NSString *s = [[NSString alloc] initWithData:buf encoding:NSUTF8StringEncoding];
        *outStr = [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
    }
    return WIFEXITED(status) ? WEXITSTATUS(status) : -1;
}

static NSString *MBReadAutoBootNVRAM(void) {
    NSString *out = nil;
    char *argv[] = { (char *)"nvram", (char *)"auto-boot", NULL };
    int rc = MBRunCmdCapture("/usr/sbin/nvram", argv, &out);
    if (rc == 0 && out.length) {
        if ([out rangeOfString:@"false" options:NSCaseInsensitiveSearch].location != NSNotFound) return @"false";
        if ([out rangeOfString:@"true" options:NSCaseInsensitiveSearch].location != NSNotFound) return @"true";
    }
    return @"true(default)";
}

static void MBTriggerSystemReboot(void) {
    sync();
    usleep(300000);
    if (access("/sbin/reboot", X_OK) == 0) {
        char *argvR[] = { (char *)"reboot", NULL };
        MBRunCmdWait("/sbin/reboot", argvR, NO);
    }
    if (access("/usr/sbin/reboot", X_OK) == 0) {
        char *argvR2[] = { (char *)"reboot", NULL };
        MBRunCmdWait("/usr/sbin/reboot", argvR2, NO);
    }
    kill(1, SIGTERM);
}

static int MBDoReadNVRAM(void) {
    if (geteuid() != 0) { printf("ERR:NO_ROOT\n"); return 1; }
    NSString *ab = MBReadAutoBootNVRAM();
    printf("OK:NVRAM:auto-boot=%s\n", [ab UTF8String]);
    return 0;
}

static int MBDoEnterRecovery(void) {
    if (geteuid() != 0) { printf("ERR:NO_ROOT\n"); return 1; }
    if (access("/usr/sbin/nvram", X_OK) != 0) { printf("ERR:NO_NVRAM_BIN\n"); return 1; }
    char *argvSet[] = { (char *)"nvram", (char *)"auto-boot=false", NULL };
    NSString *setOut = nil;
    int rc = MBRunCmdCapture("/usr/sbin/nvram", argvSet, &setOut);
    NSString *verify = MBReadAutoBootNVRAM();
    if (rc != 0 || ![verify isEqualToString:@"false"]) {
        printf("ERR:NVRAM_SET_FAILED:%s\n", [(setOut.length ? setOut : verify) UTF8String]);
        return 1;
    }
    printf("OK:RECOVERY_REBOOTING\n");
    fflush(stdout);
    MBTriggerSystemReboot();
    return 0;
}

static int MBDoClearRecovery(void) {
    if (geteuid() != 0) { printf("ERR:NO_ROOT\n"); return 1; }
    if (access("/usr/sbin/nvram", X_OK) != 0) { printf("ERR:NO_NVRAM_BIN\n"); return 1; }
    char *argvSet[] = { (char *)"nvram", (char *)"auto-boot=true", NULL };
    NSString *setOut = nil;
    int rc = MBRunCmdCapture("/usr/sbin/nvram", argvSet, &setOut);
    if (rc != 0) {
        printf("ERR:NVRAM_CLEAR_FAILED:%s\n", [(setOut ?: @"err") UTF8String]);
        return 1;
    }
    printf("OK:AUTO_BOOT_TRUE\n");
    return 0;
}

static int MBDoReboot(void) {
    if (geteuid() != 0) { printf("ERR:NO_ROOT\n"); return 1; }
    printf("OK:REBOOTING\n");
    fflush(stdout);
    MBTriggerSystemReboot();
    return 0;
}

static int MBDoRespring(void) {
    if (geteuid() != 0) { printf("ERR:NO_ROOT\n"); return 1; }
    printf("OK:RESPRING\n");
    fflush(stdout);
    usleep(150000);
    if (access("/usr/bin/killall", X_OK) == 0) {
        char *argvB[] = { (char *)"killall", (char *)"-9", (char *)"backboardd", NULL };
        if (MBRunCmdWait("/usr/bin/killall", argvB, NO) != 0) {
            char *argvS[] = { (char *)"killall", (char *)"-9", (char *)"SpringBoard", NULL };
            MBRunCmdWait("/usr/bin/killall", argvS, NO);
        }
    }
    return 0;
}

static int MBDoSafeMode(void) {
    if (geteuid() != 0) { printf("ERR:NO_ROOT\n"); return 1; }
    printf("OK:SAFEMODE\n");
    fflush(stdout);
    usleep(150000);
    if (access("/usr/bin/killall", X_OK) == 0) {
        char *argvS[] = { (char *)"killall", (char *)"-SEGV", (char *)"SpringBoard", NULL };
        MBRunCmdWait("/usr/bin/killall", argvS, NO);
    }
    return 0;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (geteuid() == 0) {
            setuid(0);
            setgid(0);
        }
        if (argc < 2) {
            printf("ERR:USAGE\n");
            return 1;
        }
        NSString *cmd = [NSString stringWithUTF8String:argv[1]];
        if ([cmd isEqualToString:@"install"]) {
            if (argc < 3) { printf("ERR:USAGE\n"); return 1; }
            NSString *ipaPath = [NSString stringWithUTF8String:argv[2]];
            NSString *bid = (argc >= 4) ? [NSString stringWithUTF8String:argv[3]] : @"";
            return MBDoInstall(ipaPath, bid);
        } else if ([cmd isEqualToString:@"uninstall"]) {
            if (argc < 3) { printf("ERR:USAGE\n"); return 1; }
            NSString *bid = [NSString stringWithUTF8String:argv[2]];
            return MBDoUninstall(bid);
        } else if ([cmd isEqualToString:@"read-nvram"]) {
            return MBDoReadNVRAM();
        } else if ([cmd isEqualToString:@"recovery"]) {
            return MBDoEnterRecovery();
        } else if ([cmd isEqualToString:@"clear-recovery"]) {
            return MBDoClearRecovery();
        } else if ([cmd isEqualToString:@"reboot"]) {
            return MBDoReboot();
        } else if ([cmd isEqualToString:@"respring"]) {
            return MBDoRespring();
        } else if ([cmd isEqualToString:@"safemode"]) {
            return MBDoSafeMode();
        }
        printf("ERR:UNKNOWN_CMD\n");
        return 1;
    }
}
