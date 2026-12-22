/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTInstallation.h"
#import "BTBundleKeys.h"
#import "BTBundleWriter.h"
#import "BTDocumentIcons.h"
#import "BTDocumentTypes.h"
#import "BTIconFile.h"
#import "BTInstallerRun.h"
#import "BTPrefix.h"
#import "BTProgramFile.h"
#import "BTProgramFolder.h"
#import "BTRegistryText.h"
#import "BTShortcut.h"
#import "BTWineLinks.h"

NSString * const BTInstallationErrorDomain = @"io.github.gershwin-desktop.Bottler.Installation";

static NSString * const uninstallKey = @"Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\";
static NSString * const uninstallKey32 =
    @"Software\\Wow6432Node\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\";

static BOOL fail(NSError **error, BTInstallationError code, NSString *text)
{
    if (error != NULL) {
        *error = [NSError errorWithDomain:BTInstallationErrorDomain
                                     code:code
                                 userInfo:@{NSLocalizedDescriptionKey: text}];
    }
    return NO;
}

/* Until this has run, nobody knows the new application, neither by name nor
   by the documents it opens. */
static void tellDesktop(void)
{
    NSString *tool = [NSTask launchPathForTool:@"make_services"];
    if (tool == nil) {
        /* The application is there and works, so this is no failure. */
        NSLog(@"make_services is not installed; the desktop learns of the new application later.");
        return;
    }
    NSTask *task = [[[NSTask alloc] init] autorelease];
    [task setLaunchPath:tool];
    /* It lists every application it finds. */
    [task setStandardOutput:[NSFileHandle fileHandleWithNullDevice]];
    [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
    [task launch];
    [task waitUntilExit];
}

@implementation BTInstallation

@synthesize folder = _folder;
@synthesize name = _name;
@synthesize version = _version;
@synthesize catalogIdentifier = _catalogIdentifier;
@synthesize installerArguments = _installerArguments;
@synthesize successCodes = _successCodes;
@synthesize wantedProgram = _wantedProgram;
@synthesize personalFolders = _personalFolders;
@synthesize chooser = _chooser;
@synthesize status = _status;
@synthesize isInstaller = _isInstaller;
@synthesize keepsUnfinished = _keepsUnfinished;
@synthesize missingFiles = _missingFiles;

- (id)initWithPath:(NSString *)path store:(BTWineStore *)store launcherPath:(NSString *)launcherPath
{
    self = [super init];
    if (self != nil) {
        _path = [path copy];
        _store = [store retain];
        _launcherPath = [launcherPath copy];
        _personalFolders = [[BTPrefix personalFolders] copy];
        _isInstaller = [BTInstallation isInstallerAtPath:path];
        _folder = [[NSHomeDirectory() stringByAppendingPathComponent:@"Applications"] copy];
    }
    return self;
}

- (void)dealloc
{
    [_path release];
    [_store release];
    [_launcherPath release];
    [_folder release];
    [_name release];
    [_version release];
    [_catalogIdentifier release];
    [_installerArguments release];
    [_successCodes release];
    [_wantedProgram release];
    [_personalFolders release];
    [_chooser release];
    [_status release];
    [_missingFiles release];
    [_run release];
    [super dealloc];
}

- (void)tell:(NSString *)text
{
    if (_status != nil) {
        _status(text);
    }
}

- (void)finishInstaller
{
    @synchronized (self) {
        [_run finish];
    }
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
        return !_isCanceled || fail(error, BTInstallationErrorCanceled, NSLocalizedString(@"Canceled.", @"Error"));
    }
}

static BOOL isPackage(NSString *path)
{
    return [[[path pathExtension] lowercaseString] isEqual:@"msi"];
}

