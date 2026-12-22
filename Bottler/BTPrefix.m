/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTPrefix.h"
#import "BTRegistryText.h"

#include <errno.h>
#include <fcntl.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

NSString * const BTPrefixErrorDomain = @"io.github.gershwin-desktop.Bottler.Prefix";

static BOOL fail(NSError **error, NSString *text)
{
    if (error != NULL) {
        *error = [NSError errorWithDomain:BTPrefixErrorDomain
                                     code:1
                                 userInfo:@{NSLocalizedDescriptionKey: text}];
    }
    return NO;
}

static BOOL isLink(NSString *path)
{
    struct stat info;
    return lstat([path fileSystemRepresentation], &info) == 0 && S_ISLNK(info.st_mode);
}

@implementation BTPrefix

@synthesize directory = _directory;
@synthesize wineDirectory = _wineDirectory;

- (id)initWithDirectory:(NSString *)directory wineDirectory:(NSString *)wineDirectory
{
    self = [super init];
    if (self != nil) {
        _directory = [directory copy];
        _wineDirectory = [wineDirectory copy];
    }
    return self;
}

- (void)dealloc
{
    [_directory release];
    [_wineDirectory release];
    [super dealloc];
}

- (NSString *)winePath
{
    return [_wineDirectory stringByAppendingPathComponent:@"bin/wine"];
}

- (NSString *)wineServerPath
{
    return [_wineDirectory stringByAppendingPathComponent:@"bin/wineserver"];
}

- (NSString *)drive
{
    return [_directory stringByAppendingPathComponent:@"drive_c"];
}

#pragma mark - Processes

- (NSDictionary *)environmentWithBase:(NSDictionary *)base
{
    NSMutableDictionary *environment = [NSMutableDictionary dictionaryWithDictionary:base];
    [environment setObject:_directory forKey:@"WINEPREFIX"];
    [environment setObject:[self winePath] forKey:@"WINELOADER"];
    [environment setObject:[self wineServerPath] forKey:@"WINESERVER"];
    /* Another Wine's settings from the person's shell must not reach this one. */
    [environment removeObjectForKey:@"WINEDLLPATH"];
    [environment removeObjectForKey:@"WINEARCH"];
    /* Bottler writes the application; Wine's menu builder would add entries
       for it to the desktop a second time. */
    [environment setObject:@"winemenubuilder.exe=d" forKey:@"WINEDLLOVERRIDES"];
    if ([environment objectForKey:@"WINEDEBUG"] == nil) {
        [environment setObject:@"-all" forKey:@"WINEDEBUG"];
    }
    /* The first of these that is set is the one in effect.  Without UTF-8,
       programs fail on file names outside ASCII. */
    NSString *locale = nil;
    for (NSString *name in @[@"LC_ALL", @"LC_CTYPE", @"LANG"]) {
        if ([locale length] == 0) {
            locale = [[base objectForKey:name] uppercaseString];
        }
    }
    if ([locale rangeOfString:@"UTF-8"].length == 0 && [locale rangeOfString:@"UTF8"].length == 0) {
        [environment setObject:@"C.UTF-8" forKey:@"LC_ALL"];
    }
    return environment;
}

- (BOOL)isRunning
{
    /* Wine's server holds this lock for as long as it runs. */
    struct stat info;
    if (stat([_directory fileSystemRepresentation], &info) != 0) {
        return NO;
    }
    char path[128];
    snprintf(path, sizeof(path), "/tmp/.wine-%u/server-%llx-%llx/lock", (unsigned)getuid(),
             (unsigned long long)info.st_dev, (unsigned long long)info.st_ino);
    int file = open(path, O_RDONLY | O_CLOEXEC);
    if (file < 0) {
        return NO;
    }
    struct flock lock;
    memset(&lock, 0, sizeof(lock));
    lock.l_type = F_RDLCK;
    lock.l_whence = SEEK_SET;
    lock.l_len = 1;
    BOOL held = fcntl(file, F_GETLK, &lock) == 0 && lock.l_type != F_UNLCK;
    close(file);
    return held;
}

- (void)stop
{
    NSTask *task = [[[NSTask alloc] init] autorelease];
    [task setLaunchPath:[self wineServerPath]];
    [task setArguments:@[@"-k"]];
    [task setEnvironment:[self environmentWithBase:[[NSProcessInfo processInfo] environment]]];
    [task launch];
    [task waitUntilExit];
}

#pragma mark - Paths

- (NSString *)windowsPathForPath:(NSString *)path
{
    NSString *full = [path isAbsolutePath] ? path
        : [[[NSFileManager defaultManager] currentDirectoryPath] stringByAppendingPathComponent:path];
    NSString *drive = [[self drive] stringByAppendingString:@"/"];
    NSString *rest = [full hasPrefix:drive]
        ? [@"C:/" stringByAppendingString:[full substringFromIndex:[drive length]]]
        : [@"Z:" stringByAppendingString:full];
    return [rest stringByReplacingOccurrencesOfString:@"/" withString:@"\\"];
}

