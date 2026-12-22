/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import "UGDirectoryService.h"
#import "UGDirectory.h"
#import "UGAccountRules.h"
#import "LWAutoLogin.h"
#import <grp.h>
#import <pwd.h>
#import <sys/stat.h>
#import <unistd.h>

static NSString *const UGDirectoryTool = @"/System/Library/Tools/dscli";
static NSString *const UGAskPass = @"/System/Library/Tools/SudoAskPass";
/* nss_gershwin reads the server's plists through this mount on a
   directory client, and the local ones otherwise; the pane shows what the
   system resolves. */
static NSString *const UGNetworkDirectory = @"/Network/Library/DirectoryServices";
static NSString *const UGLocalDirectory = @"/Local/Library/DirectoryServices";

@implementation UGDirectoryService
{
    NSString *_requester;
    NSDictionary *_userRecords;
    BOOL _isClient;
}

- (instancetype)initWithRequesterName:(NSString *)requester
{
    if ((self = [super init])) {
        _requester = [requester copy];
    }
    return self;
}

- (UGDirectory *)readDirectory:(NSString **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    _isClient = [fm fileExistsAtPath:[UGNetworkDirectory stringByAppendingPathComponent:@"Users.plist"]];
    NSString *dir = _isClient ? UGNetworkDirectory : UGLocalDirectory;
    NSDictionary *users = [NSDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:@"Users.plist"]];
    NSDictionary *groups = [NSDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:@"Groups.plist"]];
    if (users == nil || groups == nil) {
        if (error != NULL) {
            *error = [NSString stringWithFormat:UGLocalized(@"The accounts in %@ cannot be read."), dir];
        }
        _userRecords = nil;
        return nil;
    }
    _userRecords = users;
    return [UGDirectory directoryWithUserRecords:users groupRecords:groups];
}

/* The same choice as LoginWindow: a configured autoLoginUser wins, an
   unsafe LoginWindow.plist turns automatic login off, else the rule of
   LWAutoLogin.h. */
- (NSString *)automaticLoginUser
{
    NSArray *libraries = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSLocalDomainMask, NO);
    NSString *library = [libraries count] > 0 ? [libraries objectAtIndex:0] : @"/Library";
    NSString *path = [library stringByAppendingPathComponent:@"Preferences/LoginWindow.plist"];
    struct stat st;
    if (stat([path fileSystemRepresentation], &st) == 0) {
        if (st.st_uid != 0 || (st.st_mode & (S_IWGRP | S_IWOTH)) != 0) {
            return nil;
        }
        id configured = [[NSDictionary dictionaryWithContentsOfFile:path] objectForKey:@"autoLoginUser"];
        if ([configured isKindOfClass:[NSString class]] && [configured length] > 0) {
            return getpwnam([configured UTF8String]) != NULL ? configured : nil;
        }
    }
    if (_isClient) {
        return nil;
    }
    NSString *fstab = [NSString stringWithContentsOfFile:@"/etc/fstab" encoding:NSUTF8StringEncoding error:NULL];
    if (fstab != nil && LWFstabJoinsDirectory(fstab)) {
        return nil;
    }
    return LWRuleAutoLoginUser(_userRecords);
}

- (BOOL)systemHasName:(NSString *)name
{
    const char *cname = [name UTF8String];
    return getpwnam(cname) != NULL || getgrnam(cname) != NULL;
}

- (NSArray *)systemGroupsOfUser:(NSString *)name
{
    struct passwd *pw = getpwnam([name UTF8String]);
    if (pw == NULL) {
        return @[];
    }
    int count = 64;
    gid_t gid = pw->pw_gid;
    NSMutableData *buffer = nil;
    /* getgrouplist says how many it needs when the buffer is too small.
       The BSDs declare the list as int, Linux as gid_t; both are 32 bit. */
    for (int attempt = 0; attempt < 2; attempt++) {
        buffer = [NSMutableData dataWithLength:(NSUInteger)count * sizeof(gid_t)];
        int n = count;
        if (getgrouplist([name UTF8String], gid, (void *)[buffer mutableBytes], &n) >= 0) {
            count = n;
            break;
        }
        count = n > count ? n : count * 4;
        buffer = nil;
    }
    NSMutableArray *names = [NSMutableArray array];
    const gid_t *gids = [buffer bytes];
    for (int i = 0; buffer != nil && i < count; i++) {
        struct group *gr = getgrgid(gids[i]);
        if (gr != NULL) {
            [names addObject:[NSString stringWithUTF8String:gr->gr_name]];
        }
    }
    return names;
}