+ (BOOL)checkFileAtPath:(NSString *)path error:(NSError **)error
{
    if (isPackage(path)) {
        NSFileHandle *file = [NSFileHandle fileHandleForReadingAtPath:path];
        /* An installer package is a compound document. */
        if ([[file readDataOfLength:8] isEqual:[NSData dataWithBytes:"\xd0\xcf\x11\xe0\xa1\xb1\x1a\xe1" length:8]]) {
            return YES;
        }
        return fail(error, BTInstallationErrorFile, [NSString stringWithFormat:
            NSLocalizedString(@"\"%@\" is not a Windows installer.", @"Error with a file name"),
            [path lastPathComponent]]);
    }
    BTProgramFile *file = [BTProgramFile programFileWithPath:path error:error];
    if (file == nil) {
        return NO;
    }
    if ([file kind] != BTProgramKindWindowed && [file kind] != BTProgramKindConsole) {
        return fail(error, BTInstallationErrorFile, [NSString stringWithFormat:
            NSLocalizedString(@"\"%@\" is not a Windows program.", @"Error with a file name"),
            [path lastPathComponent]]);
    }
    return YES;
}

+ (NSString *)installerTypeOfFileAtPath:(NSString *)path
{
    if (isPackage(path)) {
        return @"msi";
    }
    /* What the common makers of installers leave in every one. */
    NSDictionary *marks = @{ @"Nullsoft.NSIS.exehead": @"nullsoft", @"JR.Inno.Setup": @"inno", @".wixburn": @"burn" };
    NSData *data = [NSData dataWithContentsOfMappedFile:path];
    for (NSString *mark in marks) {
        if ([data rangeOfData:[mark dataUsingEncoding:NSASCIIStringEncoding]
                      options:0
                        range:NSMakeRange(0, [data length])].length > 0) {
            return [marks objectForKey:mark];
        }
    }
    return nil;
}

+ (BOOL)isInstallerAtPath:(NSString *)path
{
    if ([self installerTypeOfFileAtPath:path] != nil) {
        return YES;
    }
    BTProgramFile *file = [BTProgramFile programFileWithPath:path error:NULL];
    NSMutableArray *texts = [NSMutableArray arrayWithObject:[path lastPathComponent]];
    for (NSString *text in @[[file fileDescription] ?: @"", [file productName] ?: @""]) {
        [texts addObject:text];
    }
    for (NSString *text in texts) {
        for (NSString *word in @[@"setup", @"install"]) {
            if ([text rangeOfString:word options:NSCaseInsensitiveSearch].length > 0) {
                return YES;
            }
        }
    }
    return NO;
}

#pragma mark - What is there

/* Files below the Windows folder that are no part of Windows itself. */
static NSSet *filesInPrefix(BTPrefix *prefix)
{
    NSMutableSet *files = [NSMutableSet set];
    NSDirectoryEnumerator *all = [[NSFileManager defaultManager] enumeratorAtPath:
        [[prefix directory] stringByAppendingPathComponent:@"drive_c"]];
    NSString *path = nil;
    while ((path = [all nextObject]) != nil) {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        if ([path isEqual:@"windows"]) {
            [all skipDescendents];
        } else if ([[[all fileAttributes] fileType] isEqual:NSFileTypeRegular]) {
            [files addObject:path];
        }
        [pool release];
    }
    return files;
}

static NSArray *registryTexts(BTPrefix *prefix)
{
    NSMutableArray *texts = [NSMutableArray array];
    for (NSString *name in @[@"system.reg", @"user.reg"]) {
        NSString *text = [NSString stringWithContentsOfFile:[[prefix directory] stringByAppendingPathComponent:name]
                                                   encoding:NSUTF8StringEncoding error:NULL];
        [texts addObject:text ?: @""];
    }
    return texts;
}

static NSDictionary *uninstallEntries(BTPrefix *prefix)
{
    NSMutableDictionary *entries = [NSMutableDictionary dictionary];
    NSUInteger number = 0;
    for (NSString *text in registryTexts(prefix)) {
        number++;
        for (NSString *key in @[uninstallKey, uninstallKey32]) {
            NSDictionary *found = [BTRegistryText valuesInText:text belowKey:key];
            for (NSString *name in found) {
                if ([name rangeOfString:@"\\"].length == 0) {
                    [entries setObject:[found objectForKey:name]
                                forKey:[NSString stringWithFormat:@"%lu%@%@", (unsigned long)number, key, name]];
                }
            }
        }
    }
    return entries;
}