- (NSString *)pathForWindowsPath:(NSString *)windowsPath
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *path = nil;
    if ([windowsPath length] < 3 || [windowsPath characterAtIndex:1] != ':') {
        return nil;
    }
    unichar letter = [[windowsPath uppercaseString] characterAtIndex:0];
    if (letter == 'C') {
        path = [self drive];
    } else if (letter == 'Z') {
        path = @"/";
    } else {
        return nil;
    }
    NSString *rest = [[windowsPath substringFromIndex:2] stringByReplacingOccurrencesOfString:@"\\"
                                                                                  withString:@"/"];
    for (NSString *part in [rest componentsSeparatedByString:@"/"]) {
        if ([part length] == 0 || [part isEqual:@"."]) {
            continue;
        }
        NSString *next = [path stringByAppendingPathComponent:part];
        if (![fm fileExistsAtPath:next]) {
            next = nil;
            for (NSString *name in [fm contentsOfDirectoryAtPath:path error:NULL]) {
                if ([name caseInsensitiveCompare:part] == NSOrderedSame) {
                    next = [path stringByAppendingPathComponent:name];
                    break;
                }
            }
        }
        if (next == nil) {
            return nil;
        }
        path = next;
    }
    return path;
}

#pragma mark - Settings

- (BOOL)setDotsPerInch:(unsigned int)dotsPerInch error:(NSError **)error
{
    NSString *path = [_directory stringByAppendingPathComponent:@"user.reg"];
    NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:error];
    if (text == nil) {
        return NO;
    }
    NSString *changed = [BTRegistryText text:text
                             bySettingNumber:dotsPerInch
                                     forName:@"LogPixels"
                                         key:@"Control Panel\\Desktop"];
    return [changed isEqual:text]
        || [changed writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:error];
}

+ (NSDictionary *)personalFolders
{
    NSMutableDictionary *folders = [NSMutableDictionary dictionary];
    NSDictionary *kinds = @{ @"Desktop": @(NSDesktopDirectory), @"Documents": @(NSDocumentDirectory),
                             @"Downloads": @(NSDownloadsDirectory), @"Music": @(NSMusicDirectory),
                             @"Pictures": @(NSPicturesDirectory), @"Videos": @(NSMoviesDirectory) };
    for (NSString *name in kinds) {
        NSArray *paths = NSSearchPathForDirectoriesInDomains([[kinds objectForKey:name] unsignedIntegerValue],
                                                             NSUserDomainMask, YES);
        if ([paths count] > 0) {
            [folders setObject:[paths objectAtIndex:0] forKey:name];
        }
    }
    return folders;
}

/* What an installer left in one of the folders: shortcuts are of no use
   outside Windows, everything else belongs to the person now. */
- (BOOL)emptyFolder:(NSString *)folder into:(NSString *)personal error:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *name in [fm contentsOfDirectoryAtPath:folder error:NULL]) {
        NSString *path = [folder stringByAppendingPathComponent:name];
        if ([[[name pathExtension] lowercaseString] isEqual:@"lnk"]
            || [[name lowercaseString] isEqual:@"desktop.ini"]) {
            continue;
        }
        NSString *target = [personal stringByAppendingPathComponent:name];
        if ([fm fileExistsAtPath:target]) {
            return fail(error, [NSString stringWithFormat:
                NSLocalizedString(@"\"%@\" already exists.", @"Error with a path"), target]);
        }
        if (![fm moveItemAtPath:path toPath:target error:error]) {
            return NO;
        }
    }
    return [fm removeItemAtPath:folder error:error];
}

- (BOOL)linkPersonalFolders:(NSDictionary *)pathsByName error:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *users = [[self drive] stringByAppendingPathComponent:@"users"];
    NSString *home = [users stringByAppendingPathComponent:NSUserName()];
    if (![fm fileExistsAtPath:home]) {
        return fail(error, [NSString stringWithFormat:
            NSLocalizedString(@"The folder \"%@\" is missing.", @"Error with a path"), home]);
    }
    for (NSString *name in pathsByName) {
        NSString *personal = [pathsByName objectForKey:name];
        NSString *folder = [home stringByAppendingPathComponent:name];
        if (![fm createDirectoryAtPath:personal withIntermediateDirectories:YES attributes:nil error:error]) {
            return NO;
        }
        if (isLink(folder)) {
            /* Wine made it, and not to a place of ours to choose. */
            if (![fm removeItemAtPath:folder error:error]) {
                return NO;
            }
        } else if ([fm fileExistsAtPath:folder] && ![self emptyFolder:folder into:personal error:error]) {
            return NO;
        }
        if (symlink([personal fileSystemRepresentation], [folder fileSystemRepresentation]) != 0) {
            return fail(error, [NSString stringWithFormat:
                NSLocalizedString(@"The folder \"%@\" could not be linked: %s.", @"Error with a path and the reason"),
                folder, strerror(errno)]);
        }
    }
    return YES;
}

@end
