/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#if defined(__linux__)

#import "DULinuxFilesystemTool.h"

#import <stdlib.h>

#import <sys/wait.h>
#import <unistd.h>

#import "DUErrors.h"
#import "DUFATFormat.h"
#import "DUParsing.h"
#import "DUProcessRunner.h"
#import "DUAuthorizationManager.h"
#import "DULinuxUserMount.h"
#import "DUWorkspaceNotifier.h"

NSString * const kDUBackendDetailKey = @"DUBackendDetail";

// streamExecutable delivers its finish callback from a watcher thread; the
// calling thread polls this flag exactly like DUProcessRunner joins its
// pipe-reader threads. No GCD anywhere.
@interface DUStreamWait : NSObject
@property (nonatomic, strong) NSLock *lock;
@property (nonatomic) BOOL finished;
@end

@implementation DUStreamWait
- (instancetype)init
{
    if ((self = [super init]) == nil) {
        return nil;
    }
    _lock = [NSLock new];
    _finished = NO;
    return self;
}
- (void)markFinished
{
    [self.lock lock];
    self.finished = YES;
    [self.lock unlock];
}
- (BOOL)isFinished
{
    [self.lock lock];
    BOOL value = self.finished;
    [self.lock unlock];
    return value;
}
@end

// Last chunk of stderr kept under kDUBackendDetailKey; full transcripts
// belong to the operation log, not to error dictionaries.
static NSString *StderrTail(NSString *text)
{
    NSString *trimmed = [DUParsing trimmedString:text] ?: @"";
    static const NSUInteger kTailLimit = 800;
    if (trimmed.length > kTailLimit) {
        trimmed = [trimmed substringFromIndex:trimmed.length - kTailLimit];
    }
    return trimmed;
}

// Byte count from a dd "123456789 bytes (1.2 GB, 1.1 GiB) copied" progress
// or summary line; 0 when the line carries none.
static unsigned long long DdByteCountFromLine(NSString *line)
{
    if (line.length == 0) {
        return 0;
    }
    NSRange bytesRange = [line rangeOfString:@" bytes"];
    if (bytesRange.location == NSNotFound || bytesRange.location == 0) {
        return 0;
    }
    NSString *head = [line substringToIndex:bytesRange.location];
    // strtoull skips whitespace and stops at the first non-digit, so a
    // "\r1234567 bytes..." remnant still parses correctly.
    return strtoull(head.UTF8String, NULL, 10);
}

// Human-readable size for progress messages ("1.4 GiB"); binary units
// match what capacity displays elsewhere in the app show.
static NSString *HumanBytes(unsigned long long bytes)
{
    static const char *units[] = { "B", "KiB", "MiB", "GiB", "TiB", "PiB" };
    double value = (double)bytes;
    NSUInteger unit = 0;
    while (value >= 1024.0 && unit < sizeof(units) / sizeof(units[0]) - 1) {
        value /= 1024.0;
        unit++;
    }
    if (unit == 0) {
        return [NSString stringWithFormat:@"%llu %@", bytes,
                                          @(units[0])];
    }
    return [NSString stringWithFormat:@"%.2f %@",
                                      value, @(units[unit])];
}