- (BTInstalledPrograms *)programsAddedTo:(BTPrefix *)prefix files:(NSSet *)before entries:(NSDictionary *)entries
{
    NSString *drive = [[prefix directory] stringByAppendingPathComponent:@"drive_c"];
    NSMutableDictionary *shortcuts = [NSMutableDictionary dictionary];
    NSMutableDictionary *programs = [NSMutableDictionary dictionary];
    for (NSString *path in filesInPrefix(prefix)) {
        if ([before containsObject:path]) {
            continue;
        }
        NSString *extension = [[path pathExtension] lowercaseString];
        NSString *full = [drive stringByAppendingPathComponent:path];
        if ([extension isEqual:@"lnk"]) {
            BTShortcut *shortcut = [BTShortcut shortcutWithData:[NSData dataWithContentsOfFile:full]];
            if (shortcut != nil) {
                [shortcuts setObject:shortcut forKey:path];
            }
        } else if ([extension isEqual:@"exe"]) {
            BTProgramFile *file = [BTProgramFile programFileWithPath:full error:NULL];
            if (file != nil) {
                [programs setObject:@([file kind] == BTProgramKindWindowed) forKey:[prefix windowsPathForPath:full]];
            }
        }
    }
    NSMutableArray *added = [NSMutableArray array];
    NSDictionary *now = uninstallEntries(prefix);
    for (NSString *key in now) {
        if ([entries objectForKey:key] == nil) {
            [added addObject:[now objectForKey:key]];
        }
    }
    return [[[BTInstalledPrograms alloc] initWithShortcuts:shortcuts programs:programs
                                          uninstallEntries:added] autorelease];
}

#pragma mark - Steps

- (BOOL)isSuccess:(int)status
{
    /* Success with a restart of Windows pending: 3010 and 1641. */
    if (status == 0 || status == (3010 & 0xff) || status == (1641 & 0xff)) {
        return YES;
    }
    for (NSNumber *code in _successCodes) {
        if (([code intValue] & 0xff) == status) {
            return YES;
        }
    }
    return NO;
}

- (BOOL)runInstallerIn:(BTPrefix *)prefix error:(NSError **)error
{
    NSMutableArray *arguments = [NSMutableArray array];
    if (isPackage(_path)) {
        [arguments addObjectsFromArray:@[@"msiexec", @"/i"]];
    }
    [arguments addObject:[prefix windowsPathForPath:_path]];
    [arguments addObjectsFromArray:[BTShortcut argumentsInText:_installerArguments]];
    BTInstallerRun *run = [[[BTInstallerRun alloc] initWithPrefix:prefix] autorelease];
    @synchronized (self) {
        _run = [run retain];
        if (_isCanceled) {
            [_run finish];
        }
    }
    BOOL ok = [run runWithArguments:arguments folder:[_path stringByDeletingLastPathComponent] error:error];
    @synchronized (self) {
        [_run release];
        _run = nil;
    }
    if (ok && ![run isEndRequested] && ![self isSuccess:[run exitStatus]]) {
        return fail(error, BTInstallationErrorInstaller, [NSString stringWithFormat:
            NSLocalizedString(@"The installer was canceled or did not succeed (%d).", @"Error with a number"),
            [run exitStatus]]);
    }
    return ok;
}

