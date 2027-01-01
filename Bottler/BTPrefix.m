/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTPrefix.h"
#import "BTLog.h"
#import "BTRegistryText.h"
#import "BTWineLinks.h"

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include <limits.h>
#include <math.h>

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

BOOL BTPrefixFailAt(NSError **error, const char *path)
{
    return fail(error, [NSString stringWithFormat:
        NSLocalizedString(@"\"%s\" cannot be used: %s.", @"Error with a path and the reason"), path, strerror(errno)]);
}

/* YES when the link is there and leads to the target. */
static BOOL makeLink(const char *target, const char *path)
{
    char present[PATH_MAX];
    ssize_t length = readlink(path, present, sizeof(present) - 1);
    if (length >= 0) {
        present[length] = '\0';
        if (strcmp(present, target) == 0) {
            return YES;
        }
        if (unlink(path) != 0) {
            return NO;
        }
    }
    return symlink(target, path) == 0;
}

/* A folder in a place where everybody may write: it has to be this person's. */
static BOOL makePrivateFolder(const char *path)
{
    struct stat info;
    if (mkdir(path, 0700) != 0 && errno != EEXIST) {
        return NO;
    }
    if (lstat(path, &info) != 0) {
        return NO;
    }
    if (!S_ISDIR(info.st_mode) || info.st_uid != getuid() || (info.st_mode & 022) != 0) {
        errno = EACCES;
        return NO;
    }
    return YES;
}

/* The folder with the drives as Wine makes it; holds nothing but links. */
static BOOL removeFolderOfLinks(const char *path)
{
    DIR *folder = opendir(path);
    if (folder == NULL) {
        return errno == ENOENT;
    }
    struct dirent *entry = NULL;
    while ((entry = readdir(folder)) != NULL) {
        if (strcmp(entry->d_name, ".") != 0 && strcmp(entry->d_name, "..") != 0) {
            unlinkat(dirfd(folder), entry->d_name, 0);
        }
    }
    closedir(folder);
    return rmdir(path) == 0;
}

@implementation BTPrefix

@synthesize directory = _directory;
@synthesize wineDirectory = _wineDirectory;
@synthesize hiddenLibraries = _hiddenLibraries;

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
    [_hiddenLibraries release];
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

- (NSString *)writableDirectory
{
    return _directory;
}

- (NSString *)userName
{
    return NSUserName();
}

- (NSString *)drive
{
    return [[self writableDirectory] stringByAppendingPathComponent:@"drive_c"];
}

