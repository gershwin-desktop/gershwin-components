/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTTestStore.h"

@implementation BTCatalog (Tests)

- (id)initWithPrograms:(NSArray *)programs
{
    self = [super init];
    if (self != nil) {
        _entries = [programs copy];
        _programs = [programs copy];
    }
    return self;
}

@end

@implementation BTProgramDescriptions (Tests)

- (BOOL)isAtRest
{
    @synchronized (self) {
        return !_isWorking;
    }
}

@end

@implementation BTTestStore

@synthesize gate = _gate;
@synthesize programs = _programs;
@synthesize newerPrograms = _newPrograms;
@synthesize fails = _fails;
@synthesize mostAtOnce = _mostAtOnce;

- (id)initWithDirectory:(NSString *)directory
{
    self = [super initWithDirectory:directory];
    if (self != nil) {
        _gate = [[NSLock alloc] init];
        _asked = [[NSMutableArray alloc] init];
        _date = [[NSDate alloc] init];
    }
    return self;
}

- (void)dealloc
{
    [_gate release];
    [_asked release];
    [_programs release];
    [_newPrograms release];
    [_date release];
    [super dealloc];
}

- (NSArray *)asked
{
    @synchronized (self) {
        return [NSArray arrayWithArray:_asked];
    }
}

- (BOOL)failWithError:(NSError **)error
{
    if (error != NULL) {
        *error = [NSError errorWithDomain:BTDownloadErrorDomain code:BTDownloadErrorFailed
            userInfo:@{NSLocalizedDescriptionKey: @"The server cannot be reached."}];
    }
    return NO;
}

- (BOOL)refreshWithError:(NSError **)error
{
    [_gate lock];
    [_gate unlock];
    if ([self fails]) {
        return [self failWithError:error];
    }
    if ([self newerPrograms] != nil) {
        [self setPrograms:[self newerPrograms]];
        @synchronized (self) {
            [_date release];
            _date = [[NSDate alloc] init];
        }
    }
    return YES;
}

- (NSDate *)catalogDate
{
    @synchronized (self) {
        return [self programs] != nil ? [[_date retain] autorelease] : nil;
    }
}

- (BTCatalog *)catalogWithError:(NSError **)error
{
    if ([self programs] == nil) {
        [self failWithError:error];
        return nil;
    }
    return [[[BTCatalog alloc] initWithPrograms:[self programs]] autorelease];
}

- (BTManifest *)manifestForEntry:(BTCatalogEntry *)entry error:(NSError **)error
{
    @synchronized (self) {
        [_asked addObject:[entry identifier]];
        _atOnce++;
        _mostAtOnce = MAX(_mostAtOnce, _atOnce);
    }
    [_gate lock];
    [_gate unlock];
    @synchronized (self) {
        _atOnce--;
    }
    if ([self fails]) {
        [self failWithError:error];
        return nil;
    }
    NSString *text = [NSString stringWithFormat:
        @"PackageIdentifier: %@\nPackageVersion: \"1.0\"\nPackageLocale: en-US\nPublisher: Maker\n"
        "PackageName: %@\nPackageUrl: https://github.com/Maker/%@\nLicense: Free\n"
        "ShortDescription: \"What %@\\n  does.\"\nIcons:\n- IconUrl: https://example.org/icon.png\n"
        "  IconFileType: png\n  IconSha256: %@\nInstallers:\n- Architecture: x64\n  InstallerType: inno\n"
        "  InstallerUrl: https://example.org/setup.exe\n  InstallerSha256: %@\n"
        "ManifestType: merged\nManifestVersion: 1.6.0\n",
        [entry identifier], [entry name], [entry name], [entry name],
        [entry versionListSHA256], [entry versionListSHA256]];
    return [BTManifest manifestWithData:[text dataUsingEncoding:NSUTF8StringEncoding] error:error];
}

@end

BOOL WaitUntil(BOOL (^condition)(void))
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:20];
    while (!condition()) {
        if ([end timeIntervalSinceNow] < 0) {
            return NO;
        }
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                 beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
        [pool release];
    }
    return YES;
}