// Maps one tool output line to a coarse stage fraction so the progress bar
// moves through real work instead of sitting indeterminate. e2fsck prints
// "Pass 1:".."Pass 5:", mke2fs announces inode tables/superblocks/journal
// stages. Only ever raises the fraction (monotonic per ARCHITECTURE.md 30).
static double StageFractionForLine(NSString *line, double current)
{
    if (line.length == 0) {
        return current;
    }
    NSString *lower = [line lowercaseString];
    double candidate = current;

    // fsck family: five passes.
    for (NSUInteger pass = 1; pass <= 5; pass++) {
        if ([lower hasPrefix:[NSString stringWithFormat:@"pass %lu:",
                                                       (unsigned long)pass]] ||
            [lower hasPrefix:[NSString stringWithFormat:@"pass %lu ",
                                                        (unsigned long)pass]]) {
            candidate = MAX(candidate, ((double)pass - 0.5) / 5.0);
        }
    }

    // mkfs.ext2/3/4 stages.
    NSRange ratio = [lower rangeOfString:@"/"];
    if (ratio.location != NSNotFound && ratio.location > 0 &&
        ratio.location + 1 < lower.length) {
        unichar before = [lower characterAtIndex:ratio.location - 1];
        unichar after = [lower characterAtIndex:ratio.location + 1];
        BOOL digits = isdigit(before) && isdigit(after);
        if (digits && [lower containsString:@"inode tables"]) {
            // "Writing inode tables: 34/1280" -> fraction within the phase.
            double written = -1.0;
            // The old scanner loop never advanced past a line's first word
            // and spun forever, growing memory until the app was killed.
            for (NSString *word in [lower componentsSeparatedByCharactersInSet:
                                        [NSCharacterSet whitespaceCharacterSet]]) {
                NSScanner *wordScanner = [NSScanner scannerWithString:word];
                double n = 0;
                double m = 0;
                if ([wordScanner scanDouble:&n] &&
                    [wordScanner scanString:@"/" intoString:NULL] &&
                    [wordScanner scanDouble:&m] && m > 0) {
                    written = n / m;
                    break;
                }
            }
            if (written >= 0) {
                candidate = MAX(candidate, 0.15 + 0.6 * written);
            } else {
                candidate = MAX(candidate, 0.35);
            }
        }
    }
    if ([lower containsString:@"creating journal"]) {
        candidate = MAX(candidate, 0.8);
    }
    if ([lower containsString:@"writing superblocks"] ||
        [lower containsString:@"writing filesystem state"]) {
        candidate = MAX(candidate, 0.92);
    }
    if ([lower containsString:@"creating filesystem"]) {
        candidate = MAX(candidate, 0.1);
    }
    return candidate;
}

// Blocks until the streamed tool has exited. When the operation is
// cancelled meanwhile the tool is terminated through an elevated kill (see
// DUProcessHandle), then the exit is awaited so no orphan keeps writing to
// the disk.
// Returns YES when the stop came from a cancellation.
static BOOL WaitForStream(DUStreamWait *wait, DUProcessHandle *handle)
{
    BOOL cancelled = NO;
    while (!wait.isFinished) {
        if (!cancelled && [DULinuxFilesystemTool cancelRequested]) {
            cancelled = YES;
            [handle cancel];
        }
        usleep(20000);
    }
    return cancelled;
}

// Runs a tool with its merged output streamed line-by-line to progressBlock
// and blocks until exit. okExitMask is a bitmask of acceptable exit codes
// (bit n set means "code n is acceptable"); anything else maps to failCode
// with the output tail under kDUBackendDetailKey.
static NSError *RunStreamedTool(NSString *toolName,
                                NSArray<NSString *> *aliasNames,
                                NSArray<NSString *> *arguments,
                                void (^progress)(double fraction,
                                                 NSString *line),
                                unsigned okExitMask,
                                DUStorageErrorCode failCode,
                                NSString *failMessage)
{
    NSString *path = nil;
    for (NSString *candidate in aliasNames ?: @[ toolName ]) {
        path = [DUProcessRunner executablePathForName:candidate];
        if (path != nil) {
            break;
        }
    }
    if (path == nil) {
        return DUErrorMake(DUErrorUnsupportedOperation,
                           [NSString stringWithFormat:
                                NSLocalizedString(
                                    @"The required tool %@ is not installed.",
                                    nil), toolName]);
    }

    DUStreamWait *wait = [[DUStreamWait alloc] init];
    __block NSError *result = nil;
    __block double stage = 0.05;
    __block NSMutableString *transcript = [NSMutableString string];
    NSError *streamError = nil;

    // mkfs/fsck write or read raw device nodes, so the tool runs elevated
    // (sudo -A askpass when not root); long-running filesystem work is
    // unbounded by design and cancellable via handle.
    // No timeout parameter exists on the streaming runner.
    DUProcessHandle *handle = [[DUAuthorizationManager sharedManager]
        streamPrivileged:path
                    args:arguments
           stdoutHandler:^(NSString *line) {
               [transcript appendFormat:@"%@\n", line];
               if (progress == NULL) {
                   return;
               }
               stage = StageFractionForLine(line, stage);
               progress(stage, line);
           }
            finishHandler:^(DUProcessResult *processResult) {
                int status = processResult.terminationStatus;
                if (!processResult.exitedNormally ||
                    (okExitMask & (1u << status)) == 0) {
                    // Output is merged into standardOutput by the streaming
                    // runner; keep the tail as backend detail either way.
                    // The streams are merged, so the transcript has the
                    // whole story; standardError alone is often just a
                    // warning printed before the real failure.
                    NSString *detail = [NSString stringWithFormat:
                        @"%@\n(%@ status %d)", transcript,
                        processResult.exitedNormally ? @"exit" : @"signal",
                        status];
                    result = [NSError
                        errorWithDomain:DUStorageErrorDomain
                                   code:failCode
                               userInfo:@{
                     NSLocalizedDescriptionKey :
                         failMessage ?: @"",
                     kDUBackendDetailKey :
                         StderrTail(detail),
                               }];
                }
                [wait markFinished];
            }
                      error:&streamError];
    if (streamError != nil) {
        return streamError;
    }

    if (WaitForStream(wait, handle)) {
        return DUErrorMake(DUErrorCancelled,
                           NSLocalizedString(@"Cancelled.", nil));
    }
    return result;
}