- (NSArray *)driveFolders
{
    return @[[self drive]];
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
    /* These name modules of the desktop, but Qt reads them on Windows too. */
    [environment removeObjectForKey:@"QT_PLUGIN_PATH"];
    [environment removeObjectForKey:@"QT_QPA_PLATFORMTHEME"];
    /* Bottler writes the application; Wine's menu builder would add entries
       for it to the desktop a second time. */
    NSArray *hidden = [@[@"winemenubuilder.exe"] arrayByAddingObjectsFromArray:_hiddenLibraries ?: @[]];
    [environment setObject:[[hidden componentsJoinedByString:@","] stringByAppendingString:@"=d"]
                    forKey:@"WINEDLLOVERRIDES"];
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

+ (NSString *)privateFolderNamed:(NSString *)name error:(NSError **)error
{
    NSString *base = [NSString stringWithFormat:@"/tmp/.bottler-%u", (unsigned)getuid()];
    NSString *folder = [base stringByAppendingPathComponent:name];
    if (!makePrivateFolder([base fileSystemRepresentation]) || !makePrivateFolder([folder fileSystemRepresentation])) {
        BTPrefixFailAt(error, [folder fileSystemRepresentation]);
        return nil;
    }
    return folder;
}

- (NSString *)drivesFolderWithError:(NSError **)error
{
    struct stat info;
    const char *directory = [[self writableDirectory] fileSystemRepresentation];
    if (stat(directory, &info) != 0) {
        BTPrefixFailAt(error, directory);
        return nil;
    }
    /* Named the way Wine names the folder of its server. */
    NSString *folder = [BTPrefix privateFolderNamed:[NSString stringWithFormat:@"drives-%llx-%llx",
        (unsigned long long)info.st_dev, (unsigned long long)info.st_ino] error:error];
    if (folder == nil) {
        return nil;
    }
    const char *drives = [folder fileSystemRepresentation];
    char link[PATH_MAX];
    snprintf(link, sizeof(link), "%s/c:", drives);
    if (!makeLink([[_directory stringByAppendingPathComponent:@"drive_c"] fileSystemRepresentation], link)) {
        BTPrefixFailAt(error, link);
        return nil;
    }
    snprintf(link, sizeof(link), "%s/z:", drives);
    if (!makeLink("/", link)) {
        BTPrefixFailAt(error, link);
        return nil;
    }
    return folder;
}

- (BOOL)removeDrivesWithError:(NSError **)error
{
    NSString *drives = [self drivesFolderWithError:error];
    return drives != nil
        && (removeFolderOfLinks([drives fileSystemRepresentation]) || BTPrefixFailAt(error, [drives fileSystemRepresentation]));
}

- (BOOL)prepareDrivesWithError:(NSError **)error
{
    NSString *drives = [self drivesFolderWithError:error];
    if (drives == nil) {
        return NO;
    }
    NSString *place = [[self writableDirectory] stringByAppendingPathComponent:@"dosdevices"];
    const char *path = [place fileSystemRepresentation];
    if ((!isLink(place) && !removeFolderOfLinks(path)) || !makeLink([drives fileSystemRepresentation], path)) {
        return BTPrefixFailAt(error, path);
    }
    return YES;
}

/* Without a display, so nothing is shown.  arguments are those of Wine's
   program that starts Windows. */
- (BOOL)startWindowsWithArguments:(NSArray *)arguments error:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *home = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"Bottler-%@", [[NSProcessInfo processInfo] globallyUniqueString]]];
    if (![fm createDirectoryAtPath:home withIntermediateDirectories:YES attributes:nil error:error]) {
        return NO;
    }
    NSMutableDictionary *environment = [NSMutableDictionary dictionaryWithDictionary:
        [self environmentWithBase:[[NSProcessInfo processInfo] environment]]];
    /* Wine leads Desktop and Documents to those of the home it sees, and
       installers would then put their shortcuts on the person's desktop. */
    [environment setObject:home forKey:@"HOME"];
    [environment removeObjectForKey:@"XDG_CONFIG_HOME"];
    /* With a display Wine opens a window that shows its name and the path. */
    [environment removeObjectForKey:@"DISPLAY"];
    [environment removeObjectForKey:@"WAYLAND_DISPLAY"];
    NSTask *task = [[[NSTask alloc] init] autorelease];
    [task setLaunchPath:[self winePath]];
    [task setArguments:[@[@"wineboot"] arrayByAddingObjectsFromArray:arguments]];
    [task setEnvironment:environment];
    [task setStandardInput:[NSFileHandle fileHandleWithNullDevice]];
    NSString *problem = nil;
    @try {
        [BTLog launch:task collectingOutput:YES];
        [task waitUntilExit];
        [BTLog ended:task];
        [self stop];
    } @catch (NSException *exception) {
        problem = [exception reason];
    }
    [fm removeItemAtPath:home error:NULL];
    if (problem != nil) {
        return fail(error, problem);
    }
    NSString *registry = [[self writableDirectory] stringByAppendingPathComponent:@"system.reg"];
    return ([task terminationStatus] == 0 && [fm fileExistsAtPath:registry])
        || fail(error, [NSString stringWithFormat:NSLocalizedString(
            @"Wine, which runs Windows programs, could not set up the program's Windows folder (exit status %d).",
            @"Error with a number"), [task terminationStatus]]);
}

- (BOOL)createWithError:(NSError **)error
{
    /* Wine makes the drive only together with the links. */
    if (![[NSFileManager defaultManager] createDirectoryAtPath:[self drive] withIntermediateDirectories:YES
                                                    attributes:nil error:error]
        || ![self prepareDrivesWithError:error] || ![self startWindowsWithArguments:@[@"-i"] error:error]) {
        return NO;
    }
    /* Otherwise Wine renews the folder at a start, through the links into
       the shared Wine. */
    NSString *stamp = [[self writableDirectory] stringByAppendingPathComponent:@".update-timestamp"];
    return [@"disable\n" writeToFile:stamp atomically:YES encoding:NSUTF8StringEncoding error:error];
}

- (BOOL)restartWithError:(NSError **)error
{
    return [self startWindowsWithArguments:@[] error:error];
}

