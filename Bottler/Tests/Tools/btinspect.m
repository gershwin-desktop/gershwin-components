/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * Developer tool, not installed with Bottler: shows what Bottler's parsing
 * classes find in a program folder, as JSON.
 */

#import <Foundation/Foundation.h>
#import "BTCatalog.h"
#import "BTManifest.h"
#import "BTPartMatcher.h"
#import "BTProgramFolder.h"
#include <stdio.h>
#include <unistd.h>

static int Fail(NSError *error)
{
    fprintf(stderr, "btinspect: %s\n", [[error localizedDescription] UTF8String]);
    return 1;
}

static int Usage(void)
{
    fprintf(stderr,
        "usage: btinspect [-wine DIR] [-prefix DIR] [-winetricks FILE] [-rules FILE] FOLDER\n"
        "       btinspect -files FOLDER\n"
        "       btinspect -icon PROGRAM OUT.png\n"
        "       btinspect -part NAME x86|x86_64 [options]\n"
        "       btinspect -table [options]\n"
        "       btinspect -winget MANIFEST-FOLDER-OR-FILE [LANGUAGE]\n"
        "       btinspect -catalog SOURCE2.msix INDEX.db [ID]\n");
    return 2;
}

static int PrintJSON(id object)
{
    NSError *error = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:object
                                                   options:NSJSONWritingPrettyPrinted
                                                     error:&error];
    if (data == nil)
    {
        return Fail(error);
    }
    fwrite([data bytes], 1, [data length], stdout);
    fputc('\n', stdout);
    return 0;
}

static NSString *KindName(BTProgramKind kind)
{
    switch (kind)
    {
        case BTProgramKindWindowed:
            return @"windowed";
        case BTProgramKindConsole:
            return @"console";
        case BTProgramKindLibrary:
            return @"library";
        case BTProgramKindDriver:
            return @"driver";
        case BTProgramKindOther:
            break;
    }
    return @"other";
}

static void Put(NSMutableDictionary *into, NSString *key, id value)
{
    if (value != nil)
    {
        [into setObject:value forKey:key];
    }
}

static NSDictionary *DescribeProgram(NSString *path, BTProgramFile *file)
{
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    Put(result, @"path", path);
    Put(result, @"architecture", BTArchitectureName([file architecture]));
    Put(result, @"kind", KindName([file kind]));
    Put(result, @"productName", [file productName]);
    Put(result, @"fileDescription", [file fileDescription]);
    Put(result, @"companyName", [file companyName]);
    Put(result, @"productVersion", [file productVersion]);
    Put(result, @"fileVersion", [file fileVersion]);
    Put(result, @"executionLevel", [file executionLevel]);
    Put(result, @"imports", [file importedNames]);
    Put(result, @"delayedImports", [file delayedNames]);
    if ([file isDotNet])
    {
        NSMutableDictionary *net = [NSMutableDictionary dictionary];
        Put(net, @"runtime", [file runtimeVersion]);
        Put(net, @"onlyManagedCode", [NSNumber numberWithBool:[file isILOnly]]);
        Put(net, @"requires32Bit", [NSNumber numberWithBool:[file requires32Bit]]);
        Put(net, @"prefers32Bit", [NSNumber numberWithBool:[file prefers32Bit]]);
        Put(result, @"dotNet", net);
    }
    if ([file isDamaged])
    {
        Put(result, @"damaged", [NSNumber numberWithBool:YES]);
    }
    return result;
}

static NSDictionary *DescribeMatch(BTPartMatch *match)
{
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    Put(result, @"state", [match isDecided] ? @"decided" : ([match isAmbiguous] ? @"ambiguous" : @"none"));
    Put(result, @"winetricks", [match verb]);
    Put(result, @"winget", [match wingetIdentifier]);
    Put(result, @"part", [match partIdentifier]);
    Put(result, @"title", [match title]);
    Put(result, @"family", [match family]);
    Put(result, @"candidates", [match candidates]);
    return result;
}

