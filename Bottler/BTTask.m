/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTTask.h"
#import "BWToolPath.h"
#import "BTLinuxLayer.h"
#import "BTBundleWriter.h"
#import "BTCatalogStore.h"
#import "BTFontRules.h"
#import "BTProgramNeighbors.h"
#import "BTTestedPrograms.h"

static NSError *errorWithText(NSString *text)
{
    return [NSError errorWithDomain:@"io.github.gershwin-desktop.Bottler.Task" code:1
                           userInfo:@{NSLocalizedDescriptionKey: text}];
}

static NSError *cancellation(void)
{
    return [NSError errorWithDomain:BTInstallationErrorDomain code:BTInstallationErrorCanceled
                           userInfo:@{NSLocalizedDescriptionKey: NSLocalizedString(@"Canceled.", @"Error")}];
}

/* From here on it is worth asking before a download that may be in vain. */
static const long long largeDownload = 100000000;

@implementation BTTask

@synthesize delegate = _delegate;
@synthesize wantedProgram = _wantedProgram;
@synthesize isSilent = _isSilent;
@synthesize keepsUnfinished = _keepsUnfinished;
@synthesize path = _path;
@synthesize catalogIdentifier = _catalogIdentifier;
@synthesize missingFiles = _missingFiles;

+ (BOOL)isCancellation:(NSError *)error
{
    return ([[error domain] isEqual:BTInstallationErrorDomain] && [error code] == BTInstallationErrorCanceled)
        || ([[error domain] isEqual:BTPartInstallerErrorDomain] && [error code] == BTPartInstallerErrorCanceled)
        || ([[error domain] isEqual:BTDownloadErrorDomain] && [error code] == BTDownloadErrorCanceled);
}

- (id)initWithPath:(NSString *)path
{
    self = [super init];
    if (self != nil) {
        _path = [path copy];
        _name = [[[path lastPathComponent] stringByDeletingPathExtension] copy];
    }
    return self;
}

- (id)initWithCatalogIdentifier:(NSString *)identifier
{
    self = [super init];
    if (self != nil) {
        _catalogIdentifier = [identifier copy];
        _name = [[[identifier componentsSeparatedByString:@"."] lastObject] copy];
    }
    return self;
}

- (void)dealloc
{
    [_path release];
    [_catalogIdentifier release];
    [_wantedProgram release];
    [_name release];
    [_missingFiles release];
    [_installation release];
    [_manifest release];
    [_installer release];
    [_downloadSize release];
    [super dealloc];
}

- (NSString *)name
{
    @synchronized (self) {
        return [[_name retain] autorelease];
    }
}

- (void)setName:(NSString *)name
{
    @synchronized (self) {
        [_name autorelease];
        _name = [name copy];
    }
    [_delegate taskDidLearnName:self];
}

- (void)cancel
{
    @synchronized (self) {
        _isCanceled = YES;
        [_installation cancel];
    }
}

- (BOOL)isCanceled
{
    @synchronized (self) {
        return _isCanceled;
    }
}

- (void)finishInstaller
{
    @synchronized (self) {
        [_installation finishInstaller];
    }
}

- (BTDownloadProgress)progress
{
    return [[^BOOL (long long done, long long total) {
        [_delegate task:self didDownload:done of:total];
        return ![self isCanceled];
    } copy] autorelease];
}

#pragma mark - Steps

static NSDictionary *wine(void)
{
    return [NSDictionary dictionaryWithContentsOfFile:[[NSBundle mainBundle] pathForResource:@"Wine" ofType:@"plist"]];
}

static BTWineStore *wineStore(void)
{
    return [[[BTWineStore alloc] initWithDirectory:[BTWineStore defaultDirectory]
                                           version:[wine() objectForKey:@"Version"]] autorelease];
}