- (BTProgramChoice *)choiceOf:(NSArray *)choices needsAnswer:(BOOL)needsAnswer error:(NSError **)error
{
    if ([choices count] == 0) {
        fail(error, BTInstallationErrorNoProgram,
            NSLocalizedString(@"The installer has ended, but no program was found that could be started.", @"Error"));
        return nil;
    }
    if (_wantedProgram != nil) {
        NSMutableArray *names = [NSMutableArray array];
        for (BTProgramChoice *choice in choices) {
            NSString *file = [[[choice program] componentsSeparatedByString:@"\\"] lastObject];
            if ([file caseInsensitiveCompare:_wantedProgram] == NSOrderedSame
                || [[choice name] caseInsensitiveCompare:_wantedProgram] == NSOrderedSame) {
                return choice;
            }
            [names addObject:[NSString stringWithFormat:@"%@ (%@)", [choice name], file]];
        }
        fail(error, BTInstallationErrorNoProgram, [NSString stringWithFormat:
            NSLocalizedString(@"There is no program \"%@\", only: %@.", @"Error with a name and a list"),
            _wantedProgram, [names componentsJoinedByString:@", "]]);
        return nil;
    }
    BTProgramChoice *choice = needsAnswer && _chooser != nil ? _chooser(choices) : [choices objectAtIndex:0];
    if (choice == nil) {
        fail(error, BTInstallationErrorCanceled, NSLocalizedString(@"Canceled.", @"Error"));
    }
    return choice;
}

/* A program that needs no installer gets a folder like an installed one. */
- (BTProgramChoice *)copyProgramInto:(BTPrefix *)prefix error:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    BTProgramFile *file = [BTProgramFile programFileWithPath:_path error:error];
    if (file == nil) {
        return nil;
    }
    NSString *name = [_name length] > 0 ? _name : [file productName];
    if ([[name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] length] == 0) {
        name = [[_path lastPathComponent] stringByDeletingPathExtension];
    }
    NSString *folder = [[[prefix directory] stringByAppendingPathComponent:@"drive_c/Program Files"]
        stringByAppendingPathComponent:[BTBundleWriter fileNameForName:name]];
    NSString *path = [folder stringByAppendingPathComponent:[_path lastPathComponent]];
    if (![fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:error]
        || ![fm copyItemAtPath:_path toPath:path error:error]) {
        return nil;
    }
    return [[[BTProgramChoice alloc] initWithName:name program:[prefix windowsPathForPath:path]
                                  isWindowProgram:[file kind] == BTProgramKindWindowed] autorelease];
}

/* Shortcuts have served their purpose; left on the desktop inside, they
   would move to the person's own. */
static void removeShortcutsFromDesktop(BTPrefix *prefix)
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *desktop = [NSString stringWithFormat:@"%@/drive_c/users/%@/Desktop", [prefix directory], NSUserName()];
    for (NSString *name in [fm contentsOfDirectoryAtPath:desktop error:NULL]) {
        if ([[[name pathExtension] lowercaseString] isEqual:@"lnk"]) {
            [fm removeItemAtPath:[desktop stringByAppendingPathComponent:name] error:NULL];
        }
    }
}

- (BOOL)findMissingFilesFor:(BTProgramChoice *)choice prefix:(BTPrefix *)prefix error:(NSError **)error
{
    NSString *folder = [[prefix pathForWindowsPath:[choice program]] stringByDeletingLastPathComponent];
    BTProgramFolder *contents = [BTProgramFolder folderWithPath:folder error:error];
    NSArray *missing = [contents missingFilesWithWineFolder:
        [[_store wineDirectory] stringByAppendingPathComponent:@"lib/wine"] prefix:[prefix directory] error:error];
    [_missingFiles release];
    _missingFiles = [missing copy];
    return missing != nil;
}

- (NSDictionary *)infoForChoice:(BTProgramChoice *)choice
                        version:(NSString *)version
                         prefix:(BTPrefix *)prefix
                      resources:(NSString *)resources
                          error:(NSError **)error
{
    NSArray *types = [BTDocumentTypes typesForProgram:[choice program] registryTexts:registryTexts(prefix)];
    NSArray *infos = [BTDocumentIcons infosForTypes:types prefix:prefix resources:resources error:error];
    if (infos == nil) {
        return nil;
    }
    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    [info setObject:[choice program] forKey:BTProgramKey];
    [info setObject:[_store version] forKey:BTWineVersionKey];
    if ([[choice arguments] count] > 0) {
        [info setObject:[choice arguments] forKey:BTArgumentsKey];
    }
    if ([choice workingFolder] != nil && [prefix pathForWindowsPath:[choice workingFolder]] != nil) {
        [info setObject:[choice workingFolder] forKey:BTWorkingFolderKey];
    }
    if ([version length] > 0) {
        [info setObject:version forKey:@"NSApplicationVersion"];
    }
    if (_catalogIdentifier != nil) {
        [info setObject:_catalogIdentifier forKey:BTCatalogIdentifierKey];
    }
    if ([infos count] > 0) {
        [info setObject:infos forKey:@"NSTypes"];
    }
    return info;
}

