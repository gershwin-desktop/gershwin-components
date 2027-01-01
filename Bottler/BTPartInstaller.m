/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTPartInstaller.h"
#import "BTLog.h"
#import "BTCatalogStore.h"
#import "BTDownload.h"
#import "BTFolderLock.h"
#import "BTInstallerRun.h"
#import "BTProgramFolder.h"
#import "BTZipFile.h"
#import "BWToolPath.h"

NSString * const BTPartInstallerErrorDomain = @"io.github.gershwin-desktop.Bottler.PartInstaller";

static BOOL fail(NSError **error, BTPartInstallerError code, NSString *text)
{
    if (error != NULL) {
        *error = [NSError errorWithDomain:BTPartInstallerErrorDomain
                                     code:code
                                 userInfo:@{NSLocalizedDescriptionKey: text}];
    }
    return NO;
}

@implementation BTPartInstaller

- (id)initWithScriptPath:(NSString *)scriptPath
               rulesPath:(NSString *)rulesPath
          cacheDirectory:(NSString *)cacheDirectory
                   error:(NSError **)error
{
    self = [super init];
    if (self != nil) {
        _matcher = [[BTPartMatcher matcherWithScriptPath:scriptPath rulesPath:rulesPath error:error] retain];
        _scriptPath = [scriptPath copy];
        _cacheDirectory = [cacheDirectory copy];
        if (_matcher == nil) {
            [self release];
            return nil;
        }
    }
    return self;
}

- (void)dealloc
{
    [_matcher release];
    [_scriptPath release];
    [_cacheDirectory release];
    [_run release];
    [super dealloc];
}

- (void)cancel
{
    @synchronized (self) {
        _isCanceled = YES;
        [_run finish];
    }
}

- (BOOL)goesOnWithError:(NSError **)error
{
    @synchronized (self) {
        return !_isCanceled || fail(error, BTPartInstallerErrorCanceled, NSLocalizedString(@"Canceled.", @"Error"));
    }
}

- (void)addPart:(BTPartMatch *)match toParts:(NSMutableArray *)parts known:(NSMutableSet *)known
{
    NSString *part = [match partIdentifier];
    if (part != nil && ![known containsObject:part]) {
        [known addObject:part];
        [parts addObject:match];
    }
}

- (NSArray *)partsForMissingFiles:(NSArray *)files
{
    NSMutableArray *parts = [NSMutableArray array];
    NSMutableSet *known = [NSMutableSet set];
    for (BTMissingFile *file in files) {
        BTPartMatch *match = [_matcher matchForFile:[file fileName] architecture:[file architecture]];
        NSString *before = [[match download] objectForKey:@"Needs"];
        if (before != nil) {
            [self addPart:[_matcher matchForFile:before architecture:[file architecture]] toParts:parts known:known];
        }
        [self addPart:match toParts:parts known:known];
    }
    return parts;
}

- (BOOL)runArguments:(NSArray *)arguments
              folder:(NSString *)folder
            inPrefix:(BTPrefix *)prefix
               title:(NSString *)title
        successCodes:(NSArray *)codes
               error:(NSError **)error
{
    BTInstallerRun *run = [[[BTInstallerRun alloc] initWithPrefix:prefix] autorelease];
    [run setLongestQuiet:60];
    @synchronized (self) {
        [_run release];
        _run = [run retain];
        if (_isCanceled) {
            [_run finish];
        }
    }
    return [run runWithArguments:arguments folder:folder error:error]
        && [self goesOnWithError:error]
        && ([run succeededWithCodes:codes] || fail(error, BTPartInstallerErrorFailed, [NSString stringWithFormat:
            NSLocalizedString(@"The %@ could not be installed (%d).", @"Error with a part and a number"), title, [run exitStatus]]));
}

- (BTFolderLock *)lockWithError:(NSError **)error
{
    return [BTFolderLock lockForFolder:_cacheDirectory keepWaiting:^BOOL {
        return [self goesOnWithError:NULL];
    } error:error];
}

static BTCatalogStore *catalogStore(void)
{
    return [[[BTCatalogStore alloc] initWithDirectory:[BTCatalogStore defaultDirectory]] autorelease];
}

