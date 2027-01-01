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
#import "BTDotNetRuntime.h"
#import "BTIconFile.h"
#import "BTInstallerRun.h"
#import "BTLinuxLayer.h"
#import "BTLog.h"
#import "BTPrefix.h"
#import "BTProgramFile.h"
#import "BTProgramFolder.h"
#import "BTRegistryText.h"
#import "BTShortcut.h"
#import "BTZipFile.h"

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
@synthesize knownParts = _knownParts;
@synthesize environment = _environment;
@synthesize hiddenLibraries = _hiddenLibraries;
@synthesize userSettings = _userSettings;
@synthesize installerArguments = _installerArguments;
@synthesize silentArguments = _silentArguments;
@synthesize longestQuiet = _longestQuiet;
@synthesize successCodes = _successCodes;
@synthesize wantedProgram = _wantedProgram;
@synthesize personalFolders = _personalFolders;
@synthesize pathInside = _pathInside;
@synthesize partInstaller = _partInstaller;
@synthesize partsQuestion = _partsQuestion;
@synthesize packageDependencies = _packageDependencies;
@synthesize chooser = _chooser;
@synthesize status = _status;
@synthesize installerShown = _installerShown;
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
        _longestQuiet = 60;
        _personalFolders = [[BTPrefix personalFolders] copy];
        _isInstaller = [BTInstallation isInstallerAtPath:path];
        _folder = [[BTInstallation defaultFolder] copy];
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
    [_knownParts release];
    [_environment release];
    [_hiddenLibraries release];
    [_userSettings release];
    [_installerArguments release];
    [_silentArguments release];
    [_successCodes release];
    [_wantedProgram release];
    [_personalFolders release];
    [_pathInside release];
    [_partInstaller release];
    [_partsQuestion release];
    [_packageDependencies release];
    [_chooser release];
    [_status release];
    [_installerShown release];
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

- (void)tellInstallerShown:(BOOL)isShown
{
    if (_installerShown != nil) {
        _installerShown(isShown);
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
        [_partInstaller cancel];
    }
}

- (BOOL)goesOnWithError:(NSError **)error
{
    @synchronized (self) {
        return !_isCanceled || fail(error, BTInstallationErrorCanceled, NSLocalizedString(@"Canceled.", @"Error"));
    }
}

static BOOL runsHere(BTProgramFile *file, NSError **error)
{
    if ([file architecture] == BTArchitectureX86 && !BTLinuxLayerRuns32BitPrograms()) {
        /* The message does not say which of the files it was. */
        [BTLog note:[NSString stringWithFormat:@"refused, built for 32-bit x86: %@", [file path]]];
        return fail(error, BTInstallationErrorInstaller,
                    NSLocalizedString(@"This is a 32-bit program. Only 64-bit Windows programs can be used on this computer.",
                                      @"Error"));
    }
    return YES;
}

static BOOL isFolder(NSString *path)
{
    BOOL isFolder = NO;
    return [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&isFolder] && isFolder;
}

static BOOL isPackage(NSString *path)
{
    return [[[path pathExtension] lowercaseString] isEqual:@"msi"];
}

+ (NSArray *)fileExtensions
{
    return @[@"exe", @"msi", @"zip"];
}

+ (NSString *)defaultFolder
{
    return [NSHomeDirectory() stringByAppendingPathComponent:BTApplicationsFolderName];
}