static int InspectFolder(NSString *path, NSString *wine, NSString *prefix, BTPartMatcher *matcher)
{
    NSError *error = nil;
    BTProgramFolder *folder = [BTProgramFolder folderWithPath:path error:&error];
    if (folder == nil)
    {
        return Fail(error);
    }
    NSArray *missing = [folder missingFilesWithWineFolder:wine prefix:prefix searchFolders:nil error:&error];
    if (missing == nil)
    {
        return Fail(error);
    }
    NSMutableArray *programs = [NSMutableArray array];
    for (NSString *program in [folder programPaths])
    {
        [programs addObject:DescribeProgram(program, [[folder files] objectForKey:program])];
    }
    NSMutableArray *lacks = [NSMutableArray array];
    NSMutableSet *parts = [NSMutableSet set];
    for (BTMissingFile *file in missing)
    {
        BTPartMatch *match = [matcher matchForFile:[file fileName] architecture:[file architecture]];
        NSMutableDictionary *entry = [NSMutableDictionary dictionary];
        Put(entry, @"name", [file fileName]);
        Put(entry, @"architecture", BTArchitectureName([file architecture]));
        Put(entry, @"needed", [file isOnlyDelayed] ? @"delayed" : @"load");
        Put(entry, @"neededByProgram", [NSNumber numberWithBool:[file isNeededByProgram]]);
        Put(entry, @"loadedBy", [file loadedBy]);
        Put(entry, @"delayedBy", [file delayedBy]);
        Put(entry, @"match", DescribeMatch(match));
        [lacks addObject:entry];
        if ([match partIdentifier] != nil)
        {
            [parts addObject:[match partIdentifier]];
        }
    }
    NSMutableDictionary *unreadable = [NSMutableDictionary dictionary];
    for (NSString *name in [folder unreadable])
    {
        [unreadable setObject:[[[folder unreadable] objectForKey:name] localizedDescription] forKey:name];
    }
    return PrintJSON([NSDictionary dictionaryWithObjectsAndKeys:
        path, @"folder",
        programs, @"programs",
        [NSNumber numberWithUnsignedInteger:[[folder files] count]], @"filesRead",
        unreadable, @"unreadable",
        lacks, @"missing",
        [[parts allObjects] sortedArrayUsingSelector:@selector(compare:)], @"parts", nil]);
}

static int ListFiles(NSString *path)
{
    NSError *error = nil;
    BTProgramFolder *folder = [BTProgramFolder folderWithPath:path error:&error];
    if (folder == nil)
    {
        return Fail(error);
    }
    NSMutableArray *list = [NSMutableArray array];
    for (NSString *name in [[[folder files] allKeys] sortedArrayUsingSelector:@selector(compare:)])
    {
        [list addObject:DescribeProgram(name, [[folder files] objectForKey:name])];
    }
    return PrintJSON(list);
}

static int SaveIcon(NSString *program, NSString *target)
{
    NSError *error = nil;
    BTProgramFile *file = [BTProgramFile programFileWithPath:program error:&error];
    if (file == nil)
    {
        return Fail(error);
    }
    NSData *png = [file iconPNGData];
    if (png == nil)
    {
        fprintf(stderr, "btinspect: %s has no readable icon\n", [program UTF8String]);
        return 1;
    }
    if (![png writeToFile:target atomically:YES])
    {
        fprintf(stderr, "btinspect: cannot write %s\n", [target UTF8String]);
        return 1;
    }
    return 0;
}

/* How many names the script supplies, per architecture, and what this Wine
   has of its own: the measurement in the plan. */
