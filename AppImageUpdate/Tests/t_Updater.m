/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "AUError.h"
#import "AUHelper.h"
#import "AURequest.h"
#import "AUUpdater.h"
#import "TestELF.h"
#include <sys/stat.h>

/* The port the fixtures' update information names. */
static NSString *const kPort = @"47123";

static NSTask *startServer(NSString *root)
{
    NSTask *server = [[NSTask alloc] init];
    NSPipe *out = [NSPipe pipe];
    [server setLaunchPath:@"/usr/bin/env"];
    [server setArguments:@[ @"python3", @"-I", @"range_server.py", root, kPort ]];
    [server setStandardOutput:out];
    [server launch];
    /* The server prints its port once it listens. */
    if ([[[out fileHandleForReading] availableData] length] == 0) {
        return nil;
    }
    return server;
}

static unsigned modeOf(NSString *path)
{
    struct stat s;
    return stat([path fileSystemRepresentation], &s) == 0 ? (s.st_mode & 0777) : 0;
}

int main(void)
{
    @autoreleasepool {
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *here = [fm currentDirectoryPath];
        NSString *helperPath = [here stringByAppendingPathComponent:@"../Helper/obj/zsync2-update"];
        NSString *fixtures = [here stringByAppendingPathComponent:@"Fixtures"];

        START_SET("updating")
        if (![fm isExecutableFileAtPath:helperPath]) {
            SKIP("build the application first")
        }
        NSString *d = TestFolder();
        NSString *www = [d stringByAppendingPathComponent:@"www"];
        NSString *local = [d stringByAppendingPathComponent:@"local"];
        [fm createDirectoryAtPath:www withIntermediateDirectories:YES attributes:nil error:NULL];
        [fm createDirectoryAtPath:local withIntermediateDirectories:YES attributes:nil error:NULL];
        for (NSString *name in @[ @"App-2.AppImage", @"App-2.AppImage.zsync" ]) {
            [fm copyItemAtPath:[fixtures stringByAppendingPathComponent:name]
                        toPath:[www stringByAppendingPathComponent:name]
                         error:NULL];
        }
        NSString *app = [local stringByAppendingPathComponent:@"App.AppImage"];
        NSString *updated = [local stringByAppendingPathComponent:@"App-2.AppImage"];
        NSData *old = [NSData dataWithContentsOfFile:[fixtures stringByAppendingPathComponent:@"App.AppImage"]];
        NSData *new = [NSData dataWithContentsOfFile:[fixtures stringByAppendingPathComponent:@"App-2.AppImage"]];
        [old writeToFile:app atomically:NO];
        chmod([app fileSystemRepresentation], 0755);
        NSTask *server = startServer(www);
        PASS(server != nil, "test server runs");

        AUUpdater *(^updater)(NSString *) = ^(NSString *path) {
            NSError *error = nil;
            AURequest *request = [AURequest requestForPath:path error:&error];
            return [[[AUUpdater alloc] initWithRequest:request
                                                helper:[[[AUHelper alloc] initWithPath:helperPath] autorelease]] autorelease];
        };

        __block double reached = 0;
        AUUpdater *u = updater(app);
        [u setProgressChanged:^(double fraction, long long length) {
            reached = fraction;
        }];
        NSMutableArray *said = [NSMutableArray array];
        [u setStatusChanged:^(NSString *status) {
            [said addObject:status];
        }];
        AUOutcome outcome = [u update];
        PASS(outcome == AUOutcomeUpdated, "an AppImage is updated from its update information");
        if (outcome != AUOutcomeUpdated) {
            NSLog(@"%@ %@", [u error], [[u error] userInfo]);
        }
        PASS(reached > 0.5, "progress is reported");
        NSUInteger reading = [said indexOfObject:@"Looking for parts to reuse..."];
        NSUInteger loading = [said indexOfObject:@"Downloading..."];
        NSUInteger verifying = [said indexOfObject:@"Verifying..."];
        PASS(reading != NSNotFound && loading != NSNotFound && verifying != NSNotFound
                 && reading < loading && loading < verifying,
             "each stage is said in turn: %s", [[said description] UTF8String]);
        PASS_EQUAL([u resultPath], updated, "under the new name");
        PASS_EQUAL([NSData dataWithContentsOfFile:updated], new, "with the new contents");
        PASS((modeOf(updated) & 0111) != 0, "and can be run");
        PASS_EQUAL([u previousPath], app, "the old one is still there");
        PASS_EQUAL([NSData dataWithContentsOfFile:app], old, "unchanged");

        u = updater(updated);
        PASS([u update] == AUOutcomeUpToDate, "the newest version is up to date");
        u = updater(app);
        PASS([u update] == AUOutcomeUpToDate, "also when the new one is beside the old");

        u = updater(app);
        [fm removeItemAtPath:updated error:NULL];
        PASS([u update] == AUOutcomeUpdated, "updated again");
        PASS([u revert] && ![fm fileExistsAtPath:updated] && [fm fileExistsAtPath:app],
             "reverting removes the new file");

        /* The same file name: the old one becomes .zs-old and can come back. */
        [new writeToFile:updated atomically:NO];
        NSMutableData *stale = [NSMutableData dataWithData:new];
        [stale resetBytesInRange:NSMakeRange(10000, 100)];
        [stale writeToFile:updated atomically:NO];
        u = updater(updated);
        PASS([u update] == AUOutcomeUpdated, "a file of the same name is replaced");
        PASS_EQUAL([u previousPath], [updated stringByAppendingString:@".zs-old"], "backup");
        PASS([u revert], "reverted");
        PASS_EQUAL([NSData dataWithContentsOfFile:updated], stale, "the old contents are back");

        /* A .zsync beside a file without update information. */
        NSString *plain = [local stringByAppendingPathComponent:@"plain.bin"];
        /* Not an AppImage, or its update information would win. */
        NSMutableData *unmarked = [NSMutableData dataWithData:old];
        [unmarked resetBytesInRange:NSMakeRange(8, 3)];
        [unmarked writeToFile:plain atomically:NO];
        NSString *control = [NSString stringWithContentsOfFile:[fixtures stringByAppendingPathComponent:@"App-2.AppImage.zsync"]
                                                       encoding:NSISOLatin1StringEncoding
                                                          error:NULL];
        NSString *absolute = [NSString stringWithFormat:@"URL: http://127.0.0.1:%@/App-2.AppImage", kPort];
        control = [control stringByReplacingOccurrencesOfString:@"URL: App-2.AppImage" withString:absolute];
        control = [control stringByReplacingOccurrencesOfString:@"Filename: App-2.AppImage"
                                                     withString:@"Filename: plain.bin"];
        [[control dataUsingEncoding:NSISOLatin1StringEncoding]
            writeToFile:[plain stringByAppendingString:@".zsync"] atomically:NO];
        u = updater(plain);
        outcome = [u update];
        PASS(outcome == AUOutcomeUpdated, "a .zsync beside the file updates it");
        PASS_EQUAL([NSData dataWithContentsOfFile:plain], new, "to the new contents");

        /* GitHub signs the address it redirects to for one method. */
        [fm removeItemAtPath:[plain stringByAppendingString:@".zs-old"] error:NULL];
        [unmarked writeToFile:plain atomically:NO];
        control = [control stringByReplacingOccurrencesOfString:@"/App-2.AppImage"
                                                     withString:@"/release/App-2.AppImage"];
        [[control dataUsingEncoding:NSISOLatin1StringEncoding]
            writeToFile:[plain stringByAppendingString:@".zsync"] atomically:NO];
        u = updater(plain);
        PASS([u update] == AUOutcomeUpdated, "a redirection to a signed address is followed");
        PASS_EQUAL([NSData dataWithContentsOfFile:plain], new, "to the new contents, too");

        /* Errors leave everything as it was. */
        [old writeToFile:app atomically:NO];
        [fm removeItemAtPath:updated error:NULL];
        [fm removeItemAtPath:[www stringByAppendingPathComponent:@"App-2.AppImage"] error:NULL];
        u = updater(app);
        PASS([u update] == AUOutcomeFailed && [[u error] code] == AUErrorDownload,
             "a missing file on the server fails");
        PASS_EQUAL([NSData dataWithContentsOfFile:app], old, "and changes nothing");
        [fm removeItemAtPath:[www stringByAppendingPathComponent:@"App-2.AppImage.zsync"] error:NULL];
        u = updater(app);
        PASS([u update] == AUOutcomeFailed && [[u error] code] == AUErrorServer,
             "a missing .zsync file fails");
        u = updater(app);
        [u cancel];
        PASS([u update] == AUOutcomeFailed && [[u error] code] == AUErrorCanceled, "canceled");

        [server terminate];
        [server waitUntilExit];
        u = updater(app);
        PASS([u update] == AUOutcomeFailed && [[u error] code] == AUErrorNetwork,
             "an unreachable server fails");
        [fm removeItemAtPath:d error:NULL];
        END_SET("updating")
    }
    return 0;
}