- (BOOL)fillBundle:(BTBundleWriter *)writer error:(NSError **)error
{
    BTPrefix *prefix = [[[BTPrefix alloc] initWithDirectory:[writer windowsDirectory]
                                              wineDirectory:[_store wineDirectory]] autorelease];
    [self tell:NSLocalizedString(@"Preparing Windows...", @"Installation status")];
    if (![prefix createWithError:error] || ![self goesOnWithError:error]) {
        return NO;
    }
    BTProgramChoice *choice = nil;
    NSString *name = _name;
    NSString *version = _version;
    if (_isInstaller) {
        NSSet *files = filesInPrefix(prefix);
        NSDictionary *entries = uninstallEntries(prefix);
        [self tell:NSLocalizedString(@"Installing the program...", @"Installation status")];
        if (![self runInstallerIn:prefix error:error] || ![self goesOnWithError:error]) {
            return NO;
        }
        [self tell:NSLocalizedString(@"Looking at what was installed...", @"Installation status")];
        BTInstalledPrograms *installed = [self programsAddedTo:prefix files:files entries:entries];
        choice = [self choiceOf:[installed choices] needsAnswer:[installed needsAnswer] error:error];
        if (choice == nil) {
            return NO;
        }
        if ([name length] == 0) {
            name = [installed nameForChoice:choice];
        }
        if ([version length] == 0) {
            version = [installed version];
        }
    } else {
        choice = [self copyProgramInto:prefix error:error];
        if (choice == nil) {
            return NO;
        }
        name = [choice name];
        if ([version length] == 0) {
            BTProgramFile *file = [BTProgramFile programFileWithPath:_path error:NULL];
            version = [file productVersion];
        }
    }
    if (![self findMissingFilesFor:choice prefix:prefix error:error]) {
        return NO;
    }

    [self tell:NSLocalizedString(@"Making the application...", @"Installation status")];
    [writer setName:name];
    removeShortcutsFromDesktop(prefix);
    NSString *resources = [[writer windowsDirectory] stringByDeletingLastPathComponent];
    NSDictionary *info = [self infoForChoice:choice version:version prefix:prefix resources:resources error:error];
    NSString *iconFile = [prefix pathForWindowsPath:[choice iconPath]];
    NSData *icon = iconFile == nil ? nil : [BTIconFile PNGDataOfIcon:[choice iconIndex] inFile:iconFile];
    return info != nil
        && [BTWineLinks linkPrefix:[prefix directory] toWine:[_store wineDirectory] error:error]
        && [prefix linkPersonalFolders:_personalFolders error:error]
        && [writer writeInfo:info iconPNG:icon launcher:_launcherPath error:error]
        && [writer finishWithError:error];
}

- (NSString *)runWithError:(NSError **)error
{
    if (![BTInstallation checkFileAtPath:_path error:error]) {
        return nil;
    }
    /* Until the program has told its name, the file has to do. */
    NSString *name = [_name length] > 0 ? _name : [[_path lastPathComponent] stringByDeletingPathExtension];
    BTBundleWriter *writer = [[[BTBundleWriter alloc] initWithName:name folder:_folder] autorelease];
    if (![writer beginWithError:error]) {
        return nil;
    }
    if (![self fillBundle:writer error:error]) {
        if (!_keepsUnfinished) {
            [writer discard];
        }
        return nil;
    }
    tellDesktop();
    return [writer destination];
}

@end