@implementation DULinuxFilesystemTool

static NSString *const kCancelCheckKey = @"DULinuxCancelCheck";

// The backend runs one operation per worker thread, so the operation's
// cancellation probe travels with the thread instead of through every tool
// signature.
+ (void)setCancelCheck:(BOOL (^)(void))check
{
    NSMutableDictionary *dictionary = [NSThread currentThread].threadDictionary;
    if (check != nil) {
        dictionary[kCancelCheckKey] = [check copy];
    } else {
        [dictionary removeObjectForKey:kCancelCheckKey];
    }
}

+ (BOOL)cancelRequested
{
    BOOL (^check)(void) =
        [NSThread currentThread].threadDictionary[kCancelCheckKey];
    return check != nil && check();
}

+ (NSArray<NSString *> *)formattableFilesystemTypes
{
    return @[ @"ext2", @"ext3", @"ext4", @"fat32", @"fat16", @"exfat",
              @"ntfs", @"xfs", @"f2fs", @"swap" ];
}

// The -F/-f/-I/-Q flags keep mkfs non-interactive: our process runner never
// attaches a stdin, so any "are you sure?" prompt would read EOF and abort.
+ (NSArray<NSString *> *)formatArgumentsForFilesystemType:(NSString *)fstype
                                                    label:(NSString *)label
{
    if ([DUFATFormat isFATIdentifier:fstype]) {
        return [DUFATFormat linuxMkfsArgumentsForIdentifier:fstype
                                                      label:label];
    }
    NSDictionary<NSString *, NSArray<NSString *> *> *table =
        @{ @"ext2" : @[ @"mkfs.ext2", @"-F" ],
           @"ext3" : @[ @"mkfs.ext3", @"-F" ],
           @"ext4" : @[ @"mkfs.ext4", @"-F" ],
           @"exfat" : @[ @"mkfs.exfat" ],
           @"ntfs" : @[ @"mkfs.ntfs", @"-Q" ],
           @"xfs" : @[ @"mkfs.xfs", @"-f" ],
           @"f2fs" : @[ @"mkfs.f2fs" ],
           @"swap" : @[ @"mkswap" ] };
    NSArray<NSString *> *base = table[fstype];
    if (base == nil || label.length == 0) {
        return base;
    }

    // Label flag spelling differs per mkfs implementation.
    NSDictionary<NSString *, NSString *> *flagTable =
        @{ @"ext2" : @"-L",
           @"ext3" : @"-L",
           @"ext4" : @"-L",
           @"exfat" : @"-n",
           @"ntfs" : @"--label",
           @"xfs" : @"-L",
           @"f2fs" : @"-l",
           @"swap" : @"-L" };
    // mkfs.vfat and friends refuse an over-long label outright instead of
    // truncating, so the default volume name of a stick would fail the erase.
    NSDictionary<NSString *, NSNumber *> *limitTable =
        @{ @"ext2" : @16, @"ext3" : @16, @"ext4" : @16,
           @"exfat" : @11, @"ntfs" : @128, @"xfs" : @12, @"f2fs" : @512,
           @"swap" : @15 };
    NSString *fitted = label;
    NSUInteger limit = limitTable[fstype].unsignedIntegerValue;
    if (limit > 0 && fitted.length > limit) {
        fitted = [fitted substringToIndex:limit];
    }
    NSMutableArray<NSString *> *arguments = [base mutableCopy];
    [arguments addObjectsFromArray:@[ flagTable[fstype], fitted ]];
    return arguments;
}