- (BOOL)prepareForStartWithError:(NSError **)error
{
    return [BTWineLinks pointPrefix:_directory atWine:_wineDirectory error:error]
        && [self prepareDrivesWithError:error]
        && [self useScreenScaleWithError:error];
}

- (BOOL)finishAfterEndWithError:(NSError **)error
{
    (void)error;
    return YES;
}

- (BOOL)finishWithPersonalFolders:(NSDictionary *)pathsByName error:(NSError **)error
{
    return [BTWineLinks linkPrefix:_directory toWine:_wineDirectory error:error]
        && [self linkPersonalFolders:pathsByName error:error];
}

- (BTPrefix *)ordinaryFolderWithError:(NSError **)error
{
    (void)error;
    return self;
}

- (BOOL)leaveOrdinaryFolderKeepingChanges:(BOOL)keepsChanges error:(NSError **)error
{
    (void)keepsChanges;
    (void)error;
    return YES;
}

- (BOOL)addUserSettings:(NSString *)text error:(NSError **)error
{
    NSString *path = [[self writableDirectory] stringByAppendingPathComponent:@"user.reg"];
    NSMutableData *settings = [NSMutableData dataWithContentsOfFile:path options:0 error:error];
    if (settings == nil) {
        return NO;
    }
    [settings appendData:[text dataUsingEncoding:NSUTF8StringEncoding]];
    return [settings writeToFile:path options:NSDataWritingAtomic error:error];
}

static BOOL lockIsHeld(const char *path)
{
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

- (BOOL)isRunning
{
    /* Wine's server holds a lock in a folder named after the device and the
       inode of the Windows folder, for as long as it runs. */
    struct stat info;
    if (stat([[self writableDirectory] fileSystemRepresentation], &info) != 0) {
        return NO;
    }
    /* Only the inode is the same for everyone: Wine is a Linux program, which
       the BSDs tell another device number than their own programs. */
    NSString *servers = [NSString stringWithFormat:@"/tmp/.wine-%u", (unsigned)getuid()];
    NSString *suffix = [NSString stringWithFormat:@"-%llx", (unsigned long long)info.st_ino];
    for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:servers error:NULL]) {
        if ([name hasPrefix:@"server-"] && [name hasSuffix:suffix]
            && lockIsHeld([[[servers stringByAppendingPathComponent:name]
                stringByAppendingPathComponent:@"lock"] fileSystemRepresentation])) {
            return YES;
        }
    }
    return NO;
}

- (void)stop
{
    NSTask *task = [[[NSTask alloc] init] autorelease];
    [task setLaunchPath:[self wineServerPath]];
    [task setArguments:@[@"-k"]];
    [task setEnvironment:[self environmentWithBase:[[NSProcessInfo processInfo] environment]]];
    [BTLog launch:task collectingOutput:YES];
    [task waitUntilExit];
    [BTLog ended:task];
}

#pragma mark - Paths

- (NSString *)windowsPathForPath:(NSString *)path
{
    NSString *full = [path isAbsolutePath] ? path
        : [[[NSFileManager defaultManager] currentDirectoryPath] stringByAppendingPathComponent:path];
    NSString *rest = [@"Z:" stringByAppendingString:full];
    for (NSString *folder in [self driveFolders]) {
        NSString *drive = [folder stringByAppendingString:@"/"];
        if ([full hasPrefix:drive]) {
            rest = [@"C:/" stringByAppendingString:[full substringFromIndex:[drive length]]];
            break;
        }
    }
    return [rest stringByReplacingOccurrencesOfString:@"/" withString:@"\\"];
}

/* The entry of a folder with this name in any case, or nil. */
static NSString *pathOfPart(NSString *part, NSString *folder)
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *path = [folder stringByAppendingPathComponent:part];
    if ([fm fileExistsAtPath:path]) {
        return path;
    }
    for (NSString *name in [fm contentsOfDirectoryAtPath:folder error:NULL]) {
        if ([name caseInsensitiveCompare:part] == NSOrderedSame) {
            return [folder stringByAppendingPathComponent:name];
        }
    }
    return nil;
}

