/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTProgramDescriptions.h"
#import "BTNativePrograms.h"

static NSString * const BTLanguageKey = @"Language";
static NSString * const BTProgramsKey = @"Programs";
static NSString * const BTVersionsKey = @"VersionListSHA256";
static NSString * const BTTextKey = @"Description";
static NSString * const BTLicenseKey = @"License";
static NSString * const BTRepositoriesKey = @"Repositories";
static NSString * const BTDetailsKey = @"Details";
static NSString * const BTIconURLKey = @"IconURL";
static NSString * const BTIconSHA256Key = @"IconSHA256";

static NSString *OneLine(NSString *text)
{
    NSMutableArray *words = [NSMutableArray array];
    for (NSString *word in [text componentsSeparatedByCharactersInSet:
             [NSCharacterSet whitespaceAndNewlineCharacterSet]]) {
        if ([word length] > 0) {
            [words addObject:word];
        }
    }
    return [words componentsJoinedByString:@" "];
}

/* The file lies in a folder anyone can empty or damage. */
static BOOL IsRecord(id record)
{
    if (![record isKindOfClass:[NSDictionary class]]
        || ![[record objectForKey:BTRepositoriesKey] isKindOfClass:[NSArray class]]) {
        return NO;
    }
    for (NSString *key in @[BTTextKey, BTLicenseKey, BTIconURLKey, BTIconSHA256Key]) {
        if (![[record objectForKey:key] isKindOfClass:[NSString class]]) {
            return NO;
        }
    }
    NSDictionary *details = [record objectForKey:BTDetailsKey];
    if (![details isKindOfClass:[NSDictionary class]]) {
        return NO;
    }
    for (NSString *key in details) {
        if (![[details objectForKey:key] isKindOfClass:[NSString class]]) {
            return NO;
        }
    }
    return YES;
}

@implementation BTProgramDescriptions

@synthesize delegate = _delegate;

+ (NSString *)defaultPath
{
    return [[BTCatalogStore defaultDirectory] stringByAppendingPathComponent:@"Descriptions.plist"];
}

+ (NSString *)defaultLanguage
{
    NSString *language = [[[NSUserDefaults standardUserDefaults] stringArrayForKey:@"NSLanguages"] firstObject];
    return [NSLocale canonicalLanguageIdentifierFromString:language ?: @"en"];
}

- (id)initWithStore:(BTCatalogStore *)store path:(NSString *)path language:(NSString *)language
{
    self = [super init];
    if (self != nil) {
        _store = [store retain];
        _path = [path copy];
        _language = [language copy];
        _programs = [[NSMutableDictionary alloc] init];
        _failed = [[NSMutableSet alloc] init];
        NSDictionary *kept = [NSDictionary dictionaryWithContentsOfFile:path];
        id programs = [kept objectForKey:BTProgramsKey];
        if ([[kept objectForKey:BTLanguageKey] isEqual:language] && [programs isKindOfClass:[NSDictionary class]]) {
            for (NSString *identifier in programs) {
                NSDictionary *record = [programs objectForKey:identifier];
                if (IsRecord(record)) {
                    [_programs setObject:record forKey:identifier];
                }
            }
        }
    }
    return self;
}

- (void)dealloc
{
    [_store release];
    [_path release];
    [_language release];
    [_programs release];
    [_failed release];
    [_wishes release];
    [super dealloc];
}

- (NSDictionary *)recordForEntry:(BTCatalogEntry *)entry
{
    @synchronized (self) {
        return [[[_programs objectForKey:[entry identifier]] retain] autorelease];
    }
}

/* An empty text is kept too, or the manifest would be fetched again and again. */
- (NSString *)textForKey:(NSString *)key ofEntry:(BTCatalogEntry *)entry
{
    NSString *text = [[self recordForEntry:entry] objectForKey:key];
    return [text length] > 0 ? text : nil;
}

- (NSString *)descriptionForEntry:(BTCatalogEntry *)entry
{
    return [self textForKey:BTTextKey ofEntry:entry];
}

- (NSString *)licenseForEntry:(BTCatalogEntry *)entry
{
    return [self textForKey:BTLicenseKey ofEntry:entry];
}

- (NSDictionary *)detailsForEntry:(BTCatalogEntry *)entry
{
    return [[self recordForEntry:entry] objectForKey:BTDetailsKey];
}