+ (BTManifest *)manifestOfPackage:(NSString *)identifier error:(NSError **)error
{
    BTCatalogStore *list = catalogStore();
    BTCatalog *catalog = [list refreshWithError:error] ? [list catalogWithError:error] : nil;
    if (catalog == nil) {
        return nil;
    }
    BTCatalogEntry *entry = [catalog entryWithIdentifier:identifier];
    if (entry == nil) {
        fail(error, BTPartInstallerErrorFailed, [NSString stringWithFormat:
            NSLocalizedString(@"The required part \"%@\" is not in the list.", @"Error with an identifier"), identifier]);
        return nil;
    }
    return [list manifestForEntry:entry error:error];
}

static BTInstaller *installerFor(BTManifest *manifest, BTArchitecture architecture)
{
    return [manifest bestInstallerForLanguage:@"en-US" preferring32Bit:architecture == BTArchitectureX86];
}

static NSString *cacheFolder(NSString *cacheDirectory, BTInstaller *installer)
{
    return [cacheDirectory stringByAppendingPathComponent:[installer sha256]];
}

/* 0 when it is here already, negative when the server does not tell. */
static long long missingSize(BTInstaller *installer, NSString *cacheDirectory)
{
    if (installer == nil) {
        return -1;
    }
    if ([[NSFileManager defaultManager] fileExistsAtPath:cacheFolder(cacheDirectory, installer)]) {
        return 0;
    }
    long long size = [BTDownload sizeOfURLString:[[installer URL] absoluteString]];
    return size > 0 ? size : -1;
}

+ (NSArray *)neededPackages:(NSArray *)identifiers
{
    NSMutableArray *needed = [NSMutableArray array];
    for (NSString *identifier in identifiers) {
        /* What Wine's own lack shows in the files later. */
        if (![identifier hasPrefix:@"Microsoft.VCRedist."]) {
            [needed addObject:identifier];
        }
    }
    return needed;
}

+ (long long)downloadSizeOfParts:(NSArray *)parts packages:(NSArray *)identifiers cacheDirectory:(NSString *)folder
{
    long long total = 0;
    NSString *entries = [folder stringByAppendingPathComponent:@"winetricks"];
    for (BTPartMatch *part in parts) {
        if (![[NSFileManager defaultManager] fileExistsAtPath:[entries stringByAppendingPathComponent:[part verb]]]) {
            total += [part downloadSize];
        }
    }
    for (NSString *identifier in [self neededPackages:identifiers]) {
        BTManifest *manifest = [self manifestOfPackage:identifier error:NULL];
        long long size = missingSize(installerFor(manifest, BTArchitectureX86_64), folder);
        if (size < 0) {
            return -1;
        }
        total += size;
    }
    return total;
}

- (BOOL)findDownloadSizesOfParts:(NSArray *)parts error:(NSError **)error
{
    for (BTPartMatch *part in parts) {
        if ([part wingetIdentifier] == nil) {
            continue;
        }
        BTManifest *manifest = [BTPartInstaller manifestOfPackage:[part wingetIdentifier] error:error];
        if (manifest == nil) {
            return NO;
        }
        [part setDownloadSize:MAX(0, missingSize(installerFor(manifest, [part architecture]), _cacheDirectory))];
    }
    return YES;
}

/* Some packages of the list are a zip file with the installer inside. */
+ (NSString *)fileToRun:(NSString *)path ofInstaller:(BTInstaller *)installer error:(NSError **)error
{
    if (![[installer type] isEqual:@"zip"]) {
        return path;
    }
    NSString *name = [[installer nestedPaths] firstObject];
    NSString *file = [[path stringByDeletingLastPathComponent] stringByAppendingPathComponent:
        [@"unpacked-" stringByAppendingString:[name lastPathComponent]]];
    return [[BTZipFile zipFileWithPath:path error:error] extractName:name toPath:file error:error] ? file : nil;
}

