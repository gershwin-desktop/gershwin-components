/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Updates in a folder that only sudo can change. A script takes the place of
   sudo, and the folder belongs to the user running the test but is not
   writable; so that this also holds for root, the test gives root up. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "AUError.h"
#import "AUHelper.h"
#import "AUInstaller.h"
#import "AURequest.h"
#import "AUUpdater.h"
#import "TestELF.h"
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

/* Another port than t_Updater. */
static NSString *const kPort = @"47124";

static const uid_t kNobody = 65534;

/* Does what sudo does as far as the folder can tell: the program can change
   it, and nobody else can. */
static NSString *const kSudo =
    @"#!/bin/sh\n"
    @"[ \"$1\" = -A ] && [ -n \"$SUDO_ASKPASS\" ] || exit 1\n"
    @"shift\n"
    @"echo asked >> \"$FAKE_SUDO/asked\"\n"
    @"if [ -e \"$FAKE_SUDO/deny\" ]; then echo 'sudo: no password' >&2; exit 1; fi\n"
    @"if [ -e \"$FAKE_SUDO/hang\" ]; then exec sleep 3; fi\n"
    @"chmod u+w \"$3\"\n"
    @"\"$@\"\n"
    @"status=$?\n"
    @"chmod u-w \"$3\"\n"
    @"exit $status\n";

static mode_t modeOf(NSString *path)
{
    struct stat s;
    return stat([path fileSystemRepresentation], &s) == 0 ? (s.st_mode & 07777) : 0;
}

/* The program ends shortly after its input. */
static BOOL becomesReadOnly(NSString *folder)
{
    for (int i = 0; i < 100; i++) {
        if ((modeOf(folder) & S_IWUSR) == 0) {
            return YES;
        }
        usleep(50000);
    }
    return NO;
}

static ino_t inodeOf(NSString *path)
{
    struct stat s;
    return path != nil && stat([path fileSystemRepresentation], &s) == 0 ? s.st_ino : 0;
}

/* The new file while it is not complete yet. */
static NSString *partIn(NSString *folder)
{
    for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:folder error:NULL]) {
        if ([name rangeOfString:@".part-"].location != NSNotFound) {
            return [folder stringByAppendingPathComponent:name];
        }
    }
    return nil;
}

static NSUInteger timesAsked(NSString *d)
{
    NSString *asked = [NSString stringWithContentsOfFile:[d stringByAppendingPathComponent:@"asked"]
                                                encoding:NSASCIIStringEncoding
                                                   error:NULL];
    return [[asked componentsSeparatedByString:@"\n"] count] - (asked != nil ? 1 : 0);
}

/* Foundation reads the environment once, so the script has to be in the PATH
   when the program starts. */
static void startAgainWithSudo(char **argv)
{
    @autoreleasepool {
        NSString *d = TestFolder();
        NSString *sudo = [d stringByAppendingPathComponent:@"sudo"];
        [kSudo writeToFile:sudo atomically:NO encoding:NSASCIIStringEncoding error:NULL];
        chmod([sudo fileSystemRepresentation], 0755);
        NSString *path = [NSString stringWithFormat:@"%@:%s", d, getenv("PATH")];
        setenv("PATH", [path fileSystemRepresentation], 1);
        setenv("FAKE_SUDO", [d fileSystemRepresentation], 1);
        execv(argv[0], argv);
    }
}

