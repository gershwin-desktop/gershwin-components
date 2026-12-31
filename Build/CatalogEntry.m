/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "CatalogEntry.h"

@implementation CatalogEntry

/* Runs a program in a directory and waits for it; returns its exit status,
   or -1 when it could not be started. */
static int runTool(NSString *path, NSArray *arguments, NSString *directory)
{
    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:path];
    [task setArguments:arguments];
    if (directory) {
        [task setCurrentDirectoryPath:directory];
    }
    [task setStandardInput:[NSFileHandle fileHandleWithNullDevice]];
    [task setStandardOutput:[NSFileHandle fileHandleWithNullDevice]];
    [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
    int status = -1;
    @try {
        [task launch];
        [task waitUntilExit];
        status = [task terminationStatus];
    } @catch (NSException *e) {
        status = -1;
    }
    [task release];
    return status;
}

- (NSArray *)cloneArgumentsForURL:(NSString *)url directory:(NSString *)dir
{
    NSMutableArray *args = [NSMutableArray arrayWithObjects:@"clone", @"--depth=1", nil];
    if (self.submodules) {
        [args addObject:@"--recurse-submodules"];
    }
    if (self.branch) {
        [args addObjectsFromArray:@[@"--branch", self.branch]];
    }
    [args addObject:url];
    [args addObject:dir];
    return args;
}

- (BOOL)fetchLibrariesIntoDirectory:(NSString *)dir
                             output:(void (^)(NSString *line))output
{
    if ([self.libraries count] == 0) {
        return YES;
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *libsDir = [dir stringByAppendingPathComponent:@"Libraries"];
    [fm createDirectoryAtPath:libsDir withIntermediateDirectories:YES
                   attributes:nil error:NULL];

    NSString *git = nil;
    for (NSString *candidate in @[@"/usr/bin/git", @"/usr/local/bin/git", @"/bin/git"]) {
        if ([fm isExecutableFileAtPath:candidate]) {
            git = candidate;
            break;
        }
    }
    if (!git) {
        if (output) {
            output(@"Error: git not found");
        }
        return NO;
    }

    NSUInteger index = 0;
    for (NSString *url in self.libraries) {
        if (![url isKindOfClass:[NSString class]] || [url length] == 0) {
            continue;
        }
        NSString *name = [[url lastPathComponent] stringByDeletingPathExtension];
        /* The number keeps the listed order: the build takes the folders
           in sorted order, and a library may need the one before it. */
        index++;
        NSString *libDir = [libsDir stringByAppendingPathComponent:
            [NSString stringWithFormat:@"%02lu-%@", (unsigned long)index, name]];
        if (output) {
            output([NSString stringWithFormat:@"=== Cloning library %@ ===", url]);
        }
        if (runTool(git, @[@"clone", @"--depth=1", url, libDir], nil) != 0) {
            if (output) {
                output([NSString stringWithFormat:@"Error: could not clone %@", url]);
            }
            return NO;
        }
        /* The build only looks for a GNUmakefile in each library, so a
           library that generates its makefile is configured right away. */
        NSString *makefile = [libDir stringByAppendingPathComponent:@"GNUmakefile"];
        NSString *makefileIn = [libDir stringByAppendingPathComponent:@"GNUmakefile.in"];
        NSString *configure = [libDir stringByAppendingPathComponent:@"configure"];
        if (![fm fileExistsAtPath:makefile] && [fm fileExistsAtPath:makefileIn]
            && [fm fileExistsAtPath:configure]) {
            if (output) {
                output([NSString stringWithFormat:@"=== Configuring library %@ ===", name]);
            }
            if (runTool(@"/bin/sh", @[@"configure"], libDir) != 0 && output) {
                output([NSString stringWithFormat:@"Warning: configure failed for %@", name]);
            }
        }
    }
    return YES;
}

+ (NSString *)remoteCatalogURLString
{
    return @"https://raw.githubusercontent.com/gershwin-desktop/gershwin-components/refs/heads/dev/Build/Resources/Catalog.plist";
}

/* Path to the cached catalog in the user Caches directory, creating the
   app-specific subdirectory if needed. Returns nil if Caches is unavailable. */
+ (NSString *)iconCachePath
{
    return [[[self catalogCachePath] stringByDeletingLastPathComponent]
        stringByAppendingPathComponent:@"Icons"];
}

+ (NSString *)catalogCachePath
{
    NSArray *dirs = NSSearchPathForDirectoriesInDomains(NSCachesDirectory,
                                                        NSUserDomainMask, YES);
    if ([dirs count] == 0) return nil;
    NSString *cacheDir = [dirs objectAtIndex:0];
    NSString *appDir = [cacheDir stringByAppendingPathComponent:
                        [[NSBundle mainBundle] bundleIdentifier]];
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:appDir]) {
        [fm createDirectoryAtPath:appDir
          withIntermediateDirectories:YES
                           attributes:nil
                                error:NULL];
    }
    return [appDir stringByAppendingPathComponent:@"Catalog.plist"];
}

