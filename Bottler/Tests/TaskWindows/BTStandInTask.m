/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTStandInTask.h"

@implementation BTStandInTask

@dynamic hasFinishedInstaller, hasEnded;
@synthesize standInMissingFiles = _standInMissingFiles;

- (id)initWithName:(NSString *)name script:(BTStandInScript)script
{
    self = [super initWithCatalogIdentifier:[@"Vendor." stringByAppendingString:name]];
    if (self != nil) {
        _script = [script copy];
    }
    return self;
}

- (void)dealloc
{
    [_script release];
    [_standInMissingFiles release];
    [super dealloc];
}

- (NSArray *)missingFiles
{
    return _standInMissingFiles;
}

- (BOOL)hasFinishedInstaller
{
    @synchronized (self) {
        return _hasFinishedInstaller;
    }
}

- (BOOL)hasEnded
{
    @synchronized (self) {
        return _hasEnded;
    }
}

- (void)finishInstaller
{
    @synchronized (self) {
        _hasFinishedInstaller = YES;
    }
}

- (NSString *)runWithError:(NSError **)error
{
    NSString *path = _script(self, error);
    @synchronized (self) {
        _hasEnded = YES;
    }
    return path;
}

+ (NSError *)cancellation
{
    return [NSError errorWithDomain:BTInstallationErrorDomain code:BTInstallationErrorCanceled
                           userInfo:@{NSLocalizedDescriptionKey: @"Canceled."}];
}

+ (BTPartMatch *)partWithTitle:(NSString *)title size:(long long)size
{
    BTPartMatch *part = [BTPartMatch matchWithTitle:title entry:@"entry" megabytes:0];
    [part setDownloadSize:size];
    return part;
}

+ (BTMissingFile *)missingFileNamed:(NSString *)name
{
    BTMissingFile *file = [[[BTMissingFile alloc] init] autorelease];
    [file setValue:name forKey:@"fileName"];
    [file setValue:@YES forKey:@"isNeededByProgram"];
    return file;
}

@end