+ (BOOL)canFormatFilesystemType:(NSString *)fstype
{
    NSArray<NSString *> *prefix =
        [self formatArgumentsForFilesystemType:fstype label:nil];
    return prefix != nil &&
        [DUProcessRunner executablePathForName:prefix.firstObject] != nil;
}

// The FAT32/FAT16 format identifiers are both checked by the one vfat checker.
+ (NSString *)checkerKeyForFilesystemType:(NSString *)fstype
{
    return [fstype isEqualToString:@"fat32"] ||
        [fstype isEqualToString:@"fat16"] ? @"vfat" : fstype;
}

+ (NSString *)checkToolNameForFilesystemType:(NSString *)fstype
{
    // Swap has no checker; iso9660/udf media is verified by reading it.
    fstype = [self checkerKeyForFilesystemType:fstype];
    NSDictionary<NSString *, NSString *> *table =
        @{ @"ext2" : @"fsck.ext2",
           @"ext3" : @"fsck.ext3",
           @"ext4" : @"fsck.ext4",
           @"vfat" : @"fsck.vfat",
           @"msdos" : @"fsck.fat",
           @"exfat" : @"fsck.exfat",
           @"ntfs" : @"fsck.ntfs",
           @"xfs" : @"fsck.xfs",
           @"f2fs" : @"fsck.f2fs" };
    return table[fstype];
}

+ (NSArray<NSString *> *)checkToolAliasesForFilesystemType:(NSString *)fstype
{
    fstype = [self checkerKeyForFilesystemType:fstype];
    // vfat checkers ship under both names depending on the distribution.
    NSDictionary<NSString *, NSArray<NSString *> *> *aliases =
        @{ @"vfat" : @[ @"fsck.vfat", @"fsck.fat" ],
           @"msdos" : @[ @"fsck.msdos", @"fsck.fat" ],
           @"ext2" : @[ @"fsck.ext2", @"e2fsck" ],
           @"ext3" : @[ @"fsck.ext3", @"e2fsck" ],
           @"ext4" : @[ @"fsck.ext4", @"e2fsck" ] };
    NSArray<NSString *> *list = aliases[fstype];
    NSString *single = [self checkToolNameForFilesystemType:fstype];
    if (list != nil) {
        return list;
    }
    return single != nil ? @[ single ] : nil;
}

+ (NSString *)resizeToolNameForFilesystemType:(NSString *)fstype
{
    NSDictionary<NSString *, NSString *> *table =
        @{ @"ext2" : @"resize2fs",
           @"ext3" : @"resize2fs",
           @"ext4" : @"resize2fs",
           @"xfs" : @"xfs_growfs",
           @"ntfs" : @"ntfsresize",
           @"f2fs" : @"resize.f2fs" };
    return table[fstype];
}

+ (BOOL)journalingToggleAvailable
{
    return [DUProcessRunner executablePathForName:@"tune2fs"] != nil;
}

