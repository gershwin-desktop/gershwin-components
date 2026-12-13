/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import "EnergyDisplaySleepFollower.h"
#import <dispatch/dispatch.h>

/* Installed with this library, on NextBSD only (see display-status.c). */
static NSString *const kHelperName = @"gershwin-display-status";

@implementation EnergyDisplaySleepFollower
{
    NSString *_xsetPath;
    NSTask *_helper;
    NSFileHandle *_helperOutput;
    /* Kept open for the helper's lifetime: it exits when this closes,
       which is also what happens when this process dies. */
    NSFileHandle *_helperInput;
    NSMutableData *_pending;
}

+ (instancetype)sharedFollower
{
    static EnergyDisplaySleepFollower *shared = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        shared = [[EnergyDisplaySleepFollower alloc] init];
    });
    return shared;
}

- (BOOL)runXset:(NSArray *)arguments
{
    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:_xsetPath];
    [task setArguments:arguments];
    @try {
        [task launch];
    } @catch (NSException *e) {
        NSLog(@"EnergyDisplaySleepFollower: could not run xset: %@", [e reason]);
        return NO;
    }
    [task waitUntilExit];
    if ([task terminationStatus] != 0) {
        NSLog(@"EnergyDisplaySleepFollower: xset %@ exited with %d",
              [arguments componentsJoinedByString:@" "], [task terminationStatus]);
        return NO;
    }
    return YES;
}

- (void)helperWrote:(NSNotification *)notification
{
    NSData *data = [[notification userInfo] objectForKey:NSFileHandleNotificationDataItem];
    if ([data length] == 0) {
        NSLog(@"EnergyDisplaySleepFollower: %@ exited, no longer following powerd", kHelperName);
        [[NSNotificationCenter defaultCenter] removeObserver:self];
        _helperOutput = nil;
        return;
    }
    [_pending appendData:data];
    NSString *text = [[NSString alloc] initWithData:_pending encoding:NSUTF8StringEncoding];
    NSRange lastNewline = [text rangeOfString:@"\n" options:NSBackwardsSearch];
    if (lastNewline.location != NSNotFound) {
        /* Several changes may arrive at once; only the latest state counts. */
        NSArray *lines = [[text substringToIndex:lastNewline.location]
                             componentsSeparatedByString:@"\n"];
        BOOL on = ![[lines lastObject] isEqualToString:@"0"];
        [self runXset:@[@"dpms", @"force", on ? @"on" : @"off"]];
        _pending = [[[text substringFromIndex:NSMaxRange(lastNewline)]
                        dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
    }
    [_helperOutput readInBackgroundAndNotify];
}

- (BOOL)start
{
    if (_helper != nil) {
        return YES;
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *helperPath = nil;
    for (NSString *dir in NSSearchPathForDirectoriesInDomains(GSToolsDirectory,
                                                              NSSystemDomainMask, YES)) {
        NSString *path = [dir stringByAppendingPathComponent:kHelperName];
        if ([fm isExecutableFileAtPath:path]) {
            helperPath = path;
            break;
        }
    }
    if (helperPath == nil) {
        NSLog(@"EnergyDisplaySleepFollower: %@ is not installed, cannot follow powerd", kHelperName);
        return NO;
    }
    for (NSString *path in @[@"/usr/local/bin/xset", @"/usr/X11R6/bin/xset", @"/usr/bin/xset"]) {
        if ([fm isExecutableFileAtPath:path]) {
            _xsetPath = path;
            break;
        }
    }
    if (_xsetPath == nil) {
        NSLog(@"EnergyDisplaySleepFollower: no xset installed, cannot switch the display");
        return NO;
    }

    /* DPMS stays enabled, since forcing a level needs it, but with no
       timeouts of its own: a second timer would blank the screen at X's
       default ten minutes whatever displaysleep the user chose. */
    if (![self runXset:@[@"dpms", @"0", @"0", @"0"]] || ![self runXset:@[@"+dpms"]]) {
        return NO;
    }

    NSPipe *output = [NSPipe pipe];
    NSPipe *input = [NSPipe pipe];
    NSTask *helper = [[NSTask alloc] init];
    [helper setLaunchPath:helperPath];
    [helper setStandardOutput:output];
    [helper setStandardInput:input];
    @try {
        [helper launch];
    } @catch (NSException *e) {
        NSLog(@"EnergyDisplaySleepFollower: could not run %@: %@", helperPath, [e reason]);
        return NO;
    }
    _helper = helper;
    _helperInput = [input fileHandleForWriting];
    _helperOutput = [output fileHandleForReading];
    _pending = [NSMutableData data];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(helperWrote:)
                                                 name:NSFileHandleReadCompletionNotification
                                               object:_helperOutput];
    [_helperOutput readInBackgroundAndNotify];
    return YES;
}

@end