/* What all Windows programs share, as far as it is not here. */
static long long supportSize(void)
{
    long long size = 0;
    for (NSDictionary *part in [wineStore() isInstalled] ? nil : [wine() objectForKey:@"Parts"]) {
        size += [[part objectForKey:@"Size"] longLongValue];
    }
    return size;
}

static NSString *partsFolder(void)
{
    return [[BTCatalogStore defaultDirectory] stringByAppendingPathComponent:@"Parts"];
}

static BTTestedPrograms *testedPrograms(NSError **error)
{
    return [[[BTTestedPrograms alloc]
        initWithPath:[[NSBundle mainBundle] pathForResource:@"TestedPrograms" ofType:@"plist"] error:error] autorelease];
}

static BTInstaller *installerOf(BTManifest *manifest)
{
    NSString *language = [[[NSUserDefaults standardUserDefaults] stringArrayForKey:@"NSLanguages"] firstObject];
    return [manifest bestInstallerForLanguage:[NSLocale canonicalLanguageIdentifierFromString:language ?: @"en"]];
}

static BTDownloadSize *downloadSize(BTManifest *manifest, BTInstaller *installer)
{
    NSDate *changed = nil;
    long long program = [BTDownload sizeOfURLString:[[installer URL] absoluteString] changeDate:&changed];
    long long parts = [BTPartInstaller downloadSizeOfParts:[testedPrograms(NULL) partsForIdentifier:[manifest identifier]]
                                                  packages:[installer packageDependencies] cacheDirectory:partsFolder()];
    BTDownloadSize *size = [[[BTDownloadSize alloc] initWithProgram:program > 0 ? program : -1
                                                            support:supportSize() parts:parts] autorelease];
    [size setChangeDate:changed];
    return size;
}

+ (NSArray *)failedIdentifiers
{
    return [testedPrograms(NULL) failedIdentifiers];
}

+ (BTDownloadSize *)downloadSizeOfEntry:(BTCatalogEntry *)entry fromList:(BTCatalogStore *)list
{
    BTManifest *manifest = [list manifestForEntry:entry error:NULL];
    BTInstaller *installer = installerOf(manifest);
    return installer == nil ? nil : downloadSize(manifest, installer);
}

- (BOOL)runAsAdministrator:(NSArray *)command error:(NSError **)error
{
    NSString *sudo = BWToolPath(@"sudo");
    NSString *output = @"";
    int status = -1;
    if (sudo != nil) {
        NSTask *task = [[[NSTask alloc] init] autorelease];
        NSPipe *pipe = [NSPipe pipe];
        [task setLaunchPath:sudo];
        [task setArguments:[@[@"-A"] arrayByAddingObjectsFromArray:command]];
        [task setStandardInput:[NSFileHandle fileHandleWithNullDevice]];
        [task setStandardOutput:pipe];
        [task setStandardError:pipe];
        [task launch];
        NSData *data = [[pipe fileHandleForReading] readDataToEndOfFile];
        [task waitUntilExit];
        status = [task terminationStatus];
        output = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease] ?: @"";
    }
    if (status == 0) {
        return YES;
    }
    NSString *last = [[[output stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
        componentsSeparatedByString:@"\n"] lastObject];
    *error = errorWithText([NSString stringWithFormat:
        NSLocalizedString(@"This computer could not be prepared for Windows programs: %@", @"Error"), last]);
    return NO;
}

- (BOOL)prepareComputerWithError:(NSError **)error
{
    BOOL installsRuntime = NO;
    NSArray *commands = BTLinuxLayerPreparation(&installsRuntime);
    if ([commands count] == 0) {
        return YES;
    }
    if (![_delegate task:self mayPrepareComputerInstallingRuntime:installsRuntime]) {
        *error = cancellation();
        return NO;
    }
    [_delegate task:self didBegin:
        NSLocalizedString(@"Preparing this computer for Windows programs...", @"Status")];
    for (NSArray *command in commands) {
        if (![self runAsAdministrator:command error:error]) {
            return NO;
        }
    }
    return YES;
}