- (NSArray *)repositoriesForEntry:(BTCatalogEntry *)entry
{
    return [[self recordForEntry:entry] objectForKey:BTRepositoriesKey];
}

- (NSString *)iconURLStringForEntry:(BTCatalogEntry *)entry
{
    return [self textForKey:BTIconURLKey ofEntry:entry];
}

- (NSString *)iconSHA256ForEntry:(BTCatalogEntry *)entry
{
    return [self textForKey:BTIconSHA256Key ofEntry:entry];
}

#pragma mark Fetching

- (void)wishForEntries:(NSArray *)entries
{
    @synchronized (self) {
        [_wishes release];
        _wishes = [entries copy];
        if (!_isWorking && [self nextWish] != nil) {
            _isWorking = YES;
            [NSThread detachNewThreadSelector:@selector(work) toTarget:self withObject:nil];
        }
    }
}

- (void)forgetFailures
{
    @synchronized (self) {
        [_failed removeAllObjects];
    }
}

/* An older description stays until the one of the new version is there. */
- (BTCatalogEntry *)nextWish
{
    for (BTCatalogEntry *entry in _wishes) {
        NSString *kept = [[_programs objectForKey:[entry identifier]] objectForKey:BTVersionsKey];
        if (![kept isEqual:[entry versionListSHA256]] && ![_failed containsObject:[entry identifier]]) {
            return entry;
        }
    }
    return nil;
}

- (void)work
{
    BOOL isDone = NO;
    while (!isDone) {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        BTCatalogEntry *entry = nil;
        NSDictionary *toKeep = nil;
        @synchronized (self) {
            entry = [[[self nextWish] retain] autorelease];
            if (entry == nil && _isChanged) {
                toKeep = [NSDictionary dictionaryWithObjectsAndKeys:_language, BTLanguageKey,
                    [NSDictionary dictionaryWithDictionary:_programs], BTProgramsKey, nil];
                _isChanged = NO;
            } else if (entry == nil) {
                _isWorking = NO;
                isDone = YES;
            }
        }
        if (entry != nil) {
            [self fetchEntry:entry];
        }
        /* It can be fetched again, so a full disk is no reason to complain. */
        [toKeep writeToFile:_path atomically:YES];
        [pool release];
    }
}

- (NSDictionary *)detailsOfManifest:(BTManifest *)manifest
{
    NSMutableDictionary *details = [NSMutableDictionary dictionary];
    for (NSString *key in @[@"Publisher", @"Description", @"PublisherUrl", @"PackageUrl", @"ReleaseNotesUrl",
                            @"PublisherSupportUrl", @"PrivacyUrl", @"LicenseUrl"]) {
        [details setValue:[manifest textForKey:key language:_language] forKey:key];
    }
    [details setValue:[manifest version] forKey:@"PackageVersion"];
    [details setValue:[[manifest bestInstallerForLanguage:_language] releaseDate] forKey:@"ReleaseDate"];
    return details;
}

- (void)fetchEntry:(BTCatalogEntry *)entry
{
    BTManifest *manifest = [_store manifestForEntry:entry error:NULL];
    @synchronized (self) {
        if (manifest == nil) {
            [_failed addObject:[entry identifier]];
            return;
        }
        NSString *iconSHA256 = @"";
        NSString *iconURLString = [manifest iconURLStringWithSHA256:&iconSHA256] ?: @"";
        NSDictionary *record = [NSDictionary dictionaryWithObjectsAndKeys:
            [entry versionListSHA256], BTVersionsKey,
            OneLine([manifest textForKey:@"ShortDescription" language:_language] ?: @""), BTTextKey,
            OneLine([manifest license] ?: @""), BTLicenseKey,
            [BTNativePrograms repositoriesOfManifest:manifest], BTRepositoriesKey,
            [self detailsOfManifest:manifest], BTDetailsKey,
            iconURLString, BTIconURLKey, iconSHA256, BTIconSHA256Key, nil];
        [_programs setObject:record forKey:[entry identifier]];
        _isChanged = YES;
    }
    [self performSelectorOnMainThread:@selector(tellDelegateOfEntry:) withObject:entry waitUntilDone:NO];
}

- (void)tellDelegateOfEntry:(BTCatalogEntry *)entry
{
    [_delegate programDescriptions:self didGetEntry:entry];
}

@end
