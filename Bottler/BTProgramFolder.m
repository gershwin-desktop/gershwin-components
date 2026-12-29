/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTProgramFolder.h"

@interface BTMissingFile ()
{
@public
    NSMutableArray *_loaders;
    NSMutableArray *_delayers;
}
- (id)initWithName:(NSString *)name architecture:(BTArchitecture)architecture;
- (void)finishWithNeeded:(NSSet *)needed;
@end

@implementation BTMissingFile

@synthesize fileName = _fileName;
@synthesize architecture = _architecture;
@synthesize loadedBy = _loadedBy;
@synthesize delayedBy = _delayedBy;
@synthesize isNeededByProgram = _isNeededByProgram;

- (id)initWithName:(NSString *)name architecture:(BTArchitecture)architecture
{
    self = [super init];
    if (self != nil)
    {
        _fileName = [name copy];
        _architecture = architecture;
        _loaders = [[NSMutableArray alloc] init];
        _delayers = [[NSMutableArray alloc] init];
    }
    return self;
}

- (void)dealloc
{
    [_fileName release];
    [_loadedBy release];
    [_delayedBy release];
    [_loaders release];
    [_delayers release];
    [super dealloc];
}

- (void)finishWithNeeded:(NSSet *)needed
{
    _loadedBy = [[_loaders sortedArrayUsingSelector:@selector(compare:)] copy];
    _delayedBy = [[_delayers sortedArrayUsingSelector:@selector(compare:)] copy];
    for (NSString *path in _loadedBy)
    {
        if ([needed containsObject:path])
        {
            _isNeededByProgram = YES;
        }
    }
}

- (BOOL)isOnlyDelayed
{
    return [_loadedBy count] == 0;
}

- (NSComparisonResult)compare:(BTMissingFile *)other
{
    if (_architecture != [other architecture])
    {
        return _architecture < [other architecture] ? NSOrderedAscending : NSOrderedDescending;
    }
    return [_fileName compare:[other fileName]];
}

@end

@implementation BTProgramFolder

@synthesize path = _path;
@synthesize files = _files;
@synthesize unreadable = _unreadable;

static BOOL IsProgramName(NSString *name)
{
    NSString *extension = [[name pathExtension] lowercaseString];
    return [extension isEqualToString:@"exe"] || [extension isEqualToString:@"dll"]
        || [extension isEqualToString:@"ocx"];
}

static NSError *CannotRead(NSString *path)
{
    return [NSError errorWithDomain:NSCocoaErrorDomain
                               code:NSFileReadUnknownError
                           userInfo:[NSDictionary dictionaryWithObject:
                               [NSString stringWithFormat:NSLocalizedString(@"The folder \"%@\" cannot be read.", @"Error with a path"),
                                   path]
                                                                forKey:NSLocalizedDescriptionKey]];
}

+ (instancetype)folderWithPath:(NSString *)path error:(NSError **)error
{
    NSFileManager *manager = [NSFileManager defaultManager];
    BOOL isFolder = NO;
    if (![manager fileExistsAtPath:path isDirectory:&isFolder] || !isFolder)
    {
        if (error != NULL)
        {
            *error = CannotRead(path);
        }
        return nil;
    }
    BTProgramFolder *folder = [[[self alloc] init] autorelease];
    folder->_path = [path copy];
    NSMutableDictionary *files = [NSMutableDictionary dictionary];
    NSMutableDictionary *unreadable = [NSMutableDictionary dictionary];
    NSMutableDictionary *byName = [NSMutableDictionary dictionary];
    NSDirectoryEnumerator *walk = [manager enumeratorAtPath:path];
    NSString *relative;
    while ((relative = [walk nextObject]) != nil)
    {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        if ([[walk fileAttributes] fileType] == NSFileTypeRegular)
        {
            NSString *name = [[relative lastPathComponent] lowercaseString];
            NSMutableArray *paths = [byName objectForKey:name];
            if (paths == nil)
            {
                paths = [NSMutableArray array];
                [byName setObject:paths forKey:name];
            }
            [paths addObject:relative];
            if (IsProgramName(name))
            {
                NSError *problem = nil;
                BTProgramFile *file = [BTProgramFile programFileWithPath:
                    [path stringByAppendingPathComponent:relative] error:&problem];
                if (file != nil)
                {
                    [files setObject:file forKey:relative];
                }
                else
                {
                    [unreadable setObject:problem forKey:relative];
                }
            }
        }
        [pool release];
    }
    folder->_files = [files copy];
    folder->_unreadable = [unreadable copy];
    folder->_pathsByName = [byName copy];
    folder->_otherFiles = [[NSMutableDictionary alloc] init];
    return folder;
}