static int PrintTable(NSString *wine, BTPartMatcher *matcher)
{
    static const BTArchitecture architectures[2] = { BTArchitectureX86, BTArchitectureX86_64 };
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    Put(result, @"script", [[matcher script] version]);
    NSMutableArray *unusable = [NSMutableArray array];
    for (BTPartVerb *verb in [[matcher script] verbs])
    {
        if (![verb isUsable])
        {
            [unusable addObject:[verb name]];
        }
    }
    Put(result, @"unusableEntries", unusable);
    for (int i = 0; i < 2; i++)
    {
        NSError *error = nil;
        NSSet *own = [BTProgramFolder namesInWineFolder:wine architecture:architectures[i] error:&error];
        if (own == nil)
        {
            return Fail(error);
        }
        NSUInteger one = 0;
        NSUInteger several = 0;
        NSUInteger wineHas = 0;
        NSMutableDictionary *names = [NSMutableDictionary dictionary];
        NSMutableArray *undecided = [NSMutableArray array];
        for (NSString *name in [[matcher script] fileNamesForArchitecture:architectures[i]])
        {
            if ([own containsObject:name])
            {
                wineHas++;
                continue;
            }
            BTPartMatch *match = [matcher matchForFile:name architecture:architectures[i]];
            if ([[match candidates] count] == 1)
            {
                one++;
            }
            else
            {
                several++;
            }
            if (![match isDecided])
            {
                [undecided addObject:name];
            }
            [names setObject:[NSString stringWithFormat:@"%@ <- %@", [match partIdentifier],
                                       [[match candidates] componentsJoinedByString:@" "]] forKey:name];
        }
        Put(result, BTArchitectureName(architectures[i]), [NSDictionary dictionaryWithObjectsAndKeys:
            [NSNumber numberWithUnsignedInteger:one + several], @"wineHasNone",
            [NSNumber numberWithUnsignedInteger:one], @"oneEntry",
            [NSNumber numberWithUnsignedInteger:several], @"severalEntries",
            [NSNumber numberWithUnsignedInteger:wineHas], @"wineHasItsOwn",
            undecided, @"undecided",
            names, @"names", nil]);
    }
    return PrintJSON(result);
}

/* The installer Bottler would take from a winget manifest. */
static int ShowManifest(NSString *path, NSString *language)
{
    NSError *error = nil;
    BOOL isFolder = NO;
    BTManifest *manifest = nil;
    [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&isFolder];
    if (isFolder)
    {
        manifest = [BTManifest manifestWithFolder:path error:&error];
    }
    else
    {
        NSData *data = [NSData dataWithContentsOfFile:path options:0 error:&error];
        manifest = data != nil ? [BTManifest manifestWithData:data error:&error] : nil;
    }
    if (manifest == nil)
    {
        return Fail(error);
    }
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    Put(result, @"id", [manifest identifier]);
    Put(result, @"version", [manifest version]);
    Put(result, @"name", [manifest name]);
    Put(result, @"publisher", [manifest publisher]);
    Put(result, @"description", [manifest textForKey:@"ShortDescription" language:language]);
    Put(result, @"license", [manifest license]);
    Put(result, @"homepage", [manifest homepage]);
    BTInstaller *best = [manifest bestInstallerForLanguage:language];
    if (best != nil)
    {
        NSMutableDictionary *installer = [NSMutableDictionary dictionary];
        Put(installer, @"architecture", [best architecture]);
        Put(installer, @"type", [best type]);
        Put(installer, @"nestedType", [best nestedType]);
        Put(installer, @"nestedPaths", [best nestedPaths]);
        Put(installer, @"scope", [best scope]);
        Put(installer, @"language", [best locale]);
        Put(installer, @"url", [[best URL] absoluteString]);
        Put(installer, @"sha256", [best sha256]);
        Put(installer, @"silentArguments", [best silentArguments]);
        Put(installer, @"switches", [best switches]);
        Put(installer, @"productCode", [best productCode]);
        Put(installer, @"dependencies", [best packageDependencies]);
        Put(installer, @"successCodes", [best successCodes]);
        Put(result, @"installer", installer);
    }
    return PrintJSON(result);
}

/* Takes the index out of the package; shows its size, or one program. */
static int ShowCatalog(NSString *package, NSString *index, NSString *identifier)
{
    NSError *error = nil;
    BTCatalog *catalog = nil;
    if ([BTCatalog extractIndexFromPackage:package toPath:index error:&error])
    {
        catalog = [BTCatalog catalogWithIndexPath:index error:&error];
    }
    if (catalog == nil)
    {
        return Fail(error);
    }
    if (identifier == nil)
    {
        return PrintJSON([NSDictionary dictionaryWithObjectsAndKeys:
            [NSNumber numberWithUnsignedInteger:[[catalog entries] count]], @"entries",
            [NSNumber numberWithUnsignedInteger:[[catalog programs] count]], @"programs", nil]);
    }
    BTCatalogEntry *entry = [catalog entryWithIdentifier:identifier];
    if (entry == nil)
    {
        fprintf(stderr, "btinspect: no program %s\n", [identifier UTF8String]);
        return 1;
    }
    return PrintJSON([NSDictionary dictionaryWithObjectsAndKeys:
        [entry identifier], @"id", [entry name], @"name", [entry version], @"version", [entry tags], @"tags",
        [NSNumber numberWithBool:[entry isComponent]], @"component",
        [[entry versionListURL] absoluteString], @"versionList", nil]);
}