int main(int argc, char **argv)
{
    if (geteuid() == 0 && (setgid(kNobody) != 0 || setuid(kNobody) != 0)) {
        return 1;
    }
    if (getenv("FAKE_SUDO") == NULL) {
        startAgainWithSudo(argv);
        return 1;
    }
    @autoreleasepool {
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *here = [fm currentDirectoryPath];
        NSString *helperPath = [here stringByAppendingPathComponent:@"../Helper/obj/zsync2-update"];
        NSString *fixtures = [here stringByAppendingPathComponent:@"Fixtures"];

        START_SET("updating in a folder of root")
        if (![fm isExecutableFileAtPath:helperPath]) {
            SKIP("build the application first")
        }
        NSString *d = [NSString stringWithUTF8String:getenv("FAKE_SUDO")];
        NSString *locked = [d stringByAppendingPathComponent:@"locked"];
        [fm createDirectoryAtPath:locked withIntermediateDirectories:YES attributes:nil error:NULL];

        NSData *old = [NSData dataWithContentsOfFile:[fixtures stringByAppendingPathComponent:@"App.AppImage"]];
        NSData *new = [NSData dataWithContentsOfFile:[fixtures stringByAppendingPathComponent:@"App-2.AppImage"]];
        /* The control file beside the file it updates, which is then replaced. */
        NSString *file = [locked stringByAppendingPathComponent:@"image.iso"];
        NSString *backup = [file stringByAppendingString:@".zs-old"];
        NSMutableData *plain = [NSMutableData dataWithData:old];
        [plain resetBytesInRange:NSMakeRange(8, 3)];
        [plain writeToFile:file atomically:NO];
        chmod([file fileSystemRepresentation], 04640);
        NSString *control = [NSString
            stringWithContentsOfFile:[fixtures stringByAppendingPathComponent:@"App-2.AppImage.zsync"]
                            encoding:NSISOLatin1StringEncoding
                               error:NULL];
        control = [control stringByReplacingOccurrencesOfString:@"URL: App-2.AppImage"
            withString:[NSString stringWithFormat:@"URL: http://127.0.0.1:%@/App-2.AppImage", kPort]];
        control = [control stringByReplacingOccurrencesOfString:@"Filename: App-2.AppImage"
                                                     withString:@"Filename: image.iso"];
        [[control dataUsingEncoding:NSISOLatin1StringEncoding]
            writeToFile:[file stringByAppendingString:@".zsync"] atomically:NO];
        PASS([AUInstaller canReplaceFileAtPath:file], "a folder of the user needs no password");
        chmod([locked fileSystemRepresentation], 0555);
        PASS(![AUInstaller canReplaceFileAtPath:file], "one that is not writable does");
        NSArray *before = [[fm contentsOfDirectoryAtPath:locked error:NULL]
            sortedArrayUsingSelector:@selector(compare:)];

        NSTask *server = [[[NSTask alloc] init] autorelease];
        NSPipe *out = [NSPipe pipe];
        [server setLaunchPath:@"/usr/bin/env"];
        [server setArguments:@[ @"python3", @"-I", @"range_server.py", fixtures, kPort ]];
        [server setStandardOutput:out];
        [server launch];
        PASS([[[out fileHandleForReading] availableData] length] > 0, "test server runs");

        AUUpdater *(^updaterFor)(NSString *) = ^(NSString *path) {
            AUHelper *helper = [[[AUHelper alloc] initWithPath:helperPath] autorelease];
            return [[[AUUpdater alloc] initWithRequest:[AURequest requestForPath:path error:NULL]
                                                helper:helper] autorelease];
        };
        NSArray *(^entries)(void) = ^{
            return [[fm contentsOfDirectoryAtPath:locked error:NULL]
                sortedArrayUsingSelector:@selector(compare:)];
        };

        /* No password. */
        NSString *deny = [d stringByAppendingPathComponent:@"deny"];
        [fm createFileAtPath:deny contents:nil attributes:nil];
        AUUpdater *u = updaterFor(file);
        __block BOOL downloaded = NO;
        [u setProgressChanged:^(double fraction, long long length) {
            downloaded = YES;
        }];
        PASS([u update] == AUOutcomeFailed && [[u error] code] == AUErrorNotWritable,
             "without the password the update fails");
        PASS(!downloaded, "before anything is downloaded");
        PASS_EQUAL(entries(), before, "and leaves the folder as it was");
        [fm removeItemAtPath:deny error:NULL];

        /* Stopped while the password is asked for. */
        NSString *hang = [d stringByAppendingPathComponent:@"hang"];
        [fm createFileAtPath:hang contents:nil attributes:nil];
        u = updaterFor(file);
        AUUpdater *stopped = u;
        [u setStatusChanged:^(NSString *status) {
            if ([status isEqualToString:NSLocalizedString(@"Waiting for permission...", @"")]) {
                [stopped performSelectorInBackground:@selector(cancel) withObject:nil];
            }
        }];
        PASS([u update] == AUOutcomeFailed && [[u error] code] == AUErrorCanceled,
             "it can be stopped while the password is asked for");
        [u setStatusChanged:nil];
        for (int i = 0; i < 100 && timesAsked(d) < 2; i++) {
            usleep(50000);
        }
        [fm removeItemAtPath:hang error:NULL];

        /* Stopped during the download. */
        u = updaterFor(file);
        stopped = u;
        [u setStatusChanged:^(NSString *status) {
            if ([status isEqualToString:NSLocalizedString(@"Downloading...", @"")]) {
                [stopped cancel];
            }
        }];
        PASS([u update] == AUOutcomeFailed && [[u error] code] == AUErrorCanceled,
             "it can be stopped during the download");
        [u setStatusChanged:nil];
        PASS(becomesReadOnly(locked), "the permission is given back then");
        PASS_EQUAL(entries(), before, "and the folder is as it was");
        PASS_EQUAL([NSData dataWithContentsOfFile:file], plain, "with the old file untouched");

        /* The update. */
        NSUInteger asked = timesAsked(d);
        u = updaterFor(file);
        __block ino_t built = 0;
        __block mode_t builtMode = 0;
        __block BOOL complete = NO;
        [u setStatusChanged:^(NSString *status) {
            if ([status isEqualToString:NSLocalizedString(@"Downloading...", @"")]) {
                built = inodeOf(partIn(locked));
                builtMode = modeOf(partIn(locked));
            } else if ([status isEqualToString:NSLocalizedString(@"Verifying...", @"")]) {
                /* Its last block is cut to length only after that. */
                NSData *part = [NSData dataWithContentsOfFile:partIn(locked)];
                complete = [part length] >= [new length]
                    && [[part subdataWithRange:NSMakeRange(0, [new length])] isEqualToData:new];
            }
        }];
        __block double reached = 0;
        __block BOOL early = NO;
        [u setProgressChanged:^(double fraction, long long length) {
            reached = fraction;
            early = early || (fraction >= 1 && (partIn(locked) != nil || inodeOf(file) != built));
        }];
        AUOutcome outcome = [u update];
        [u setStatusChanged:nil];
        PASS(outcome == AUOutcomeUpdated, "the file is updated");
        if (outcome != AUOutcomeUpdated) {
            NSLog(@"%@ %@", [u error], [[u error] userInfo]);
        }
        PASS(timesAsked(d) == asked + 1, "with one password");
        PASS_EQUAL([NSData dataWithContentsOfFile:file], new, "to the new contents");
        PASS(reached == 1 && !early, "the progress ends only when the file is in place");
        PASS(complete, "nothing is left to copy once it is downloaded");
        PASS(built != 0 && built == inodeOf(file), "the file built during the download is the one in place");
        PASS(builtMode == 0600, "which nobody else could open until it was complete");
        PASS(modeOf(file) == 0640, "with the mode of the old one, but not its set-user-ID bit");
        PASS_EQUAL([u previousPath], backup, "the old one is kept");
        PASS_EQUAL([NSData dataWithContentsOfFile:backup], plain, "unchanged");
        PASS([entries() count] == [before count] + 1, "and nothing else is left");
        PASS(becomesReadOnly(locked), "the permission is given back");

        asked = timesAsked(d);
        /* The new contents name another source, so the control file is chosen. */
        u = updaterFor([file stringByAppendingString:@".zsync"]);
        PASS([u update] == AUOutcomeUpToDate && timesAsked(d) == asked,
             "no password is asked for when there is nothing new");

        /* The program itself: a file cut short, and going back. */
        NSString *source = [d stringByAppendingPathComponent:@"source"];
        [new writeToFile:source atomically:NO];
        NSString *other = [locked stringByAppendingPathComponent:@"other"];
        NSArray *updated = entries();
        AUInstaller *(^installer)(NSString *, long long) = ^(NSString *target, long long length) {
            AUHelper *helper = [[[AUHelper alloc] initWithPath:helperPath] autorelease];
            return [[[AUInstaller alloc] initWithHelper:helper
                                                   path:target
                                           previousName:nil
                                                 length:length
                                                   mode:0644] autorelease];
        };
        NSError *error = nil;
        AUInstaller *i = installer(file, (long long)[new length] + 1);
        PASS([i requestPermission:&error], "permission for a file that will be too short");
        [i close];
        PASS(becomesReadOnly(locked), "the program ends with its input");
        PASS_EQUAL(entries(), updated, "and removes what it had");

        i = installer(file, (long long)[new length] + 1);
        PASS([i requestPermission:&error] && ![i installFile:source error:&error]
                 && [error code] == AUErrorNotWritable,
             "a file that is too short is not installed");
        PASS(becomesReadOnly(locked), "the program ends");
        PASS_EQUAL(entries(), updated, "and removes it");
        PASS_EQUAL([NSData dataWithContentsOfFile:file], new, "the one there stays");

        i = installer(other, (long long)[new length]);
        PASS([i requestPermission:&error] && [i installFile:source error:&error],
             "a file that was not there");
        PASS_EQUAL([NSData dataWithContentsOfFile:other], new, "is installed");
        PASS([i revert] && becomesReadOnly(locked), "and reverted");
        PASS_EQUAL(entries(), updated, "so it is gone again");

        [fm removeItemAtPath:source error:NULL];
        [plain writeToFile:source atomically:NO];
        i = installer(file, (long long)[plain length]);
        PASS([i requestPermission:&error] && [i installFile:source error:&error], "replaced");
        PASS_EQUAL([NSData dataWithContentsOfFile:file], plain, "by other contents");
        PASS([i revert] && becomesReadOnly(locked), "and reverted");
        PASS_EQUAL([NSData dataWithContentsOfFile:file], new, "to those before");

        [server terminate];
        [server waitUntilExit];
        chmod([locked fileSystemRepresentation], 0755);
        [fm removeItemAtPath:d error:NULL];
        END_SET("updating in a folder of root")
    }
    return 0;
}