- (BOOL)checkComputerWithError:(NSError **)error
{
    if (![self prepareComputerWithError:error]) {
        return NO;
    }
    /* Before 200 MB of programs this computer cannot run. */
    NSString *problem = BTLinuxLayerProblem();
    if (problem != nil) {
        *error = errorWithText(problem);
        return NO;
    }
    return YES;
}

- (BTWineStore *)storeWithError:(NSError **)error
{
    BTWineStore *store = wineStore();
    if ([store isInstalled] && [[store changedFiles] count] == 0) {
        return store;
    }
    /* A damaged one was agreed to before. */
    if (![store isInstalled] && ![_delegate task:self mayDownloadSupportOfSize:supportSize() withProgram:_downloadSize]) {
        *error = cancellation();
        return nil;
    }
    [_delegate task:self didBegin:
        NSLocalizedString(@"Downloading the software needed for Windows programs...", @"Status")];
    return [store installParts:[wine() objectForKey:@"Parts"] progress:[self progress] error:error] ? store : nil;
}

- (BTCatalogEntry *)entryInCatalog:(BTCatalog *)catalog error:(NSError **)error
{
    BTCatalogEntry *entry = [catalog entryWithIdentifier:_catalogIdentifier];
    if (entry == nil) {
        NSMutableArray *similar = [NSMutableArray array];
        for (BTCatalogEntry *other in [catalog programs]) {
            if ([similar count] < 10
                && ([[other name] rangeOfString:_catalogIdentifier options:NSCaseInsensitiveSearch].length > 0
                    || [[other moniker] isEqual:[_catalogIdentifier lowercaseString]])) {
                [similar addObject:[other identifier]];
            }
        }
        NSString *text = [NSString stringWithFormat:
            NSLocalizedString(@"There is no program \"%@\" in the list.", @"Error"), _catalogIdentifier];
        if ([similar count] > 0) {
            text = [text stringByAppendingFormat:@" %@", [NSString stringWithFormat:
                NSLocalizedString(@"Did you mean one of these: %@?", @"Error, with a list"),
                [similar componentsJoinedByString:@", "]]];
        }
        *error = errorWithText(text);
    }
    return entry;
}

/* Only a hint: servers may know no date, and the same file can have a new one. */
- (BOOL)mayDownloadInstallerFromList:(BTCatalogStore *)list
{
    NSDate *changed = [_downloadSize changeDate];
    if ([_downloadSize program] < largeDownload || changed == nil) {
        return YES;
    }
    NSDate *listed = [list dateOfManifest:_manifest];
    return listed == nil || [changed compare:listed] != NSOrderedDescending
        || [_delegate task:self mayDownloadInstallerOfSize:[_downloadSize program] changedAt:changed];
}

- (BTDownloadUnexpectedFile)unexpectedFileFromURL:(NSURL *)url
{
    return [[^BOOL (NSString *path, NSError **error) {
        if (![BTInstallation checkFileAtPath:path error:NULL]) {
            *error = errorWithText([NSString stringWithFormat:NSLocalizedString(
                @"%@ sent something else than an installer, perhaps a web page or an incomplete file. Try again later.",
                @"Error with server"), [url host]]);
            return NO;
        }
        switch ([_delegate taskDidGetUnexpectedFile:self]) {
            case BTUnexpectedFileInstall:
                return ![self isCanceled];
            case BTUnexpectedFileCancel:
                *error = cancellation();
                break;
            case BTUnexpectedFileRefuse:
                break;
        }
        return NO;
    } copy] autorelease];
}