+ (BOOL)checkFileAtPath:(NSString *)path error:(NSError **)error
{
    if (isFolder(path)) {
        return YES;
    }
    if ([BTZipFile isZipFileAtPath:path]) {
        return [BTZipFile zipFileWithPath:path error:error] != nil;
    }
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
    if (isFolder(path) || [BTZipFile isZipFileAtPath:path]) {
        return nil;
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
    if (isFolder(path)) {
        return NO;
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
        [[prefix writableDirectory] stringByAppendingPathComponent:@"drive_c"]];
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
        NSString *text = [NSString stringWithContentsOfFile:[[prefix writableDirectory] stringByAppendingPathComponent:name]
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
    NSString *drive = [[prefix writableDirectory] stringByAppendingPathComponent:@"drive_c"];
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

/* What became of it, or nil when it could not be started. */
- (BTInstallerRun *)runInstaller:(NSString *)path options:(NSString *)options longestQuiet:(NSTimeInterval)longestQuiet
                        inPrefix:(BTPrefix *)prefix error:(NSError **)error
{
    NSArray *arguments = [BTInstallerRun argumentsForInstaller:path options:options prefix:prefix];
    BTInstallerRun *run = [[[BTInstallerRun alloc] initWithPrefix:prefix] autorelease];
    [run setLongestQuiet:longestQuiet];
    if (longestQuiet > 0) {
        [run setQuestion:^{
            [self tell:NSLocalizedString(@"The installer asks something in its window...", @"Installation status")];
            [self tellInstallerShown:YES];
        }];
    }
    @synchronized (self) {
        _run = [run retain];
        if (_isCanceled) {
            [_run finish];
        }
    }
    if (longestQuiet <= 0) {
        [self tellInstallerShown:YES];
    }
    BOOL ok = [run runWithArguments:arguments folder:[path stringByDeletingLastPathComponent] error:error];
    [self tellInstallerShown:NO];
    @synchronized (self) {
        [_run release];
        _run = nil;
    }
    return ok ? run : nil;
}

/* Whether there is something new to open or to remove. */
static BOOL hasNewProgram(BTPrefix *prefix, NSSet *files, NSDictionary *entries)
{
    NSMutableSet *added = [NSMutableSet setWithArray:[uninstallEntries(prefix) allKeys]];
    [added minusSet:[NSSet setWithArray:[entries allKeys]]];
    if ([added count] > 0) {
        return YES;
    }
    NSString *drive = [[prefix writableDirectory] stringByAppendingPathComponent:@"drive_c"];
    for (NSString *path in filesInPrefix(prefix)) {
        if ([files containsObject:path] || [path rangeOfString:@"/Start Menu/"].length == 0
            || ![[[path pathExtension] lowercaseString] isEqual:@"lnk"]) {
            continue;
        }
        BTShortcut *shortcut = [BTShortcut shortcutWithData:
            [NSData dataWithContentsOfFile:[drive stringByAppendingPathComponent:path]]];
        if ([prefix pathForWindowsPath:[shortcut target]] != nil) {
            return YES;
        }
    }
    return NO;
}

- (BOOL)runInstaller:(NSString *)path inPrefix:(BTPrefix *)prefix files:(NSSet *)files entries:(NSDictionary *)entries
               error:(NSError **)error
{
    BTInstallerRun *run = nil;
    /* An .msi package is no program file and answers nil. */
    if (!runsHere([BTProgramFile programFileWithPath:path error:NULL], error)) {
        return NO;
    }
    if (_silentArguments != nil) {
        run = [self runInstaller:path options:_silentArguments longestQuiet:_longestQuiet inPrefix:prefix error:error];
        if (run == nil || [run isEndRequested] || [run succeededWithCodes:_successCodes]) {
            return run != nil;
        }
        [self tell:[run isStuck]
            ? NSLocalizedString(@"The installer does not go on. Please continue in its window...", @"Installation status")
            : NSLocalizedString(@"The installer had a problem. Please continue in its window...", @"Installation status")];
    }
    run = [self runInstaller:path options:_installerArguments longestQuiet:0 inPrefix:prefix error:error];
    if (run == nil || [run isEndRequested] || [run succeededWithCodes:_successCodes]) {
        return run != nil;
    }
    /* Some end with any number after they said in their window that all went
       well (IrfanView: 100), or because a last step without meaning failed
       (Amazon Music: 1).  What they left behind tells more. */
    [prefix stop];
    if (!hasNewProgram(prefix, files, entries)) {
        return fail(error, BTInstallationErrorInstaller, [NSString stringWithFormat:
            NSLocalizedString(@"The installer was canceled or did not succeed (%d).", @"Error with a number"),
            [run exitStatus]]);
    }
    return YES;
}

- (BTProgramChoice *)choiceOf:(NSArray *)choices needsAnswer:(BOOL)needsAnswer error:(NSError **)error
{
    if ([choices count] == 0) {
        fail(error, BTInstallationErrorNoProgram,
            NSLocalizedString(@"No program was found that could be started.", @"Error"));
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

/* Every program file of a folder by its relative path, with YES for one with
   windows. */
static NSDictionary *programsInFolder(NSString *folder)
{
    NSMutableDictionary *programs = [NSMutableDictionary dictionary];
    for (NSString *path in [[NSFileManager defaultManager] enumeratorAtPath:folder]) {
        if ([[[path pathExtension] lowercaseString] isEqual:@"exe"]) {
            BTProgramFile *file = [BTProgramFile programFileWithPath:[folder stringByAppendingPathComponent:path] error:NULL];
            if (file != nil) {
                [programs setObject:@([file kind] == BTProgramKindWindowed) forKey:path];
            }
        }
    }
    return programs;
}

/* The installer a folder consists of, or nil: programs that need none often
   bring one along for something else. */
static NSString *installerInFolder(NSString *folder)
{
    NSMutableArray *installers = [NSMutableArray array];
    for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:folder error:NULL]) {
        NSString *path = [folder stringByAppendingPathComponent:name];
        if (isPackage(name)) {
            [installers addObject:path];
        } else if ([[[name pathExtension] lowercaseString] isEqual:@"exe"]) {
            if (![BTInstallation isInstallerAtPath:path]) {
                return nil;
            }
            [installers addObject:path];
        }
    }
    /* A setup.exe beside its package starts that itself. */
    [installers sortUsingComparator:^NSComparisonResult (NSString *one, NSString *other) {
        return [@(isPackage(one)) compare:@(isPackage(other))];
    }];
    return [installers count] == 0 ? nil : [installers objectAtIndex:0];
}

/* What was given as a folder: a zip file is unpacked, and folders that hold
   nothing but another one are passed. */
- (NSString *)sourceFolderUnpackedAt:(NSString *)unpacked error:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *folder = _path;
    if (!isFolder(_path)) {
        [self tell:NSLocalizedString(@"Unpacking...", @"Installation status")];
        if (![[BTZipFile zipFileWithPath:_path error:error] extractToFolder:unpacked error:error]) {
            return nil;
        }
        folder = unpacked;
    }
    if (_pathInside != nil) {
        return folder;
    }
    NSArray *names = [fm contentsOfDirectoryAtPath:folder error:NULL];
    while ([names count] == 1 && isFolder([folder stringByAppendingPathComponent:[names objectAtIndex:0]])) {
        folder = [folder stringByAppendingPathComponent:[names objectAtIndex:0]];
        names = [fm contentsOfDirectoryAtPath:folder error:NULL];
    }
    return folder;
}

/* A program that needs no installer gets a folder like an installed one. */
- (NSString *)programFolderNamed:(NSString *)name inPrefix:(BTPrefix *)prefix
{
    return [[[prefix writableDirectory] stringByAppendingPathComponent:@"drive_c/Program Files"]
        stringByAppendingPathComponent:[BTBundleWriter fileNameForName:name]];
}

static NSString *nameOfProgram(BTProgramFile *file)
{
    NSString *name = [[file productName] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    return [name length] > 0 ? name : [[[file path] lastPathComponent] stringByDeletingPathExtension];
}

- (BTProgramChoice *)copyProgramInto:(BTPrefix *)prefix error:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    BTProgramFile *file = [BTProgramFile programFileWithPath:_path error:error];
    if (file == nil || !runsHere(file, error)) {
        return nil;
    }
    NSString *name = [_name length] > 0 ? _name : nameOfProgram(file);
    NSString *folder = [self programFolderNamed:name inPrefix:prefix];
    NSString *path = [folder stringByAppendingPathComponent:[_path lastPathComponent]];
    if (![fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:error]
        || ![fm copyItemAtPath:_path toPath:path error:error]) {
        return nil;
    }
    return [[[BTProgramChoice alloc] initWithName:name program:[prefix windowsPathForPath:path]
                                  isWindowProgram:[file kind] == BTProgramKindWindowed] autorelease];
}

- (BTProgramChoice *)copyFolder:(NSString *)source into:(BTPrefix *)prefix error:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *given = [_name length] > 0 ? _name : isFolder(_path) ? [_path lastPathComponent]
        : [[_path lastPathComponent] stringByDeletingPathExtension];
    BTProgramChoice *choice = nil;
    if (_pathInside != nil) {
        choice = [[[BTProgramChoice alloc] initWithName:given program:_pathInside isWindowProgram:YES] autorelease];
    } else {
        BTInstalledPrograms *programs = [[[BTInstalledPrograms alloc]
            initWithFolderNamed:given programs:programsInFolder(source)] autorelease];
        choice = [self choiceOf:[programs choices] needsAnswer:[programs needsAnswer] error:error];
    }
    BTProgramFile *file = choice == nil ? nil
        : [BTProgramFile programFileWithPath:[source stringByAppendingPathComponent:[choice program]] error:error];
    if (file == nil || !runsHere(file, error)) {
        return nil;
    }
    NSString *name = [_name length] > 0 ? _name : nameOfProgram(file);
    NSString *folder = [self programFolderNamed:name inPrefix:prefix];
    /* What was unpacked is not needed a second time. */
    if (![fm createDirectoryAtPath:[folder stringByDeletingLastPathComponent] withIntermediateDirectories:YES
                        attributes:nil error:error]
        || !(isFolder(_path) ? [fm copyItemAtPath:source toPath:folder error:error]
                             : [fm moveItemAtPath:source toPath:folder error:error])) {
        return nil;
    }
    return [[[BTProgramChoice alloc]
           initWithName:name
                program:[prefix windowsPathForPath:[folder stringByAppendingPathComponent:[choice program]]]
        isWindowProgram:[file kind] == BTProgramKindWindowed] autorelease];
}

/* Shortcuts have served their purpose; left on the desktop inside, they
   would move to the person's own. */
static void removeShortcutsFromDesktop(BTPrefix *prefix)
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *desktop = [NSString stringWithFormat:@"%@/drive_c/users/%@/Desktop", [prefix writableDirectory], [prefix userName]];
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
        [[_store wineDirectory] stringByAppendingPathComponent:@"lib/wine"] prefix:[prefix writableDirectory]
        searchFolders:[prefix searchFolders] error:error];
    [_missingFiles release];
    _missingFiles = [missing copy];
    return missing != nil;
}

