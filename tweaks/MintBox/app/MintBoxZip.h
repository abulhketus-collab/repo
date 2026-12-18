#import <Foundation/Foundation.h>
#import <mach-o/fat.h>
#import <mach-o/loader.h>
#import <sys/stat.h>
#import <unistd.h>
#import <zlib.h>

static inline uint16_t MBZipReadLE16(const uint8_t *p) {
    return (uint16_t)(p[0] | ((uint16_t)p[1] << 8));
}

static inline uint32_t MBZipReadLE32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static inline BOOL MBZipLooksLikeArchive(NSString *path) {
    NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:path];
    if (!fh) return NO;
    NSData *head = [fh readDataOfLength:4];
    [fh closeFile];
    if (head.length < 4) return NO;
    const uint8_t *b = (const uint8_t *)head.bytes;
    return (b[0] == 'P' && b[1] == 'K' && b[2] == 0x03 && b[3] == 0x04);
}

static inline NSData *MBZipDecompressEntry(const uint8_t *bytes, size_t len, uint16_t method, uint32_t localOff, uint32_t compSize, uint32_t uncompSize) {
    if ((uint64_t)localOff + 30 > len) return nil;
    uint16_t lNameLen = MBZipReadLE16(bytes + localOff + 26);
    uint16_t lExtraLen = MBZipReadLE16(bytes + localOff + 28);
    size_t dataStart = (size_t)localOff + 30 + lNameLen + lExtraLen;
    if (dataStart + compSize > len) return nil;

    if (method == 0) {
        return [NSData dataWithBytes:(bytes + dataStart) length:compSize];
    }
    if (method == 8) {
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
            NSData *result = nil;
            if (zrc == Z_STREAM_END) {
                buf.length = strm.total_out;
                result = buf;
            }
            inflateEnd(&strm);
            return result;
        }
    }
    return nil;
}

static inline BOOL MBZipFindCentralDir(const uint8_t *bytes, size_t len, uint32_t *outCdOffset, uint32_t *outCdSize) {
    if (len < 22) return NO;
    size_t searchStart = (len > 65558) ? (len - 65558) : 0;
    for (ssize_t i = (ssize_t)len - 22; i >= (ssize_t)searchStart; i--) {
        if (bytes[i] == 'P' && bytes[i+1] == 'K' && bytes[i+2] == 0x05 && bytes[i+3] == 0x06) {
            uint32_t cdSize = MBZipReadLE32(bytes + i + 12);
            uint32_t cdOffset = MBZipReadLE32(bytes + i + 16);
            if ((uint64_t)cdOffset + (uint64_t)cdSize <= len) {
                *outCdOffset = cdOffset;
                *outCdSize = cdSize;
                return YES;
            }
        }
    }
    return NO;
}

// Fast metadata peek: reads Payload/<App>.app/Info.plist from IPA without extracting whole archive
static inline NSDictionary *MBZipReadIPAInfoPlist(NSString *ipaPath) {
    NSData *zipData = [NSData dataWithContentsOfFile:ipaPath options:NSDataReadingMappedIfSafe error:NULL];
    if (!zipData) return nil;
    const uint8_t *bytes = (const uint8_t *)zipData.bytes;
    size_t len = zipData.length;
    uint32_t cdOffset = 0, cdSize = 0;
    if (!MBZipFindCentralDir(bytes, len, &cdOffset, &cdSize)) return nil;

    size_t pos = cdOffset;
    size_t cdEnd = cdOffset + cdSize;
    while (pos + 46 <= cdEnd) {
        if (bytes[pos] != 'P' || bytes[pos+1] != 'K' || bytes[pos+2] != 0x01 || bytes[pos+3] != 0x02) break;
        uint16_t method = MBZipReadLE16(bytes + pos + 10);
        uint32_t compSize = MBZipReadLE32(bytes + pos + 20);
        uint32_t uncompSize = MBZipReadLE32(bytes + pos + 24);
        uint16_t nameLen = MBZipReadLE16(bytes + pos + 28);
        uint16_t extraLen = MBZipReadLE16(bytes + pos + 30);
        uint16_t commentLen = MBZipReadLE16(bytes + pos + 32);
        uint32_t localOff = MBZipReadLE32(bytes + pos + 42);
        if (pos + 46 + nameLen > cdEnd) break;

        NSString *relPath = [[NSString alloc] initWithBytes:(bytes + pos + 46) length:nameLen encoding:NSUTF8StringEncoding];
        pos += 46 + nameLen + extraLen + commentLen;

        NSArray<NSString *> *parts = [relPath pathComponents];
        if (parts.count == 3 && [parts[0] isEqualToString:@"Payload"] &&
            [parts[1] hasSuffix:@".app"] && [parts[2] isEqualToString:@"Info.plist"]) {
            NSData *plistData = MBZipDecompressEntry(bytes, len, method, localOff, compSize, uncompSize);
            if (plistData.length > 0) {
                id obj = [NSPropertyListSerialization propertyListWithData:plistData options:NSPropertyListImmutable format:NULL error:NULL];
                if ([obj isKindOfClass:[NSDictionary class]]) return (NSDictionary *)obj;
            }
        }
    }
    return nil;
}

