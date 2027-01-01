/* t_LayerFiles.m - what layers show together becomes an ordinary folder, and
   what was changed in that folder becomes a layer again.

 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "BTTestFolder.h"
#import "Testing.h"
#import "BTLayerFiles.h"

/* Every entry below a folder with what it is, sorted. */
static NSString *listing(NSString *folder)
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray *lines = [NSMutableArray array];
    for (NSString *name in [[fm subpathsAtPath:folder] sortedArrayUsingSelector:@selector(compare:)]) {
        NSString *path = [folder stringByAppendingPathComponent:name];
        struct stat info;
        lstat([path fileSystemRepresentation], &info);
        NSString *what = S_ISDIR(info.st_mode) ? @"folder" : S_ISLNK(info.st_mode) ? linkAt(path) : readFile(path);
        [lines addObject:[NSString stringWithFormat:@"%@ %o %@", name, (unsigned)(info.st_mode & 0777), what]];
    }
    return [lines componentsJoinedByString:@"\n"];
}

static BOOL exists(NSString *folder, NSString *name)
{
    struct stat info;
    return lstat([[folder stringByAppendingPathComponent:name] fileSystemRepresentation], &info) == 0;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSError *error = nil;
    NSString *root = newTestFolder();
    NSString *top = [root stringByAppendingPathComponent:@"top"];
    NSString *middle = [root stringByAppendingPathComponent:@"middle"];
    NSString *base = [root stringByAppendingPathComponent:@"base"];

    putFile(base, @"drive_c/windows/a.dll", @"a of the base");
    putFile(base, @"drive_c/windows/b.dll", @"b of the base");
    putFile(base, @"drive_c/windows/same.dll", @"same in all");
    putFile(base, @"drive_c/old/x", @"x");
    putFile(base, @"drive_c/old/deep/z", @"z");
    putFile(base, @"drive_c/kept/k", @"k");
    putFile(base, @"drive_c/becomes-file/inside", @"inside");
    putFile(base, @"drive_c/becomes-folder", @"a file");
    putFile(base, @"drive_c/under-file/low", @"never seen");
    putFile(base, @"system.reg", @"registry of the base");
    NSString *tool = putFile(base, @"drive_c/windows/tool.exe", @"tool");
    chmod([tool fileSystemRepresentation], 0755);
    symlink("a.dll", [[base stringByAppendingPathComponent:@"drive_c/windows/link"] fileSystemRepresentation]);
    struct timespec times[2] = { { 1000000000, 0 }, { 1000000000, 0 } };
    utimensat(AT_FDCWD, [tool fileSystemRepresentation], times, 0);

    putFile(middle, @"drive_c/windows/.wh.b.dll", @"");
    putFile(middle, @"drive_c/windows/c.dll", @"c of the middle");
    putFile(middle, @"drive_c/old/.wh..wh..opq", @"");
    putFile(middle, @"drive_c/old/y", @"y");
    putFile(middle, @"drive_c/under-file", @"a file above a folder");
    putFile(top, @"drive_c/windows/a.dll", @"a of the top");
    putFile(top, @"drive_c/windows/.wh.link", @"");
    putFile(top, @"system.reg", @"registry of all");
    NSArray *layers = @[top, middle, base];
    NSString *baseBefore = listing(base);
    NSString *middleBefore = listing(middle);

    NSString *whole = [root stringByAppendingPathComponent:@"whole"];
    PASS([BTLayerFiles copyLayers:layers toFolder:whole error:&error], "layers become one folder: %s",
         [[error localizedDescription] UTF8String]);
    NSString *windows = [whole stringByAppendingPathComponent:@"drive_c/windows"];
    PASS_EQUAL(readFile([windows stringByAppendingPathComponent:@"a.dll"]), @"a of the top", "the first layer counts most");
    PASS(!exists(windows, @"b.dll") && !exists(windows, @"link") && exists(windows, @"c.dll"),
         "what a layer removed is not there");
    PASS_EQUAL([fm contentsOfDirectoryAtPath:[whole stringByAppendingPathComponent:@"drive_c/old"] error:NULL], @[@"y"],
               "a replaced folder has nothing of the one below");
    PASS_EQUAL(readFile([whole stringByAppendingPathComponent:@"drive_c/under-file"]), @"a file above a folder",
               "a file hides the folder below");
    PASS([listing(whole) rangeOfString:@".wh."].length == 0, "no mark is copied");
    struct stat info;
    stat([[windows stringByAppendingPathComponent:@"tool.exe"] fileSystemRepresentation], &info);
    PASS((info.st_mode & 0777) == 0755 && info.st_mtime == 1000000000, "rights and times stay");
    PASS(![BTLayerFiles copyLayers:layers toFolder:whole error:&error], "never into a folder that is there");

    /* What a script of this system does to it. */
    putFile(windows, @"a.dll", @"a of the script");
    putFile(windows, @"same.dll", @"same in all");
    putFile(windows, @"new/n.dll", @"new");
    chmod([putFile(windows, @"c.dll", @"c of the middle") fileSystemRepresentation], 0600);
    [fm removeItemAtPath:[windows stringByAppendingPathComponent:@"tool.exe"] error:NULL];
    [fm removeItemAtPath:[whole stringByAppendingPathComponent:@"drive_c/kept"] error:NULL];
    [fm removeItemAtPath:[whole stringByAppendingPathComponent:@"drive_c/becomes-file"] error:NULL];
    putFile(whole, @"drive_c/becomes-file", @"now a file");
    [fm removeItemAtPath:[whole stringByAppendingPathComponent:@"drive_c/becomes-folder"] error:NULL];
    putFile(whole, @"drive_c/becomes-folder/inside", @"now inside");
    [fm removeItemAtPath:[whole stringByAppendingPathComponent:@"drive_c/old/y"] error:NULL];
    putFile(whole, @"drive_c/old/x", @"x");
    NSString *after = listing(whole);
    symlink("/somewhere", [[whole stringByAppendingPathComponent:@"dosdevices"] fileSystemRepresentation]);

    NSArray *lower = @[middle, base];
    error = nil;
    NSString *changes = [root stringByAppendingPathComponent:@"changes"];
    PASS([BTLayerFiles moveChangesOfFolder:whole fromLayers:lower toLayer:changes error:&error],
         "the changes become a layer: %s", [[error localizedDescription] UTF8String]);
    PASS_EQUAL(listing(changes),
               @"drive_c 755 folder\n"
               @"drive_c/.wh.kept 644 \n"
               @"drive_c/becomes-file 644 now a file\n"
               @"drive_c/becomes-folder 755 folder\n"
               @"drive_c/becomes-folder/inside 644 now inside\n"
               @"drive_c/old 755 folder\n"
               @"drive_c/old/.wh.y 644 \n"
               @"drive_c/old/x 644 x\n"
               @"drive_c/windows 755 folder\n"
               @"drive_c/windows/.wh.link 644 \n"
               @"drive_c/windows/.wh.tool.exe 644 \n"
               @"drive_c/windows/a.dll 644 a of the script\n"
               @"drive_c/windows/c.dll 600 c of the middle\n"
               @"drive_c/windows/new 755 folder\n"
               @"drive_c/windows/new/n.dll 644 new\n"
               @"system.reg 644 registry of all",
               "with only what is new, other or gone, and the whole registry");
    PASS([listing(base) isEqual:baseBefore] && [listing(middle) isEqual:middleBefore], "the layers below stay as they are");

    NSString *again = [root stringByAppendingPathComponent:@"again"];
    PASS([BTLayerFiles copyLayers:[@[changes] arrayByAddingObjectsFromArray:lower] toFolder:again error:&error],
         "the new layer goes onto the others");
    PASS_EQUAL(listing(again), after, "and shows the changed folder again, without the drives");

    putFile(again, @"drive_c/.wh.name", @"");
    PASS(![BTLayerFiles moveChangesOfFolder:again fromLayers:lower
                                    toLayer:[root stringByAppendingPathComponent:@"refused"] error:&error]
         && [[error localizedDescription] rangeOfString:@".wh.name"].length > 0,
         "a file named like a mark cannot be kept, and is named");

    [fm removeItemAtPath:root error:NULL];
    [pool release];
    return 0;
}