- (BOOL)installPackage:(NSString *)identifier
          architecture:(BTArchitecture)architecture
              inPrefix:(BTPrefix *)prefix
                 error:(NSError **)error
{
    BTManifest *manifest = [BTPartInstaller manifestOfPackage:identifier error:error];
    if (manifest == nil) {
        return NO;
    }
    BTInstaller *installer = installerFor(manifest, architecture);
    NSString *silent = [installer silentArguments];
    if (silent == nil || [[installer effectiveType] isEqual:@"portable"]) {
        return fail(error, BTPartInstallerErrorFailed, [NSString stringWithFormat:
            NSLocalizedString(@"The required part \"%@\" cannot be installed here.", @"Error with a name"),
            [manifest name]]);
    }
    NSString *folder = cacheFolder(_cacheDirectory, installer);
    if (![[NSFileManager defaultManager] createDirectoryAtPath:folder withIntermediateDirectories:YES
                                                    attributes:nil error:error]) {
        return NO;
    }
    BTFolderLock *lock = [self lockWithError:error];
    if (lock == nil) {
        return NO;
    }
    NSString *path = [catalogStore() downloadInstaller:installer intoFolder:folder progress:^BOOL (long long done, long long total) {
        (void)done;
        (void)total;
        return [self goesOnWithError:NULL];
    } unexpectedFile:nil error:error];
    path = path == nil ? nil : [BTPartInstaller fileToRun:path ofInstaller:installer error:error];
    [lock unlock];
    return path != nil
        && [self runArguments:[BTInstallerRun argumentsForInstaller:path options:silent prefix:prefix]
                       folder:folder inPrefix:prefix title:[manifest name]
                 successCodes:[installer successCodes] error:error];
}

- (NSString *)pathOfTool:(NSString *)tool error:(NSError **)error
{
    NSString *path = BWToolPath(tool);
    if (path == nil) {
        fail(error, BTPartInstallerErrorTool, [NSString stringWithFormat:
            NSLocalizedString(@"The program \"%@\" is needed for a required part and is not installed.",
                              @"Error with the name of a command line tool"), tool]);
    }
    return path;
}

- (BOOL)runScriptEntry:(NSString *)entry title:(NSString *)title inPrefix:(BTPrefix *)prefix error:(NSError **)error
{
    if ([self pathOfTool:@"cabextract" error:error] == nil || [self pathOfTool:@"unzip" error:error] == nil) {
        return NO;
    }
    BTFolderLock *lock = [self lockWithError:error];
    if (lock == nil) {
        return NO;
    }
    /* The script changes files itself, and would not find any in layers. */
    BTPrefix *folder = [prefix ordinaryFolderWithError:error];
    if (folder == nil) {
        [lock unlock];
        return NO;
    }
    NSMutableDictionary *environment = [NSMutableDictionary dictionaryWithDictionary:
        [folder environmentWithBase:[[NSProcessInfo processInfo] environment]]];
    [environment setObject:[folder winePath] forKey:@"WINE"];
    /* In layers Wine is started by scripts, which do not tell the script
       what kind of computer this Wine is for. */
    [environment setObject:[[folder wineDirectory] stringByAppendingPathComponent:@"bin/wine"] forKey:@"WINE_BIN"];
    [environment setObject:[[folder wineDirectory] stringByAppendingPathComponent:@"bin/wineserver"]
                    forKey:@"WINESERVER_BIN"];
    [environment setObject:[_cacheDirectory stringByAppendingPathComponent:@"winetricks"] forKey:@"W_CACHE"];
    /* It would ask the web for a newer one and speak of it. */
    [environment setObject:@"disabled" forKey:@"WINETRICKS_LATEST_VERSION_CHECK"];
    NSTask *task = [[[NSTask alloc] init] autorelease];
    [task setLaunchPath:@"/bin/sh"];
    /* Some entries leave an older Windows behind, which programs refuse. */
    [task setArguments:@[_scriptPath, @"-q", entry, @"win10"]];
    [task setEnvironment:environment];
    [task setCurrentDirectoryPath:[folder directory]];
    [task setStandardInput:[NSFileHandle fileHandleWithNullDevice]];
    [BTLog launch:task collectingOutput:YES];
    while ([task isRunning]) {
        if (![self goesOnWithError:NULL]) {
            [task terminate];
            [folder stop];
        }
        [NSThread sleepForTimeInterval:0.2];
    }
    [BTLog ended:task];
    [folder stop];
    [lock unlock];
    BOOL ok = [self goesOnWithError:error]
        && ([task terminationStatus] == 0 || fail(error, BTPartInstallerErrorFailed, [NSString stringWithFormat:
            NSLocalizedString(@"The %@ could not be installed (%d).", @"Error with a part and a number"),
            title, [task terminationStatus]]));
    /* The first error is the one to tell. */
    return [prefix leaveOrdinaryFolderKeepingChanges:ok error:ok ? error : NULL] && ok;
}

/* Wine reads a package of Windows Installer itself, without installing it: that
   one would ask for the development environment it belongs to. */