+ (NSError *)verifyVolumeAtDevicePath:(NSString *)devicePath
                       filesystemType:(NSString *)fstype
                             progress:(void (^)(double, NSString *))progress
{
    // fsck exit bits (e2fsprogs): 0 clean, 1 corrected, 2 reboot needed,
    // 4 uncorrected errors, 8 operational error, 16 usage, 32 canceled.
    // A read-only verify only counts as success when nothing was wrong at
    // all; even auto-corrections mean the volume was damaged.
    return RunStreamedTool([self checkToolNameForFilesystemType:fstype],
                           [self checkToolAliasesForFilesystemType:fstype],
                           @[ @"-n", devicePath ],
                           progress,
                           1u << 0,
                           DUErrorVerificationFailed,
                           NSLocalizedString(@"The filesystem was found to "
                                               @"be damaged.",
                                              nil));
}

+ (NSError *)repairVolumeAtDevicePath:(NSString *)devicePath
                       filesystemType:(NSString *)fstype
                             progress:(void (^)(double, NSString *))progress
{
    // Repair accepts "clean" and "errors corrected"; everything else means
    // damage remains or fsck could not run.
    return RunStreamedTool([self checkToolNameForFilesystemType:fstype],
                           [self checkToolAliasesForFilesystemType:fstype],
                           @[ @"-y", devicePath ],
                           progress,
                           (1u << 0) | (1u << 1),
                           DUErrorRepairFailed,
                           NSLocalizedString(@"The filesystem could not be "
                                              @"repaired.",
                                             nil));
}

// Mount sources that belong to a disk: the node itself, or the node plus a
// partition number, with a "p" separator when the disk name ends in a digit.
static BOOL SourceBelongsToDisk(NSString *source, NSString *disk)
{
    if ([source isEqualToString:disk]) {
        return YES;
    }
    if (![source hasPrefix:disk]) {
        return NO;
    }
    NSString *rest = [source substringFromIndex:disk.length];
    if ([rest hasPrefix:@"p"]) {
        rest = [rest substringFromIndex:1];
    }
    if (rest.length == 0) {
        return NO;
    }
    NSCharacterSet *nonDigits =
        [[NSCharacterSet decimalDigitCharacterSet] invertedSet];
    return [rest rangeOfCharacterFromSet:nonDigits].location == NSNotFound;
}

// /proc/self/mounts escapes space, tab, newline and backslash as octal.
static NSString *UnescapeMountField(NSString *field)
{
    NSMutableString *out = [NSMutableString stringWithCapacity:field.length];
    for (NSUInteger i = 0; i < field.length; i++) {
        unichar c = [field characterAtIndex:i];
        if (c == '\\' && i + 3 < field.length) {
            NSString *octal = [field substringWithRange:NSMakeRange(i + 1, 3)];
            [out appendFormat:@"%c", (char)strtol(octal.UTF8String, NULL, 8)];
            i += 3;
        } else {
            [out appendFormat:@"%C", c];
        }
    }
    return out;
}

+ (NSError *)unmountAllMountsOfDevicePath:(NSString *)devicePath
{
    // mkfs, wipefs and parted refuse or corrupt a disk with live mounts, and
    // desktop automounters mount removable media as soon as it appears.
    NSString *umount = [DUProcessRunner executablePathForName:@"umount"];
    NSString *table = [NSString stringWithContentsOfFile:@"/proc/self/mounts"
                                                 encoding:NSUTF8StringEncoding
                                                    error:NULL];
    NSString *disk = [devicePath stringByResolvingSymlinksInPath];
    for (NSString *line in [table componentsSeparatedByString:@"\n"]) {
        NSArray<NSString *> *fields =
            [line componentsSeparatedByString:@" "];
        if (fields.count < 2 || !SourceBelongsToDisk(fields[0], disk)) {
            continue;
        }
        NSString *mountPoint = UnescapeMountField(fields[1]);
        NSError *runError = nil;
        DUProcessResult *result = umount == nil ? nil
            : [self unmountMountPoint:mountPoint udevil:nil error:&runError];
        if (result == nil || ![result exitedWithStatus:0]) {
            return [NSError errorWithDomain:DUStorageErrorDomain
                                       code:DUErrorDeviceBusy
                                   userInfo:@{
                NSLocalizedDescriptionKey : [NSString stringWithFormat:
                    NSLocalizedString(@"%@ could not be unmounted.", nil),
                    mountPoint],
                kDUBackendDetailKey : StderrTail(result.standardError),
            }];
        }
    }
    return nil;
}