/* A part can need another one, which shows only when it is there. */
- (BOOL)installPartsFor:(BTProgramChoice *)choice prefix:(BTPrefix *)prefix error:(NSError **)error
{
    NSMutableSet *tried = [NSMutableSet set];
    while (_partInstaller != nil) {
        NSMutableArray *needed = [NSMutableArray array];
        for (BTMissingFile *file in _missingFiles) {
            if ([file isNeededByProgram]) {
                [needed addObject:file];
            }
        }
        NSMutableArray *parts = [NSMutableArray array];
        NSArray *found = [_partInstaller partsForMissingFiles:needed];
        for (BTPartMatch *part in [found arrayByAddingObjectsFromArray:_knownParts ?: @[]]) {
            if (![tried containsObject:[part partIdentifier]]) {
                [parts addObject:part];
                [tried addObject:[part partIdentifier]];
            }
        }
        for (BTDotNetRuntime *runtime in [BTDotNetRuntime runtimesOfProgramAtPath:
            [prefix pathForWindowsPath:[choice program]]]) {
            if (![runtime isInstalledOnDrive:[[prefix writableDirectory] stringByAppendingPathComponent:@"drive_c"]]
                && ![tried containsObject:[runtime wingetIdentifier]]) {
                [tried addObject:[runtime wingetIdentifier]];
                [parts addObject:[BTPartMatch matchWithTitle:[runtime title] winget:[runtime wingetIdentifier]
                                                architecture:[runtime architecture]]];
            }
        }
        if ([parts count] == 0) {
            return YES;
        }
        if (![_partInstaller findDownloadSizesOfParts:parts error:error]) {
            return NO;
        }
        BTPartsAnswer answer = _partsQuestion == nil ? BTPartsInstall : _partsQuestion(parts);
        if (answer == BTPartsCancel) {
            return fail(error, BTInstallationErrorCanceled, NSLocalizedString(@"Canceled.", @"Error"));
        }
        if (answer == BTPartsSkip) {
            return YES;
        }
        for (BTPartMatch *part in parts) {
            [self tell:[NSString stringWithFormat:
                NSLocalizedString(@"Installing the %@...", @"Installation status with a part"), [part titleWithSize]]];
            if (![_partInstaller installPart:part inPrefix:prefix error:error] || ![self goesOnWithError:error]) {
                return NO;
            }
        }
        if (![self findMissingFilesFor:choice prefix:prefix error:error]) {
            return NO;
        }
    }
    return YES;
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
    if (![choice isWindowProgram]) {
        [info setObject:@YES forKey:BTConsoleKey];
    }
    NSMutableDictionary *openArguments = [NSMutableDictionary dictionary];
    for (BTDocumentType *type in types) {
        for (NSString *extension in [type openArguments] != nil ? [type extensions] : nil) {
            [openArguments setObject:[type openArguments] forKey:extension];
        }
    }
    if ([openArguments count] > 0) {
        [info setObject:openArguments forKey:BTOpenArgumentsKey];
    }
    if ([[choice arguments] count] > 0) {
        [info setObject:[choice arguments] forKey:BTArgumentsKey];
    }
    if ([choice workingFolder] != nil && [prefix pathForWindowsPath:[choice workingFolder]] != nil) {
        [info setObject:[choice workingFolder] forKey:BTWorkingFolderKey];
    }
    if ([version length] > 0) {
        [info setObject:version forKey:@"NSApplicationVersion"];
    }
    if (_environment != nil) {
        [info setObject:_environment forKey:BTEnvironmentKey];
    }
    if (_hiddenLibraries != nil) {
        [info setObject:_hiddenLibraries forKey:BTHiddenLibrariesKey];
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
    [self tell:NSLocalizedString(@"Preparing Windows...", @"Installation status")];
    BTPrefix *prefix = [_store freshPrefixInDirectory:[writer windowsDirectory] error:error];
    if (prefix == nil
        || (_userSettings != nil && ![prefix addUserSettings:_userSettings error:error])
        || ![self goesOnWithError:error]) {
        return NO;
    }
    for (NSString *package in _partInstaller == nil ? nil : [BTPartInstaller neededPackages:_packageDependencies]) {
        [self tell:[NSString stringWithFormat:
            NSLocalizedString(@"Installing the %@...", @"Installation status with a part"), package]];
        if (![_partInstaller installPackage:package architecture:BTArchitectureX86_64 inPrefix:prefix error:error] || ![self goesOnWithError:error]) {
            return NO;
        }
    }
    NSString *unpacked = [[[writer windowsDirectory] stringByDeletingLastPathComponent]
        stringByAppendingPathComponent:@"Unpacked"];
    NSString *installer = _isInstaller ? _path : nil;
    NSString *source = nil;
    if (isFolder(_path) || [BTZipFile isZipFileAtPath:_path]) {
        source = [self sourceFolderUnpackedAt:unpacked error:error];
        if (source == nil || ![self goesOnWithError:error]) {
            return NO;
        }
        installer = _pathInside == nil ? installerInFolder(source)
            : _isInstaller ? [source stringByAppendingPathComponent:_pathInside] : nil;
    }
    BTProgramChoice *choice = nil;
    NSString *name = _name;
    NSString *version = _version;
    if (installer != nil) {
        NSSet *files = filesInPrefix(prefix);
        NSDictionary *entries = uninstallEntries(prefix);
        [self tell:NSLocalizedString(@"Installing the program...", @"Installation status")];
        if (![self runInstaller:installer inPrefix:prefix files:files entries:entries error:error] || ![self goesOnWithError:error]) {
            return NO;
        }
        [self tell:NSLocalizedString(@"Looking at what was installed...", @"Installation status")];
        BTInstalledPrograms *installed = [self programsAddedTo:prefix files:files entries:entries];
        /* The list has an entry for each product, so it was asked for by name. */
        BOOL needsAnswer = [installed needsAnswer]
            && !(_catalogIdentifier != nil && [installed isFirstChoiceTheProduct]);
        choice = [self choiceOf:[installed choices] needsAnswer:needsAnswer error:error];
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
        choice = source != nil ? [self copyFolder:source into:prefix error:error]
            : [self copyProgramInto:prefix error:error];
        if (choice == nil) {
            return NO;
        }
        name = [choice name];
        if ([version length] == 0) {
            BTProgramFile *file = [BTProgramFile programFileWithPath:[prefix pathForWindowsPath:[choice program]]
                                                               error:NULL];
            version = [file productVersion];
        }
    }
    [[NSFileManager defaultManager] removeItemAtPath:unpacked error:NULL];
    if (![self findMissingFilesFor:choice prefix:prefix error:error]
        || ![self installPartsFor:choice prefix:prefix error:error]) {
        return NO;
    }

    [self tell:NSLocalizedString(@"Making the application...", @"Installation status")];
    [writer setName:name];
    removeShortcutsFromDesktop(prefix);
    NSString *resources = [[writer windowsDirectory] stringByDeletingLastPathComponent];
    NSMutableDictionary *info = [NSMutableDictionary dictionaryWithDictionary:
        [self infoForChoice:choice version:version prefix:prefix resources:resources error:error] ?: @{}];
    BOOL hasInfo = [info count] > 0;
    [info addEntriesFromDictionary:[_store infoForNewApplication]];
    NSString *iconFile = [prefix pathForWindowsPath:[choice iconPath]];
    NSData *icon = iconFile == nil ? nil : [BTIconFile PNGDataOfIcon:[choice iconIndex] inFile:iconFile];
    return hasInfo
        && [prefix finishWithPersonalFolders:_personalFolders error:error]
        && [_store copySourcesIntoFolder:[resources stringByAppendingPathComponent:BTSourcesFolderName] error:error]
        && [writer writeInfo:info iconPNG:icon launcher:_launcherPath error:error]
        && [self goesOnWithError:error]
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