- (NSString *)homeFolderOfUser:(NSString *)name
{
    return [(_isClient ? @"/Network/Users" : @"/Local/Users") stringByAppendingPathComponent:name];
}

#pragma mark - Running as root

/* sudoOptions go to sudo only: -v (unlocking) refuses -E. */
- (NSTask *)taskRunningAsRoot:(NSArray *)command sudoOptions:(NSArray *)sudoOptions
{
    NSTask *task = [[NSTask alloc] init];
    if (getuid() == 0) {
        [task setLaunchPath:[command objectAtIndex:0]];
        [task setArguments:[command subarrayWithRange:NSMakeRange(1, [command count] - 1)]];
    } else {
        /* sudo is in /usr/bin on Linux and /usr/local/bin on the BSDs.
           SudoAskPass runs with our environment, so ASKPASS_REQUESTER
           names us in its panel. */
        [task setLaunchPath:@"/usr/bin/env"];
        NSArray *sudo = [@[ @"sudo", @"-A" ] arrayByAddingObjectsFromArray:sudoOptions];
        [task setArguments:[sudo arrayByAddingObjectsFromArray:command]];
        NSMutableDictionary *env = [[[NSProcessInfo processInfo] environment] mutableCopy];
        [env setObject:UGAskPass forKey:@"SUDO_ASKPASS"];
        [env setObject:_requester forKey:@"ASKPASS_REQUESTER"];
        [task setEnvironment:env];
    }
    return task;
}

- (void)run:(NSArray *)command
sudoOptions:(NSArray *)sudoOptions
      input:(NSString *)input
 completion:(void (^)(int status, NSString *output))completion
{
    NSTask *task = [self taskRunningAsRoot:command sudoOptions:sudoOptions];
    NSPipe *inPipe = [NSPipe pipe];
    NSPipe *errPipe = [NSPipe pipe];
    [task setStandardInput:inPipe];
    [task setStandardOutput:[NSFileHandle fileHandleWithNullDevice]];
    [task setStandardError:errPipe];

    __block id observer = nil;
    observer = [[NSNotificationCenter defaultCenter]
        addObserverForName:NSTaskDidTerminateNotification
                    object:task
                     queue:nil
                usingBlock:^(NSNotification *note) {
            [[NSNotificationCenter defaultCenter] removeObserver:observer];
            observer = nil;
            NSData *data = [[errPipe fileHandleForReading] readDataToEndOfFile];
            NSString *output = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            completion([task terminationStatus],
                       [output stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]);
        }];
    @try {
        [task launch];
    } @catch (NSException *exception) {
        [[NSNotificationCenter defaultCenter] removeObserver:observer];
        observer = nil;
        completion(-1, [exception reason]);
        return;
    }
    NSFileHandle *writer = [inPipe fileHandleForWriting];
    if (input != nil) {
        [writer writeData:[[input stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]];
    }
    [writer closeFile];
}

- (void)unlock:(UGCompletion)completion
{
    if (getuid() == 0) {
        completion(nil);
        return;
    }
    [self run:@[] sudoOptions:@[ @"-v" ] input:nil completion:^(int status, NSString *output) {
        completion(status == 0 ? nil
            : UGLocalized(@"The lock stays closed: authentication as an administrator failed."));
    }];
}

- (void)lock
{
    if (getuid() == 0) {
        return;
    }
    /* -k needs no password, so it never brings up the password panel. */
    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:@"/usr/bin/env"];
    [task setArguments:@[ @"sudo", @"-k" ]];
    [task setStandardOutput:[NSFileHandle fileHandleWithNullDevice]];
    [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
    @try {
        [task launch];
    } @catch (NSException *exception) {
        NSLog(@"Users: sudo -k failed: %@", [exception reason]);
    }
}

- (void)runDirectoryTool:(NSArray *)arguments input:(NSString *)input completion:(UGCompletion)completion
{
    /* -E keeps the GNUstep environment dscli needs to start. */
    [self run:[@[ UGDirectoryTool ] arrayByAddingObjectsFromArray:arguments]
  sudoOptions:@[ @"-E" ]
        input:input
   completion:^(int status, NSString *output) {
        if (status == 0) {
            completion(nil);
        } else {
            completion([output length] > 0 ? output
                : [NSString stringWithFormat:UGLocalized(@"dscli failed with status %d."), status]);
        }
    }];
}

@end
