/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTTask.h"
#import "BTBundleWriter.h"
#import "BTCatalogStore.h"
#import "BTFontRules.h"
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

- (BTWineStore *)storeWithError:(NSError **)error
{
#if !defined(__linux__) || !defined(__x86_64__)
    /* Better than 200 MB of programs this computer cannot run. */
    *error = errorWithText(NSLocalizedString(@"Windows programs cannot be used on this kind of computer yet.", @"Error"));
    return nil;
#endif
    NSString *path = [[NSBundle mainBundle] pathForResource:@"Wine" ofType:@"plist"];
    NSDictionary *wine = [NSDictionary dictionaryWithContentsOfFile:path];
    BTWineStore *store = [[[BTWineStore alloc] initWithDirectory:[BTWineStore defaultDirectory]
                                                         version:[wine objectForKey:@"Version"]] autorelease];
    if ([store isInstalled] && [[store changedFiles] count] == 0) {
        return store;
    }
    long long size = 0;
    for (NSDictionary *part in [wine objectForKey:@"Parts"]) {
        size += [[part objectForKey:@"Size"] longLongValue];
    }
    /* A damaged one was agreed to before. */
    if (![store isInstalled] && ![_delegate task:self mayDownloadSupportOfSize:size]) {
        *error = cancellation();
        return nil;
    }
    [_delegate task:self didBegin:
        NSLocalizedString(@"Downloading the software needed for Windows programs...", @"Status")];
    return [store installParts:[wine objectForKey:@"Parts"] progress:[self progress] error:error] ? store : nil;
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
- (BOOL)mayDownloadInstaller:(BTInstaller *)installer ofManifest:(BTManifest *)manifest fromList:(BTCatalogStore *)list
{
    NSDate *changed = nil;
    long long size = [BTDownload sizeOfURLString:[[installer URL] absoluteString] changeDate:&changed];
    if (size < largeDownload || changed == nil) {
        return YES;
    }
    NSDate *listed = [list dateOfManifest:manifest];
    return listed == nil || [changed compare:listed] != NSOrderedDescending
        || [_delegate task:self mayDownloadInstallerOfSize:size changedAt:changed];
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

/* Downloads into the folder and returns what is left to be done. */
- (BTInstallation *)installationFromCatalogWithStore:(BTWineStore *)store
                                            launcher:(NSString *)launcher
                                              folder:(NSString *)folder
                                               error:(NSError **)error
{
    BTCatalogStore *list = [[[BTCatalogStore alloc] initWithDirectory:[BTCatalogStore defaultDirectory]] autorelease];
    [_delegate task:self didBegin:NSLocalizedString(@"Looking for the program...", @"Status")];
    if (![list refreshWithError:error]) {
        return nil;
    }
    BTCatalog *catalog = [list catalogWithError:error];
    BTCatalogEntry *entry = catalog == nil ? nil : [self entryInCatalog:catalog error:error];
    BTManifest *manifest = entry == nil ? nil : [list manifestForEntry:entry error:error];
    if (manifest == nil) {
        return nil;
    }
    NSString *language = [[[NSUserDefaults standardUserDefaults] stringArrayForKey:@"NSLanguages"] firstObject];
    BTInstaller *installer = [manifest bestInstallerForLanguage:[NSLocale canonicalLanguageIdentifierFromString:
        language ?: @"en"]];
    if (installer == nil) {
        *error = errorWithText([NSString stringWithFormat:
            NSLocalizedString(@"%@ comes in a form that cannot be installed here.", @"Error with a program name"),
            [manifest name]]);
        return nil;
    }
    [self setName:[BTInstalledPrograms plainNameOfProduct:[manifest name]]];
    BTBundleWriter *writer = [[[BTBundleWriter alloc] initWithName:[self name]
                                                            folder:[BTInstallation defaultFolder]] autorelease];
    if (![writer checkDestinationWithError:error]) {
        return nil;
    }
    if (![self mayDownloadInstaller:installer ofManifest:manifest fromList:list]) {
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
    BTTestedPrograms *tested = [[[BTTestedPrograms alloc]
        initWithPath:[[NSBundle mainBundle] pathForResource:@"TestedPrograms" ofType:@"plist"] error:error] autorelease];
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
    [installation setSilentArguments:_isSilent ? [installer silentArguments] : nil];
    return installation;
}

- (NSString *)makeApplicationInFolder:(NSString *)folder error:(NSError **)error
{
    NSString *launcher = [[NSBundle mainBundle] pathForResource:@"BottlerLauncher" ofType:nil];
    if (_path != nil && ![BTInstallation checkFileAtPath:_path error:error]) {
        return nil;
    }
    BTWineStore *store = [self storeWithError:error];
    if (store == nil) {
        return nil;
    }
    BTInstallation *installation = nil;
    if (_path != nil) {
        installation = [[[BTInstallation alloc] initWithPath:_path store:store
                                                launcherPath:launcher] autorelease];
        if (_isSilent) {
            [installation setSilentArguments:
                [BTInstaller silentArgumentsForType:[BTInstallation installerTypeOfFileAtPath:_path]]];
        }
    } else {
        installation = [self installationFromCatalogWithStore:store launcher:launcher folder:folder error:error];
    }
    BTPartInstaller *parts = installation == nil ? nil : [[[BTPartInstaller alloc]
        initWithScriptPath:[[store wineDirectory] stringByAppendingPathComponent:@"share/bottler/winetricks"]
                 rulesPath:[[NSBundle mainBundle] pathForResource:@"PartRules" ofType:@"plist"]
            cacheDirectory:[[BTCatalogStore defaultDirectory] stringByAppendingPathComponent:@"Parts"]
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
