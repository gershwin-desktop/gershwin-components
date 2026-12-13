/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

/* On NextBSD, SettingsHelper makes root-only changes (the sound output,
 * the time zone, ...) only for processes in the console session, which it
 * reads from /var/run/loginwindow/<uid>.session. LoginWindow writes that
 * record at login and removes it at logout. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "../LWConsoleSession.m"

/* gnustep-2.0 makes short @"" literals tagged objects: one long literal
   keeps the constant string section the runtime links against. */
static NSString *const suiteName = @"console session record";

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];
    char text[512];

    NSLog(@"%@", suiteName);

    START_SET("the record's text")
    PASS(LWConsoleSessionFormat(text, sizeof(text), "ed88c33f", "admin",
                                5000, 232, 8926531LL, NULL, 0) > 0,
         "a record fits");
    PASS(strcmp(text, "boot ed88c33f\n"
                      "user admin\n"
                      "uid 5000\n"
                      "sid 232\n"
                      "pid 232 8926531\n") == 0,
         "boot, user, uid, the leader's session and its start, as SettingsHelper reads them");
    PASS(LWConsoleSessionFormat(text, 16, "ed88c33f", "admin",
                                5000, 232, 8926531LL, NULL, 0) == -1,
         "a record that does not fit is refused, not cut off");
    PASS(LWConsoleSessionFormat(text, sizeof(text), "ed88c33f", "ad min",
                                5000, 232, 1LL, NULL, 0) == -1,
         "a user name SettingsHelper would read only in part is refused");
    LWConsoleSessionMember launchd = { 253, 9601234LL };
    PASS(LWConsoleSessionFormat(text, sizeof(text), "ed88c33f", "admin",
                                5000, 243, 9535441LL, &launchd, 1) > 0
         && strcmp(text, "boot ed88c33f\n"
                         "user admin\n"
                         "uid 5000\n"
                         "sid 243\n"
                         "pid 243 9535441\n"
                         "pid 253 9601234\n") == 0,
         "a member outside the leader's session (the user's launchd) is listed with its start");
    END_SET("the record's text")

#if defined(__FreeBSD__)
    unsigned char bootID[64];
    size_t bootLength = sizeof(bootID);
    BOOL hasBootID = sysctlbyname("kern.boot_id", bootID, &bootLength, NULL, 0) == 0;
#else
    BOOL hasBootID = NO;
#endif
    if (hasBootID) {
    START_SET("writing and removing it")
    char dir[] = "/tmp/t_ConsoleSession.XXXXXX";
    PASS(mkdtemp(dir) != NULL, "a folder for the record");
    NSString *records = [NSString stringWithFormat:@"%s/loginwindow", dir];
    NSString *record = [records stringByAppendingPathComponent:@"5000.session"];
    pid_t parent = getppid();
    PASS(LWConsoleSessionWrite([records fileSystemRepresentation], "admin",
                               5000, getpid(), &parent, 1) == 0,
         "the record is written, its folder made");
    NSString *written = [NSString stringWithContentsOfFile:record
                                                  encoding:NSUTF8StringEncoding
                                                     error:NULL];
    NSString *leader = [NSString stringWithFormat:@"\nsid %d\npid %d ", getpid(), getpid()];
    PASS([written hasPrefix:@"boot "]
         && [written rangeOfString:leader].location != NSNotFound,
         "it names this boot and the leader with its start");
    NSString *member = [NSString stringWithFormat:@"\npid %d ", parent];
    PASS([written rangeOfString:member].location != NSNotFound,
         "and lists the other member with its start");
    pid_t gone = 99999;
    PASS(LWConsoleSessionWrite([records fileSystemRepresentation], "admin",
                               5000, getpid(), &gone, 1) == -1,
         "a member that is not running is refused, not written without its start");
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:record
                                                                           error:NULL];
    PASS(([attrs filePosixPermissions] & 022) == 0,
         "nobody else may write it, or SettingsHelper ignores it");
    PASS(LWConsoleSessionRemove([records fileSystemRepresentation], 5000) == 0
         && ![[NSFileManager defaultManager] fileExistsAtPath:record],
         "the record is removed at logout");
    PASS(LWConsoleSessionRemove([records fileSystemRepresentation], 5000) == 0,
         "removing it again is no error");
    [[NSFileManager defaultManager] removeItemAtPath:[NSString stringWithUTF8String:dir]
                                               error:NULL];
    END_SET("writing and removing it")
    } else {
    START_SET("systems without a boot identity")
    errno = 0;
    PASS(LWConsoleSessionWrite("/nonexistent", "admin", 5000, getpid(), NULL, 0) == -1
         && errno == ENOTSUP,
         "without kern.boot_id (NextBSD has it) nothing is written");
    END_SET("systems without a boot identity")
    }

    [arp release];
    return 0;
}