+ (DUProcessResult *)unmountMountPoint:(NSString *)mountPoint
                                udevil:(NSString *)udevil
                                 error:(NSError **)error
{
    // Announced before, so the desktop knows the volume is going away on
    // purpose when its mount watcher sees it vanish.
    [DUWorkspaceNotifier postUnmountNotification:@"NSWorkspaceWillUnmountNotification"
                                   mountPoint:mountPoint];
    DUProcessResult *result = nil;
    if (udevil != nil) {
        result = [DUProcessRunner runExecutable:udevil
                                      arguments:@[ @"umount", mountPoint ]
                                          error:error];
    } else {
        result = [[DUAuthorizationManager sharedManager]
            runPrivileged:[DUProcessRunner executablePathForName:@"umount"]
                     args:@[ mountPoint ]
                  timeout:300.0
                    error:error];
    }
    if ([result exitedWithStatus:0]) {
        [DUWorkspaceNotifier
            postUnmountNotification:@"NSWorkspaceDidUnmountNotification"
                         mountPoint:mountPoint];
    }
    return result;
}

+ (NSError *)wipeSignaturesAtDevicePath:(NSString *)devicePath
{
    NSString *wipefs = [DUProcessRunner executablePathForName:@"wipefs"];
    if (wipefs == nil) {
        // Absent wipefs degrades to plain formatting instead of failing the
        // whole erase; mkfs overwrites the primary signatures itself.
        return nil;
    }

    // wipefs rewrites the device signature area; needs root.
    NSError *launchError = nil;
    DUProcessResult *result = [[DUAuthorizationManager sharedManager]
        runPrivileged:wipefs
                 args:@[ @"-a", devicePath ]
              timeout:300.0
                error:&launchError];
    if (launchError != nil) {
        return launchError;
    }
    if (![result exitedWithStatus:0]) {
        return [NSError errorWithDomain:DUStorageErrorDomain
                                   code:DUErrorEraseFailed
                               userInfo:@{
            NSLocalizedDescriptionKey :
                NSLocalizedString(@"Existing signatures could not be "
                                  @"removed.",
                                  nil),
            kDUBackendDetailKey : StderrTail(result.standardError),
        }];
    }
    return nil;
}

+ (NSError *)zeroFillDevicePath:(NSString *)devicePath
                      sizeBytes:(unsigned long long)sizeBytes
                       progress:(void (^)(double, NSString *))progress
{
    NSString *dd = [DUProcessRunner executablePathForName:@"dd"];
    if (dd == nil) {
        return DUErrorMake(DUErrorUnsupportedOperation,
                           NSLocalizedString(@"The required tool dd is not "
                                              @"installed.",
                                             nil));
    }
    if (progress != NULL) {
        progress(0.0,
                 NSLocalizedString(@"Writing zeros to the device...", nil));
    }

    // Zeroing overwrites every byte of the device; needs root. Streaming
    // keeps dd's status=progress lines feeding both the fraction and the
    // operation log instead of a frozen indeterminate bar.
    DUStreamWait *wait = [[DUStreamWait alloc] init];
    __block NSError *result = nil;
    NSError *streamError = nil;

    DUProcessHandle *handle = [[DUAuthorizationManager sharedManager]
        streamPrivileged:dd
                    args:@[ @"if=/dev/zero",
                            [@"of=" stringByAppendingString:devicePath],
                            @"bs=1M",
                            @"status=progress" ]
           stdoutHandler:^(NSString *line) {
               if (progress == NULL) {
                   return;
               }
               unsigned long long copied = DdByteCountFromLine(line);
               double fraction = copied > 0 && sizeBytes > 0
                   ? MIN(1.0, (double)copied / (double)sizeBytes)
                   : 0.0;
               progress(fraction,
                        fraction > 0
                            ? [NSString stringWithFormat:
                                  NSLocalizedString(@"Written %@ of %@...",
                                                    nil),
                                  HumanBytes(copied),
                                  HumanBytes(sizeBytes)]
                            : line);
           }
            finishHandler:^(DUProcessResult *processResult) {
                if (![processResult exitedWithStatus:0]) {
                    // Merged streaming puts the tool transcript (progress,
                    // summary, errors) in standardOutput.
                    result = [NSError errorWithDomain:DUStorageErrorDomain
                                                 code:DUErrorEraseFailed
                                             userInfo:@{
                        NSLocalizedDescriptionKey :
                            NSLocalizedString(@"Writing zeros to the device failed.", nil),
                        kDUBackendDetailKey :
                            StderrTail(processResult.standardOutput.length > 0
                                           ? processResult.standardOutput
                                           : processResult.standardError),
                    }];
                }
                [wait markFinished];
            }
                      error:&streamError];
    if (streamError != nil) {
        return streamError;
    }

    if (WaitForStream(wait, handle)) {
        return DUErrorMake(DUErrorCancelled,
                           NSLocalizedString(@"Cancelled.", nil));
    }
    if (result == nil && progress != NULL) {
        progress(1.0,
                 NSLocalizedString(@"Zero overwrite complete.", nil));
    }
    return result;
}