- (void)dealloc
{
    [_path release];
    [_files release];
    [_unreadable release];
    [_pathsByName release];
    [_otherFiles release];
    [super dealloc];
}

- (NSArray *)programPaths
{
    NSMutableArray *paths = [NSMutableArray array];
    for (NSString *path in _files)
    {
        if ([[[path pathExtension] lowercaseString] isEqualToString:@"exe"])
        {
            [paths addObject:path];
        }
    }
    return [paths sortedArrayUsingSelector:@selector(compare:)];
}

/* The files of the folder that an import of this name can be answered by.
   Libraries may have any extension (Delphi packages, codecs), so those are
   read here, when something asks for them. */
- (NSArray *)pathsForName:(NSString *)name architecture:(BTArchitecture)architecture
{
    NSMutableArray *found = [NSMutableArray array];
    for (NSString *relative in [_pathsByName objectForKey:name])
    {
        BTProgramFile *file = [_files objectForKey:relative];
        if (file == nil)
        {
            file = [_otherFiles objectForKey:relative];
        }
        if (file == nil && !IsProgramName(name))
        {
            file = [BTProgramFile programFileWithPath:[_path stringByAppendingPathComponent:relative] error:NULL];
            if (file != nil)
            {
                [_otherFiles setObject:file forKey:relative];
            }
        }
        if ([file architecture] == architecture)
        {
            [found addObject:relative];
        }
    }
    return found;
}

/* All files that are loaded when the programs of the folder start. */
- (NSSet *)filesLoadedByPrograms
{
    NSMutableSet *loaded = [NSMutableSet set];
    NSMutableArray *waiting = [NSMutableArray array];
    for (NSString *path in [self programPaths])
    {
        [loaded addObject:path];
        [waiting addObject:path];
    }
    while ([waiting count] > 0)
    {
        NSString *path = [[[waiting lastObject] retain] autorelease];
        [waiting removeLastObject];
        BTProgramFile *file = [_files objectForKey:path];
        if (file == nil)
        {
            file = [_otherFiles objectForKey:path];
        }
        for (NSString *name in [file importedNames])
        {
            for (NSString *next in [self pathsForName:name architecture:[file architecture]])
            {
                if (![loaded containsObject:next])
                {
                    [loaded addObject:next];
                    [waiting addObject:next];
                }
            }
        }
    }
    return loaded;
}

static NSSet *NamesInFolder(NSString *path)
{
    NSArray *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:path error:NULL];
    if (names == nil)
    {
        return nil;
    }
    NSMutableSet *set = [NSMutableSet setWithCapacity:[names count]];
    for (NSString *name in names)
    {
        [set addObject:[name lowercaseString]];
    }
    return set;
}

+ (NSSet *)namesInWineFolder:(NSString *)wineFolder architecture:(BTArchitecture)architecture error:(NSError **)error
{
    NSString *part = architecture == BTArchitectureX86 ? @"i386-windows" : @"x86_64-windows";
    NSString *path = [wineFolder stringByAppendingPathComponent:part];
    NSSet *names = NamesInFolder(path);
    if (names == nil && error != NULL)
    {
        *error = CannotRead(path);
    }
    return names;
}

/* The runtimes of Visual C++ 2005 and 2008 are kept side by side, in folders
   named by architecture. */