// Full IPA extractor supporting files, directories, and UNIX symlinks (for embedded .frameworks)
static inline NSString *MBZipExtractAppFromIPA(NSString *ipaPath, NSString *extractDir, NSString **outBundleId, NSString **outMinOS, NSString **outExecutable) {
    NSData *zipData = [NSData dataWithContentsOfFile:ipaPath options:NSDataReadingMappedIfSafe error:NULL];
    if (!zipData) return nil;
    const uint8_t *bytes = (const uint8_t *)zipData.bytes;
    size_t len = zipData.length;
    uint32_t cdOffset = 0, cdSize = 0;
    if (!MBZipFindCentralDir(bytes, len, &cdOffset, &cdSize)) return nil;

    NSFileManager *fm = [NSFileManager defaultManager];
    [fm removeItemAtPath:extractDir error:NULL];
    [fm createDirectoryAtPath:extractDir withIntermediateDirectories:YES attributes:nil error:NULL];
    chmod([extractDir fileSystemRepresentation], 0755);

    NSString *appBundlePath = nil;
    size_t pos = cdOffset;
    size_t cdEnd = cdOffset + cdSize;

    while (pos + 46 <= cdEnd) {
        if (bytes[pos] != 'P' || bytes[pos+1] != 'K' || bytes[pos+2] != 0x01 || bytes[pos+3] != 0x02) break;
        uint16_t method = MBZipReadLE16(bytes + pos + 10);
        uint32_t compSize = MBZipReadLE32(bytes + pos + 20);
        uint32_t uncompSize = MBZipReadLE32(bytes + pos + 24);
        uint16_t nameLen = MBZipReadLE16(bytes + pos + 28);
        uint16_t extraLen = MBZipReadLE16(bytes + pos + 30);
        uint16_t commentLen = MBZipReadLE16(bytes + pos + 32);
        uint32_t extAttr = MBZipReadLE32(bytes + pos + 38);
        uint32_t localOff = MBZipReadLE32(bytes + pos + 42);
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

        NSString *parentDir = [fullDest stringByDeletingLastPathComponent];
        [fm createDirectoryAtPath:parentDir withIntermediateDirectories:YES attributes:nil error:NULL];

        NSData *outData = MBZipDecompressEntry(bytes, len, method, localOff, compSize, uncompSize);
        if (!outData) continue;

        mode_t fileType = (mode_t)((extAttr >> 16) & S_IFMT);
        if (fileType == S_IFLNK) {
            NSString *linkTarget = [[NSString alloc] initWithData:outData encoding:NSUTF8StringEncoding];
            if (linkTarget.length > 0 && [linkTarget rangeOfString:@".."].location == NSNotFound) {
                unlink([fullDest fileSystemRepresentation]);
                symlink([linkTarget fileSystemRepresentation], [fullDest fileSystemRepresentation]);
            }
            continue;
        }

        [outData writeToFile:fullDest atomically:NO];
        mode_t unixMode = (mode_t)((extAttr >> 16) & 0777);
        if (unixMode == 0) unixMode = 0644;
        chmod([fullDest fileSystemRepresentation], unixMode | 0444);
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
            if (outExecutable && [exe isKindOfClass:[NSString class]]) *outExecutable = exe;
            if ([exe isKindOfClass:[NSString class]] && exe.length) {
                NSString *exePath = [appBundlePath stringByAppendingPathComponent:exe];
                chmod([exePath fileSystemRepresentation], 0755);
            }
        }
        chmod([appBundlePath fileSystemRepresentation], 0755);
    }
    return appBundlePath;
}