- (NSArray *)searchFolders
{
    NSMutableArray *folders = [NSMutableArray array];
    NSDictionary *keys = @{ @"system.reg": @"System\\ControlSet001\\Control\\Session Manager\\Environment",
                            @"user.reg": @"Environment" };
    for (NSString *name in @[@"system.reg", @"user.reg"]) {
        NSString *text = [NSString stringWithContentsOfFile:[[self writableDirectory] stringByAppendingPathComponent:name]
                                                   encoding:NSUTF8StringEncoding error:NULL];
        id value = [[[BTRegistryText valuesInText:text belowKey:[keys objectForKey:name]] objectForKey:@""] objectForKey:@"path"];
        if (![value isKindOfClass:[NSString class]]) {
            continue;
        }
        for (NSString *entry in [value componentsSeparatedByString:@";"]) {
            /* Those with a variable are the folders of Windows itself. */
            NSString *folder = [entry rangeOfString:@"%"].length > 0 ? nil : [self pathForWindowsPath:entry];
            if (folder != nil && ![folders containsObject:folder]) {
                [folders addObject:folder];
            }
        }
    }
    return folders;
}

- (NSString *)pathForWindowsPath:(NSString *)windowsPath
{
    if ([windowsPath length] < 3 || [windowsPath characterAtIndex:1] != ':') {
        return nil;
    }
    unichar letter = [[windowsPath uppercaseString] characterAtIndex:0];
    if (letter != 'C' && letter != 'Z') {
        return nil;
    }
    /* Every folder that has the parts so far; what the first one has counts. */
    NSArray *folders = letter == 'C' ? [self driveFolders] : @[@"/"];
    NSString *rest = [[windowsPath substringFromIndex:2] stringByReplacingOccurrencesOfString:@"\\"
                                                                                  withString:@"/"];
    for (NSString *part in [rest componentsSeparatedByString:@"/"]) {
        if ([part length] == 0 || [part isEqual:@"."]) {
            continue;
        }
        NSMutableArray *found = [NSMutableArray array];
        for (NSString *folder in folders) {
            NSString *path = pathOfPart(part, folder);
            if (path != nil) {
                [found addObject:path];
            }
            if ([folders count] > 1 && pathOfPart([@".wh." stringByAppendingString:part], folder) != nil) {
                break;
            }
        }
        if ([found count] == 0) {
            return nil;
        }
        folders = found;
    }
    return [folders objectAtIndex:0];
}

#pragma mark - Settings

- (BOOL)setDotsPerInch:(unsigned int)dotsPerInch error:(NSError **)error
{
    NSString *path = [[self writableDirectory] stringByAppendingPathComponent:@"user.reg"];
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

- (BOOL)useScreenScaleWithError:(NSError **)error
{
    if ([self isRunning]) {
        return YES;
    }
    double scale = [[NSUserDefaults standardUserDefaults] doubleForKey:@"GSScaleFactor"];
    return [self setDotsPerInch:(unsigned int)lround(96 * (scale > 0 ? scale : 1)) error:error];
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
   outside Windows, and empty folders come from Wine.  Everything else belongs
   to the person now, but never takes the place of a file already there: that
   is their own, or comes from the same program installed before. */
- (BOOL)emptyFolder:(NSString *)folder into:(NSString *)personal error:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *name in [fm contentsOfDirectoryAtPath:folder error:NULL]) {
        if ([[[name pathExtension] lowercaseString] isEqual:@"lnk"]
            || [[name lowercaseString] isEqual:@"desktop.ini"]
            /* In a layer: something of a lower one that was removed. */
            || [name hasPrefix:@".wh."]) {
            continue;
        }
        NSString *path = [folder stringByAppendingPathComponent:name];
        NSString *target = [personal stringByAppendingPathComponent:name];
        BOOL isFolder = NO;
        if (!isLink(path) && [fm fileExistsAtPath:path isDirectory:&isFolder] && isFolder) {
            if (![self emptyFolder:path into:target error:error]) {
                return NO;
            }
        } else if (![fm fileExistsAtPath:target]
                   && (![fm createDirectoryAtPath:personal withIntermediateDirectories:YES attributes:nil error:error]
                       || ![fm moveItemAtPath:path toPath:target error:error])) {
            return NO;
        }
    }
    return [fm removeItemAtPath:folder error:error];
}

- (BOOL)linkPersonalFolders:(NSDictionary *)pathsByName error:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *users = [[self drive] stringByAppendingPathComponent:@"users"];
    NSString *home = [users stringByAppendingPathComponent:[self userName]];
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