/* The rules lie next to the installed tool. */
static NSString *DefaultRules(void)
{
    char path[4096];
    ssize_t length = readlink("/proc/self/exe", path, sizeof(path) - 1);
    if (length <= 0)
    {
        return @"PartRules.plist";
    }
    path[length] = 0;
    return [[[NSString stringWithUTF8String:path] stringByDeletingLastPathComponent]
        stringByAppendingPathComponent:@"PartRules.plist"];
}

int main(int argc, char **argv)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSMutableDictionary *options = [NSMutableDictionary dictionaryWithObjectsAndKeys:
        @"/srv/bottler/wine/11.0/lib/wine", @"-wine",
        @"/srv/bottler/tools/winetricks-master", @"-winetricks",
        DefaultRules(), @"-rules", nil];
    NSMutableArray *plain = [NSMutableArray array];
    NSString *mode = nil;
    int status = -1;
    for (int i = 1; i < argc && status < 0; i++)
    {
        NSString *argument = [[NSFileManager defaultManager] stringWithFileSystemRepresentation:argv[i]
                                                                                         length:strlen(argv[i])];
        if ([[NSArray arrayWithObjects:@"-wine", @"-winetricks", @"-rules", @"-prefix", nil]
                containsObject:argument])
        {
            if (i + 1 == argc)
            {
                status = Usage();
            }
            else
            {
                [options setObject:[NSString stringWithUTF8String:argv[++i]] forKey:argument];
            }
        }
        else if ([argument hasPrefix:@"-"])
        {
            mode = argument;
        }
        else
        {
            [plain addObject:argument];
        }
    }

    if (status < 0 && [mode isEqualToString:@"-icon"] && [plain count] == 2)
    {
        status = SaveIcon([plain objectAtIndex:0], [plain objectAtIndex:1]);
    }
    else if (status < 0 && [mode isEqualToString:@"-files"] && [plain count] == 1)
    {
        status = ListFiles([plain objectAtIndex:0]);
    }
    else if (status < 0 && [mode isEqualToString:@"-winget"] && ([plain count] == 1 || [plain count] == 2))
    {
        status = ShowManifest([plain objectAtIndex:0], [plain count] == 2 ? [plain objectAtIndex:1] : nil);
    }
    else if (status < 0 && [mode isEqualToString:@"-catalog"] && ([plain count] == 2 || [plain count] == 3))
    {
        status = ShowCatalog([plain objectAtIndex:0], [plain objectAtIndex:1],
                             [plain count] == 3 ? [plain objectAtIndex:2] : nil);
    }
    else if (status < 0 && ((mode == nil && [plain count] == 1)
                            || ([mode isEqualToString:@"-table"] && [plain count] == 0)
                            || ([mode isEqualToString:@"-part"] && [plain count] == 2)))
    {
        NSError *error = nil;
        BTPartMatcher *matcher = [BTPartMatcher matcherWithScriptPath:[options objectForKey:@"-winetricks"]
                                                            rulesPath:[options objectForKey:@"-rules"]
                                                                error:&error];
        if (matcher == nil)
        {
            status = Fail(error);
        }
        else if (mode == nil)
        {
            status = InspectFolder([plain objectAtIndex:0], [options objectForKey:@"-wine"],
                                   [options objectForKey:@"-prefix"], matcher);
        }
        else if ([mode isEqualToString:@"-table"])
        {
            status = PrintTable([options objectForKey:@"-wine"], matcher);
        }
        else
        {
            BOOL is32 = [[plain objectAtIndex:1] isEqualToString:@"x86"];
            status = PrintJSON(DescribeMatch([matcher matchForFile:[plain objectAtIndex:0]
                architecture:is32 ? BTArchitectureX86 : BTArchitectureX86_64]));
        }
    }
    else if (status < 0)
    {
        status = Usage();
    }
    [pool release];
    return status;
}