static inline BOOL MBMachOHasCodeSignatureSlice(const uint8_t *buf, size_t len) {
    if (len < 32) return NO;
    uint32_t magic = 0;
    memcpy(&magic, buf, 4);
    size_t hdrSize = 0;
    uint32_t ncmds = 0;
    if (magic == MH_MAGIC_64) {
        const struct mach_header_64 *h = (const struct mach_header_64 *)buf;
        hdrSize = sizeof(struct mach_header_64);
        ncmds = h->ncmds;
    } else if (magic == MH_MAGIC) {
        const struct mach_header *h = (const struct mach_header *)buf;
        hdrSize = sizeof(struct mach_header);
        ncmds = h->ncmds;
    } else {
        return NO;
    }
    size_t pos = hdrSize;
    for (uint32_t i = 0; i < ncmds && pos + 8 <= len; i++) {
        uint32_t cmd = 0, cmdsize = 0;
        memcpy(&cmd, buf + pos, 4);
        memcpy(&cmdsize, buf + pos + 4, 4);
        if (cmd == LC_CODE_SIGNATURE) return YES;
        if (cmdsize < 8) break;
        pos += cmdsize;
    }
    return NO;
}

static inline BOOL MBMachOHasCodeSignature(NSString *exePath) {
    NSData *d = [NSData dataWithContentsOfFile:exePath options:NSDataReadingMappedIfSafe error:NULL];
    if (!d || d.length < 32) return NO;
    const uint8_t *buf = (const uint8_t *)d.bytes;
    size_t len = d.length;
    uint32_t magic = 0;
    memcpy(&magic, buf, 4);
    if (magic == FAT_CIGAM || magic == FAT_MAGIC) {
        const struct fat_header *fh = (const struct fat_header *)buf;
        uint32_t nfat = (magic == FAT_CIGAM) ? OSSwapBigToHostInt32(fh->nfat_arch) : fh->nfat_arch;
        if (nfat == 0 || 8 + (size_t)nfat * sizeof(struct fat_arch) > len) return NO;
        for (uint32_t i = 0; i < nfat; i++) {
            const struct fat_arch *fa = (const struct fat_arch *)(buf + 8 + i * sizeof(struct fat_arch));
            uint32_t off = (magic == FAT_CIGAM) ? OSSwapBigToHostInt32(fa->offset) : fa->offset;
            uint32_t sz = (magic == FAT_CIGAM) ? OSSwapBigToHostInt32(fa->size) : fa->size;
            if ((uint64_t)off + (uint64_t)sz <= len) {
                if (!MBMachOHasCodeSignatureSlice(buf + off, sz)) return NO;
            }
        }
        return YES;
    }
    return MBMachOHasCodeSignatureSlice(buf, len);
}

static inline BOOL MBIsMachOBinaryFile(const char *path) {
    FILE *f = fopen(path, "rb");
    if (!f) return NO;
    uint32_t magic = 0;
    size_t r = fread(&magic, 1, 4, f);
    fclose(f);
    if (r < 4) return NO;
    return (magic == MH_MAGIC || magic == MH_MAGIC_64 || magic == FAT_MAGIC || magic == FAT_CIGAM);
}
