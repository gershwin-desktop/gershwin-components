/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTProgramNeighbors.h"
#import "BTInstallation.h"
#import "BTProgramFile.h"

@implementation BTProgramNeighbors

@synthesize folder = _folder;
@synthesize fileCount = _fileCount;
@synthesize size = _size;

/* A folder of downloads often holds several installers, which have nothing to
   do with each other. */
static BOOL isPartOfProgram(NSString *path)
{
    NSString *extension = [[path pathExtension] lowercaseString];
    return [extension isEqual:@"dll"] || [extension isEqual:@"ocx"]
        || ([extension isEqual:@"exe"] && [BTProgramFile programFileWithPath:path error:NULL] != nil
            && ![BTInstallation isInstallerAtPath:path]);
}

- (id)initWithFolder:(NSString *)folder
{
    self = [super init];
    if (self != nil) {
        _folder = [folder copy];
        NSDirectoryEnumerator *all = [[NSFileManager defaultManager] enumeratorAtPath:folder];
        while ([all nextObject] != nil) {
            NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
            NSDictionary *attributes = [all fileAttributes];
            if ([[attributes fileType] isEqual:NSFileTypeRegular]) {
                _fileCount++;
                _size += (long long)[attributes fileSize];
            }
            [pool release];
        }
    }
    return self;
}

- (void)dealloc
{
    [_folder release];
    [super dealloc];
}

+ (instancetype)neighborsOfProgramAtPath:(NSString *)path
{
    return [self neighborsOfProgramAtPath:path home:NSHomeDirectory()];
}

+ (instancetype)neighborsOfProgramAtPath:(NSString *)path home:(NSString *)home
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *full = [path isAbsolutePath] ? path : [[fm currentDirectoryPath] stringByAppendingPathComponent:path];
    full = [full stringByStandardizingPath];
    NSString *folder = [full stringByDeletingLastPathComponent];
    NSString *homePath = [[home stringByStandardizingPath] stringByAppendingString:@"/"];
    BOOL isFolder = NO;
    if ([folder isEqual:@"/"] || [homePath hasPrefix:[folder stringByAppendingString:@"/"]]
        || ![[[full pathExtension] lowercaseString] isEqual:@"exe"]
        || ![fm fileExistsAtPath:full isDirectory:&isFolder] || isFolder || [BTInstallation isInstallerAtPath:full]) {
        return nil;
    }
    for (NSString *name in [fm contentsOfDirectoryAtPath:folder error:NULL]) {
        if (![name isEqual:[full lastPathComponent]] && isPartOfProgram([folder stringByAppendingPathComponent:name])) {
            return [[[self alloc] initWithFolder:folder] autorelease];
        }
    }
    return nil;
}

@end