/* Finds out what there is to download. */
- (BOOL)findInstallerInList:(BTCatalogStore *)list error:(NSError **)error
{
    [_delegate task:self didBegin:NSLocalizedString(@"Looking for the program...", @"Status")];
    if (![list refreshWithError:error]) {
        return NO;
    }
    BTCatalog *catalog = [list catalogWithError:error];
    BTCatalogEntry *entry = catalog == nil ? nil : [self entryInCatalog:catalog error:error];
    _manifest = entry == nil ? nil : [[list manifestForEntry:entry error:error] retain];
    if (_manifest == nil) {
        return NO;
    }
    _installer = [installerOf(_manifest) retain];
    if (_installer == nil) {
        *error = errorWithText([NSString stringWithFormat:
            NSLocalizedString(@"%@ comes in a form that cannot be installed here.", @"Error with a program name"),
            [_manifest name]]);
        return NO;
    }
    [self setName:[BTInstalledPrograms plainNameOfProduct:[_manifest name]]];
    BTBundleWriter *writer = [[[BTBundleWriter alloc] initWithName:[self name]
                                                            folder:[BTInstallation defaultFolder]] autorelease];
    if (![writer checkDestinationWithError:error]) {
        return NO;
    }
    BTTestedPrograms *tested = testedPrograms(error);
    if (tested == nil) {
        return NO;
    }
    if ([[tested failedIdentifiers] containsObject:[_manifest identifier]]
        && ![_delegate taskMayInstallFailedProgram:self]) {
        *error = cancellation();
        return NO;
    }
    _downloadSize = [downloadSize(_manifest, _installer) retain];
    [_delegate task:self didBegin:[_downloadSize text]];
    return YES;
}

/* Downloads into the folder and returns what is left to be done. */
- (BTInstallation *)installationFromList:(BTCatalogStore *)list
                                   store:(BTWineStore *)store
                                launcher:(NSString *)launcher
                                  folder:(NSString *)folder
                                   error:(NSError **)error
{
    BTManifest *manifest = _manifest;
    BTInstaller *installer = _installer;
    if (![self mayDownloadInstallerFromList:list]) {
        *error = cancellation();
        return nil;
    }
    [_delegate task:self didBegin:[NSString stringWithFormat:
        NSLocalizedString(@"Downloading %@ %@...", @"Status with name and version"), [manifest name], [manifest version]]];
    NSString *path = [list downloadInstaller:installer intoFolder:folder progress:[self progress]
                              unexpectedFile:[self unexpectedFileFromURL:[installer URL]] error:error];
    if (path == nil) {
        return nil;
    }
    BTTestedPrograms *tested = testedPrograms(error);
    if (tested == nil) {
        return nil;
    }
    BTInstallation *installation = [[[BTInstallation alloc] initWithPath:path store:store
                                                            launcherPath:launcher] autorelease];
    [installation setIsInstaller:![[installer effectiveType] isEqual:@"portable"]];
    if ([[installer type] isEqual:@"zip"]) {
        [installation setPathInside:[[installer nestedPaths] firstObject]];
    }
    [installation setName:[self name]];
    [installation setVersion:[manifest version]];
    [installation setCatalogIdentifier:[manifest identifier]];
    [installation setKnownParts:[tested partsForIdentifier:[manifest identifier]]];
    [installation setEnvironment:[tested environmentForIdentifier:[manifest identifier]]];
    [installation setHiddenLibraries:[tested hiddenLibrariesForIdentifier:[manifest identifier]]];
    [installation setPackageDependencies:[installer packageDependencies]];
    [installation setSuccessCodes:[installer successCodes]];
    [installation setInstallerArguments:[installer customArguments]];
    [installation setSilentArguments:_isSilent ? [installer silentArgumentsForFolder:
        [@"C:\\Program Files\\" stringByAppendingString:[BTBundleWriter fileNameForName:[self name]]]] : nil];
    return installation;
}

