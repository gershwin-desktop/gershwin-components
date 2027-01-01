/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTCatalogStore.h"
#import "BTFolderLock.h"
#import "BWCachedDownload.h"
#import "BTLog.h"

static NSString * const BTListAddress = @"https://cdn.winget.microsoft.com/cache/source2.msix";

@implementation BTCatalogStore

+ (NSString *)defaultDirectory
{
    NSString *caches = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory,
                                                            NSUserDomainMask, YES) objectAtIndex:0];
    return [caches stringByAppendingPathComponent:@"Bottler"];
}

- (id)initWithDirectory:(NSString *)directory
{
    self = [super init];
    if (self != nil) {
        _directory = [directory copy];
    }
    return self;
}

- (void)dealloc
{
    [_directory release];
    [super dealloc];
}

- (NSString *)indexPath
{
    return [_directory stringByAppendingPathComponent:@"index.db"];
}

- (BOOL)refreshWithError:(NSError **)error
{
    BTFolderLock *lock = [BTFolderLock lockForFolder:_directory keepWaiting:nil error:error];
    if (lock == nil) {
        return NO;
    }
    /* Taking the list out is also the check that it is one: a sign-in page
       of a public network does not replace the last good list. */
    NSString *message = nil;
    [BTLog note:[NSString stringWithFormat:@"getting the list of programs from %@", BTListAddress]];
    BWDownloadResult result = [BWCachedDownload
        downloadURLString:BTListAddress
              toCachePath:[_directory stringByAppendingPathComponent:@"source2.msix"]
                validator:^BOOL(NSString *path) {
            return [BTCatalog extractIndexFromPackage:path toPath:[self indexPath] error:NULL];
        }
             errorMessage:&message];
    [lock unlock];
    if (result == BWDownloadFailed) {
        if (error != NULL) {
            *error = [NSError errorWithDomain:BTDownloadErrorDomain
                                         code:BTDownloadErrorFailed
                                     userInfo:@{NSLocalizedDescriptionKey: message}];
        }
        return NO;
    }
    return YES;
}

- (BTCatalog *)catalogWithError:(NSError **)error
{
    return [BTCatalog catalogWithIndexPath:[self indexPath] error:error];
}

- (NSDate *)catalogDate
{
    return [[[NSFileManager defaultManager] attributesOfItemAtPath:[self indexPath] error:NULL] fileModificationDate];
}

/* What is wrong where in the file is for the maker of the list; the person
   needs to know that another try will not help. */
static NSError *unreadable(NSError *problem)
{
    return [NSError errorWithDomain:[problem domain] code:[problem code] userInfo:@{
        NSLocalizedDescriptionKey: [NSString stringWithFormat:
            NSLocalizedString(@"The list describes this program in a form that cannot be read. (%@)",
                              @"Error with a technical reason, which is in English"),
            [problem localizedDescription]]}];
}

- (BTManifest *)manifestForEntry:(BTCatalogEntry *)entry error:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *work = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [[NSProcessInfo processInfo] globallyUniqueString]];
    NSString *listPath = [work stringByAppendingPathComponent:@"versions"];
    NSString *manifestPath = [work stringByAppendingPathComponent:@"manifest"];
    BTManifest *manifest = nil;
    NSError *problem = nil;
    BTCatalogVersion *newest = nil;
    if ([BTDownload downloadURLString:[[entry versionListURL] absoluteString]
                               toPath:listPath
                               sha256:[entry versionListSHA256]
                                 size:0
                             progress:nil
                                error:error]) {
        NSArray *versions = [entry versionsWithData:[NSData dataWithContentsOfFile:listPath] error:&problem];
        newest = [versions count] == 0 ? nil : [versions objectAtIndex:0];
    }
    if (newest != nil && [BTDownload downloadURLString:[[newest manifestURL] absoluteString]
                                                toPath:manifestPath
                                                sha256:[newest manifestSHA256]
                                                  size:0
                                              progress:nil
                                                 error:error]) {
        manifest = [BTManifest manifestWithData:[NSData dataWithContentsOfFile:manifestPath] error:&problem];
    }
    if (problem != nil && error != NULL) {
        *error = unreadable(problem);
    }
    [fm removeItemAtPath:work error:NULL];
    return manifest;
}

- (NSDate *)dateOfManifest:(BTManifest *)manifest
{
    NSURL *history = [BTManifest historyURLForIdentifier:[manifest identifier] version:[manifest version]];
    return history == nil ? nil : [BTCatalogStore dateWithHistory:[BTDownload dataOfURLString:[history absoluteString]]];
}

/* The value, or nil when it is of another kind than the web promised. */
static id valueIn(id map, NSString *key)
{
    return [map isKindOfClass:[NSDictionary class]] ? [map objectForKey:key] : nil;
}

+ (NSDate *)dateWithHistory:(NSData *)data
{
    id changes = data == nil ? nil : [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![changes isKindOfClass:[NSArray class]]) {
        return nil;
    }
    id text = valueIn(valueIn(valueIn([changes firstObject], @"commit"), @"committer"), @"date");
    NSDateFormatter *formatter = [[[NSDateFormatter alloc] init] autorelease];
    [formatter setLocale:[[[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"] autorelease]];
    [formatter setTimeZone:[NSTimeZone timeZoneForSecondsFromGMT:0]];
    [formatter setDateFormat:@"yyyy-MM-dd'T'HH:mm:ss'Z'"];
    return [text isKindOfClass:[NSString class]] ? [formatter dateFromString:text] : nil;
}

- (NSString *)downloadInstaller:(BTInstaller *)installer
                     intoFolder:(NSString *)folder
                       progress:(BTDownloadProgress)progress
                 unexpectedFile:(BTDownloadUnexpectedFile)unexpectedFile
                          error:(NSError **)error
{
    /* Some addresses end in a word such as "download".  Wine decides by the
       extension how to start a file, so the type has to give it. */
    NSString *name = [[[installer URL] path] lastPathComponent];
    NSString *type = [installer type];
    NSString *extension = [type isEqual:@"zip"] ? @"zip"
        : ([type isEqual:@"msi"] || [type isEqual:@"wix"]) ? @"msi" : @"exe";
    if (![[[name pathExtension] lowercaseString] isEqual:extension]) {
        name = [NSString stringWithFormat:@"%@.%@", [name length] > 1 ? name : @"setup", extension];
    }
    NSString *path = [folder stringByAppendingPathComponent:name];
    return [BTDownload downloadURLString:[[installer URL] absoluteString]
                                  toPath:path
                                  sha256:[installer sha256]
                                    size:0
                                progress:progress
                          unexpectedFile:unexpectedFile
                                   error:error] ? path : nil;
}

@end