static NSSet *NamesInPrefix(NSString *prefix, BTArchitecture architecture)
{
    NSString *windows = [prefix stringByAppendingPathComponent:@"drive_c/windows"];
    NSFileManager *manager = [NSFileManager defaultManager];
    BOOL has64 = [manager fileExistsAtPath:[windows stringByAppendingPathComponent:@"syswow64"]];
    NSMutableSet *names = [NSMutableSet set];
    if (architecture == BTArchitectureX86 && has64)
    {
        [names unionSet:NamesInFolder([windows stringByAppendingPathComponent:@"syswow64"])];
    }
    else if ((architecture == BTArchitectureX86) != has64)
    {
        NSSet *system = NamesInFolder([windows stringByAppendingPathComponent:@"system32"]);
        if (system != nil)
        {
            [names unionSet:system];
        }
    }
    NSString *shared = [windows stringByAppendingPathComponent:@"winsxs"];
    NSString *start = architecture == BTArchitectureX86 ? @"x86_" : @"amd64_";
    for (NSString *assembly in [manager contentsOfDirectoryAtPath:shared error:NULL])
    {
        if ([[assembly lowercaseString] hasPrefix:start])
        {
            NSSet *inside = NamesInFolder([shared stringByAppendingPathComponent:assembly]);
            if (inside != nil)
            {
                [names unionSet:inside];
            }
        }
    }
    return names;
}

/* Such a folder can hold libraries of both kinds side by side. */
static NSSet *NamesOfLibraries(NSString *folder, BTArchitecture architecture)
{
    NSMutableSet *names = [NSMutableSet set];
    for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:folder error:NULL])
    {
        if (IsProgramName([name lowercaseString])
            && [[BTProgramFile programFileWithPath:[folder stringByAppendingPathComponent:name] error:NULL] architecture]
               == architecture)
        {
            [names addObject:[name lowercaseString]];
        }
    }
    return names;
}

- (NSArray *)missingFilesWithWineFolder:(NSString *)wineFolder
                                 prefix:(NSString *)prefix
                          searchFolders:(NSArray *)searchFolders
                                  error:(NSError **)error
{
    static const BTArchitecture architectures[2] = { BTArchitectureX86, BTArchitectureX86_64 };
    NSMutableArray *missing = [NSMutableArray array];
    NSSet *needed = [self filesLoadedByPrograms];
    for (int i = 0; i < 2; i++)
    {
        BTArchitecture architecture = architectures[i];
        NSSet *wine = [BTProgramFolder namesInWineFolder:wineFolder architecture:architecture error:error];
        if (wine == nil)
        {
            return nil;
        }
        NSMutableSet *present = [NSMutableSet setWithSet:wine];
        if (prefix != nil)
        {
            [present unionSet:NamesInPrefix(prefix, architecture)];
        }
        for (NSString *folder in searchFolders)
        {
            [present unionSet:NamesOfLibraries(folder, architecture)];
        }
        NSMutableDictionary *byName = [NSMutableDictionary dictionary];
        for (NSString *path in _files)
        {
            BTProgramFile *file = [_files objectForKey:path];
            if ([file architecture] != architecture || [file kind] == BTProgramKindDriver)
            {
                continue;
            }
            for (int delayed = 0; delayed < 2; delayed++)
            {
                for (NSString *name in delayed ? [file delayedNames] : [file importedNames])
                {
                    if ([present containsObject:name] || [name hasPrefix:@"api-ms-"] || [name hasPrefix:@"ext-ms-"]
                        || [[self pathsForName:name architecture:architecture] count] > 0)
                    {
                        continue;
                    }
                    BTMissingFile *entry = [byName objectForKey:name];
                    if (entry == nil)
                    {
                        entry = [[[BTMissingFile alloc] initWithName:name architecture:architecture] autorelease];
                        [byName setObject:entry forKey:name];
                    }
                    [delayed ? entry->_delayers : entry->_loaders addObject:path];
                }
            }
        }
        [missing addObjectsFromArray:[byName allValues]];
    }
    for (BTMissingFile *entry in missing)
    {
        [entry finishWithNeeded:needed];
    }
    return [missing sortedArrayUsingSelector:@selector(compare:)];
}

@end