- (NSString *)makeApplicationInFolder:(NSString *)folder error:(NSError **)error
{
    NSString *launcher = [[NSBundle mainBundle] pathForResource:@"BottlerLauncher" ofType:nil];
    if (_path != nil && ![BTInstallation checkFileAtPath:_path error:error]) {
        return nil;
    }
    BTProgramNeighbors *neighbors = _path == nil ? nil : [BTProgramNeighbors neighborsOfProgramAtPath:_path];
    BTFolderAnswer answer = neighbors == nil ? BTFolderAnswerOnlyFile : [_delegate task:self askForFolder:neighbors];
    if (answer == BTFolderAnswerCancel) {
        *error = cancellation();
        return nil;
    }
    BTCatalogStore *list = [[[BTCatalogStore alloc] initWithDirectory:[BTCatalogStore defaultDirectory]] autorelease];
    if (![self checkComputerWithError:error] || (_path == nil && ![self findInstallerInList:list error:error])) {
        return nil;
    }
    BTWineStore *store = [self storeWithError:error];
    if (store == nil) {
        return nil;
    }
    BTInstallation *installation = nil;
    if (_path != nil) {
        BOOL isWhole = answer == BTFolderAnswerWhole;
        installation = [[[BTInstallation alloc] initWithPath:isWhole ? [neighbors folder] : _path store:store
                                                launcherPath:launcher] autorelease];
        if (isWhole) {
            [installation setPathInside:[_path lastPathComponent]];
        }
        if (_isSilent) {
            [installation setSilentArguments:
                [BTInstaller silentArgumentsForType:[BTInstallation installerTypeOfFileAtPath:_path]]];
        }
    } else {
        installation = [self installationFromList:list store:store launcher:launcher folder:folder error:error];
    }
    BTPartInstaller *parts = installation == nil ? nil : [[[BTPartInstaller alloc]
        initWithScriptPath:[[store wineDirectory] stringByAppendingPathComponent:@"share/bottler/winetricks"]
                 rulesPath:[[NSBundle mainBundle] pathForResource:@"PartRules" ofType:@"plist"]
            cacheDirectory:partsFolder()
                     error:error] autorelease];
    NSString *fonts = parts == nil ? nil : [BTFontRules registryTextWithRules:[NSArray arrayWithContentsOfFile:
        [[NSBundle mainBundle] pathForResource:@"Fonts" ofType:@"plist"]] error:error];
    if (fonts == nil) {
        return nil;
    }
    [installation setUserSettings:fonts];
    [installation setPartInstaller:parts];
    [installation setPartsQuestion:^BTPartsAnswer (NSArray *missing) {
        return [_delegate task:self askForParts:missing];
    }];
    [installation setWantedProgram:_wantedProgram];
    [installation setKeepsUnfinished:_keepsUnfinished];
    [installation setStatus:^(NSString *text) {
        [_delegate task:self didBegin:text];
    }];
    [installation setInstallerShown:^(BOOL isShown) {
        [_delegate task:self installerIsShown:isShown];
    }];
    [installation setChooser:^BTProgramChoice *(NSArray *choices) {
        return [_delegate task:self chooseProgram:choices];
    }];
    @synchronized (self) {
        _installation = [installation retain];
        if (_isCanceled) {
            [_installation cancel];
        }
    }
    NSString *path = [installation runWithError:error];
    _missingFiles = [[installation missingFiles] copy];
    /* Its blocks hold this object. */
    @synchronized (self) {
        [_installation autorelease];
        _installation = nil;
    }
    if (path != nil) {
        [self setName:[[path lastPathComponent] stringByDeletingPathExtension]];
    }
    return path;
}

- (NSString *)runWithError:(NSError **)error
{
    NSError *problem = nil;
    NSString *path = nil;
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([[[NSProcessInfo processInfo] environment] objectForKey:@"DISPLAY"] == nil) {
        problem = errorWithText(NSLocalizedString(
            @"There is no display. Windows installers need one, even when they show nothing.", @"Error"));
    } else {
        NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"Bottler-%@", [[NSProcessInfo processInfo] globallyUniqueString]]];
        if ([fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:&problem]) {
            path = [self makeApplicationInFolder:folder error:&problem];
            [fm removeItemAtPath:folder error:NULL];
        }
    }
    if (path == nil && error != NULL) {
        *error = problem;
    }
    return path;
}

@end