+ (NSError *)formatVolumeAtDevicePath:(NSString *)devicePath
                       filesystemType:(NSString *)fstype
                                label:(NSString *)label
                             progress:(void (^)(double, NSString *))progress
{
    NSArray<NSString *> *prefix =
        [self formatArgumentsForFilesystemType:fstype label:label];
    if (prefix == nil) {
        return DUErrorMake(DUErrorInvalidArgument,
                           [NSString stringWithFormat:
                                NSLocalizedString(
                                    @"\"%@\" cannot be created here.", nil),
                                fstype]);
    }

    // prefix leads with the executable name, which is resolved to a path
    // separately; passing it on as well made mkfs read it as the device.
    NSMutableArray<NSString *> *arguments = [prefix mutableCopy];
    [arguments removeObjectAtIndex:0];
    [arguments addObject:devicePath];

    return RunStreamedTool(prefix.firstObject,
                           @[ prefix.firstObject ],
                           arguments,
                           progress,
                           1u << 0,
                           DUErrorEraseFailed,
                           [NSString stringWithFormat:
                                NSLocalizedString(
                                    @"Creating the %@ filesystem failed.",
                                    nil), fstype]);
}

+ (NSError *)toggleJournalingOnDevicePath:(NSString *)devicePath
                           filesystemType:(NSString *)fstype
                                     enable:(BOOL)enable
{
    BOOL isExtFamily = [fstype isEqualToString:@"ext2"] ||
        [fstype isEqualToString:@"ext3"] || [fstype isEqualToString:@"ext4"];
    if (!isExtFamily || ![self journalingToggleAvailable]) {
        return DUErrorMake(DUErrorUnsupportedOperation,
                           NSLocalizedString(@"Journaling can only be toggled "
                                              @"for ext2/ext3/ext4 volumes "
                                              @"when tune2fs is installed.",
                                             nil));
    }

    NSString *mode = enable ? @"has_journal" : @"^has_journal";
    NSString *tune2fs = [DUProcessRunner executablePathForName:@"tune2fs"];
    if (tune2fs == nil) {
        return DUErrorMake(DUErrorUnsupportedOperation,
                           NSLocalizedString(@"The required tool tune2fs is "
                                              @"not installed.",
                                             nil));
    }
    NSError *launchError = nil;
    // tune2fs rewrites superblock metadata; needs root.
    DUProcessResult *result =
        [[DUAuthorizationManager sharedManager]
            runPrivileged:tune2fs
                     args:@[ @"-O", mode, devicePath ]
                  timeout:300.0
                    error:&launchError];
    if (launchError != nil) {
        return launchError;
    }
    if (![result exitedWithStatus:0]) {
        return [NSError errorWithDomain:DUStorageErrorDomain
                                   code:DUErrorFilesystemError
                               userInfo:@{
            NSLocalizedDescriptionKey :
                NSLocalizedString(@"Changing journaling failed.", nil),
            kDUBackendDetailKey : StderrTail(result.standardError),
        }];
    }
    return nil;
}

@end

#endif /* defined(__linux__) */