- (BOOL)unpackFile:(NSString *)file intoFolder:(NSString *)folder title:(NSString *)title
          inPrefix:(BTPrefix *)prefix error:(NSError **)error
{
    if (![[NSFileManager defaultManager] createDirectoryAtPath:folder withIntermediateDirectories:YES
                                                    attributes:nil error:error]) {
        return NO;
    }
    if ([[file pathExtension] isEqual:@"msi"]) {
        return [self runArguments:@[@"msiexec", @"/a", [prefix windowsPathForPath:file], @"/qn",
                                    [@"TARGETDIR=" stringByAppendingString:[prefix windowsPathForPath:folder]]]
                           folder:folder inPrefix:prefix title:title successCodes:nil error:error];
    }
    NSString *cabextract = [self pathOfTool:@"cabextract" error:error];
    if (cabextract == nil) {
        return NO;
    }
    NSTask *task = [[[NSTask alloc] init] autorelease];
    [task setLaunchPath:cabextract];
    [task setArguments:@[@"-q", @"-L", @"-d", folder, file]];
    [BTLog launch:task collectingOutput:YES];
    [task waitUntilExit];
    [BTLog ended:task];
    return [task terminationStatus] == 0 || fail(error, BTPartInstallerErrorFailed, [NSString stringWithFormat:
        NSLocalizedString(@"The %@ could not be installed (%d).", @"Error with a part and a number"),
        title, [task terminationStatus]]);
}

/* Only the files that Wine lacks are taken: a runtime of its time also brings
   old ones in the place of Wine's own. */
- (BOOL)installDownload:(NSDictionary *)download title:(NSString *)title inPrefix:(BTPrefix *)prefix error:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *address = [download objectForKey:@"URL"];
    NSString *folder = [_cacheDirectory stringByAppendingPathComponent:[download objectForKey:@"SHA256"]];
    NSString *file = [folder stringByAppendingPathComponent:[address lastPathComponent]];
    NSString *unpacked = [folder stringByAppendingPathComponent:@"unpacked"];
    NSString *system = [[prefix writableDirectory] stringByAppendingPathComponent:@"drive_c/windows/syswow64"];
    BTFolderLock *lock = [self lockWithError:error];
    if (lock == nil) {
        return NO;
    }
    BOOL ok = [BTDownload downloadURLString:address toPath:file sha256:[download objectForKey:@"SHA256"]
                                       size:[[download objectForKey:@"Size"] longLongValue]
                                   progress:^BOOL (long long done, long long total) {
            (void)done;
            (void)total;
            return [self goesOnWithError:NULL];
        } error:error];
    /* What an interrupted one left. */
    [fm removeItemAtPath:unpacked error:NULL];
    ok = ok && [self unpackFile:file intoFolder:unpacked title:title inPrefix:prefix error:error]
        && [fm createDirectoryAtPath:system withIntermediateDirectories:YES attributes:nil error:error];
    NSMutableDictionary *found = [NSMutableDictionary dictionary];
    for (NSString *path in [fm enumeratorAtPath:unpacked]) {
        [found setObject:path forKey:[[path lastPathComponent] lowercaseString]];
    }
    NSMutableArray *arguments = [NSMutableArray arrayWithObjects:@"regsvr32", @"/s", nil];
    for (NSString *name in [download objectForKey:@"Files"]) {
        ok = ok && [fm copyItemAtPath:[unpacked stringByAppendingPathComponent:[found objectForKey:name] ?: name]
                               toPath:[system stringByAppendingPathComponent:name] error:error];
        [arguments addObject:[@"C:\\windows\\syswow64\\" stringByAppendingString:name]];
    }
    [fm removeItemAtPath:unpacked error:NULL];
    ok = ok && (![[download objectForKey:@"Register"] boolValue]
                || [self runArguments:arguments folder:[prefix directory] inPrefix:prefix title:title successCodes:nil error:error]);
    [lock unlock];
    return ok && [self goesOnWithError:error];
}

- (BOOL)installPart:(BTPartMatch *)part inPrefix:(BTPrefix *)prefix error:(NSError **)error
{
    if ([part download] != nil) {
        return [self installDownload:[part download] title:[part title] inPrefix:prefix error:error];
    }
    return [part wingetIdentifier] != nil ? [self installPackage:[part wingetIdentifier] architecture:[part architecture] inPrefix:prefix error:error]
        : [self runScriptEntry:[part verb] title:[part title] inPrefix:prefix error:error];
}

@end