/* The catalog is never bundled; it is always fetched from the server into
   Caches. Return the Caches path (which may not exist yet on a fresh run);
   the loader tolerates a missing file by yielding an empty list until the
   first fetch completes. */
+ (NSString *)localCatalogPath
{
    return [self catalogCachePath];
}

+ (CatalogEntry *)entryFromDictionary:(id)item
{
    if (![item isKindOfClass:[NSDictionary class]]) return nil;
    NSString *name = [item objectForKey:@"Name"];
    NSString *gitURL = [item objectForKey:@"GitURL"];
    if (!name || [name length] == 0 || !gitURL || [gitURL length] == 0) return nil;

    CatalogEntry *entry = [[CatalogEntry alloc] init];
    entry.name = name;
    entry.gitURL = gitURL;
    entry.desc = [item objectForKey:@"Description"];
    NSString *iconURL = [item objectForKey:@"IconURL"];
    entry.iconURL = ([iconURL isKindOfClass:[NSString class]] && [iconURL length] > 0) ? iconURL : nil;
    entry.makefilePath = [item objectForKey:@"MakefilePath"];
    NSString *branch = [item objectForKey:@"Branch"];
    entry.branch = ([branch isKindOfClass:[NSString class]] && [branch length] > 0) ? branch : nil;
    /* Absent or false means no submodules; the key is only set for the
       handful of repos that vendor their dependencies as submodules. */
    entry.submodules = [[item objectForKey:@"Submodules"] boolValue];
    /* MakeArgs is an array of strings handed straight to gmake. */
    NSArray *makeArgs = [item objectForKey:@"MakeArgs"];
    entry.makeArgs = [makeArgs isKindOfClass:[NSArray class]] ? makeArgs : nil;
    /* Libraries is an array of git URLs. */
    NSArray *libraries = [item objectForKey:@"Libraries"];
    entry.libraries = [libraries isKindOfClass:[NSArray class]] ? libraries : nil;
    return entry;
}

+ (CatalogEntry *)entryFromInstallPlist:(NSString *)path
{
    NSDictionary *plist = [NSDictionary dictionaryWithContentsOfFile:path];
    return [self entryFromDictionary:[plist objectForKey:@"build"]];
}

+ (NSArray *)loadCatalog
{
    return [self loadCatalogFromPath:[self localCatalogPath]];
}

+ (NSArray *)loadCatalogFromPath:(NSString *)catalogPath
{
    NSArray *entries = [NSArray arrayWithContentsOfFile:catalogPath];
    if (!entries) return @[];

    NSMutableArray *result = [NSMutableArray array];
    for (id item in entries) {
        CatalogEntry *entry = [self entryFromDictionary:item];
        if (entry) {
            [result addObject:entry];
        }
    }

    [result sortUsingComparator:^NSComparisonResult(CatalogEntry *a, CatalogEntry *b) {
        return [a.name localizedCaseInsensitiveCompare:b.name];
    }];

    return result;
}

@end
