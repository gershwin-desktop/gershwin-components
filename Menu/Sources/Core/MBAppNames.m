/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBAppNames.h"
#import "MenuQuitPolicy.h"
#import "MenuDesktopEntryNames.h"
#if !defined(__linux__)
#include <sys/types.h>
#include <sys/sysctl.h>
#ifdef __FreeBSD__
#include <sys/user.h>
#endif
#endif

NSString *MBProcessName(pid_t pid)
{
    char name[256] = {0};
    if (pid > 0) {
#ifdef __linux__
        char path[64];
        snprintf(path, sizeof(path), "/proc/%d/comm", (int)pid);
        FILE *file = fopen(path, "r");
        if (file != NULL) {
            if (fgets(name, sizeof(name), file) == NULL) {
                name[0] = 0;
            }
            fclose(file);
        }
        name[strcspn(name, "\n")] = 0;
#elif defined(__NetBSD__)
        /* NetBSD lists processes through KERN_PROC2 and kinfo_proc2. */
        struct kinfo_proc2 kp;
        size_t len = sizeof(kp);
        int mib[6] = { CTL_KERN, KERN_PROC2, KERN_PROC_PID, (int)pid,
                       (int)sizeof(kp), 1 };
        if (sysctl(mib, 6, &kp, &len, NULL, 0) == 0 && len > 0) {
            strlcpy(name, kp.p_comm, sizeof(name));
        }
#else
        int mib[4] = { CTL_KERN, KERN_PROC, KERN_PROC_PID, (int)pid };
        struct kinfo_proc kp;
        size_t len = sizeof(kp);
        if (sysctl(mib, 4, &kp, &len, NULL, 0) == 0 && len > 0) {
#ifdef __FreeBSD__
            strlcpy(name, kp.ki_comm, sizeof(name));
#else
            strlcpy(name, kp.p_comm, sizeof(name));
#endif
        }
#endif
    }
    return name[0] != 0 ? [NSString stringWithUTF8String:name] : @"Unknown";
}

NSString *MBAppNameForWindow(NSString *className, NSString *title)
{
    if ([className length] > 0) {
        NSString *lower = [className lowercaseString];
        NSDictionary *table = @{@"gimp": @"GIMP", @"inkscape": @"Inkscape",
                                @"libreoffice": @"LibreOffice",
                                @"systempreferences": @"System Preferences",
                                @"textedit": @"TextEdit"};
        if ([lower hasPrefix:@"gimp-"]) {
            return @"GIMP";
        }
        return table[lower] ?: className;
    }
    if ([title length] == 0) {
        return nil;
    }
    if ([title rangeOfString:@"GIMP"].location != NSNotFound
        || [title rangeOfString:@"GNU Image Manipulation Program"].location != NSNotFound) {
        return @"GIMP";
    }
    if ([title rangeOfString:@"System Preferences"].location != NSNotFound) {
        return @"System Preferences";
    }
    NSRange dash = [title rangeOfString:@" - " options:NSBackwardsSearch];
    if (dash.location != NSNotFound && NSMaxRange(dash) < [title length]) {
        return [title substringFromIndex:NSMaxRange(dash)];
    }
    return title;
}

/* Paths, sizes and dates of files that rarely change: a list is read
   again only when this changes.  A directory's names count too, since an
   entry removed within the second its directory was written leaves the
   date as it was (Q278). */
static NSString *FilesSignature(NSArray *paths)
{
    NSMutableString *signature = [NSMutableString string];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *path in paths) {
        NSDictionary *attrs = [fm attributesOfItemAtPath:path error:NULL];
        [signature appendFormat:@"%@|%llu|%f\n", path, [attrs fileSize],
                                [[attrs fileModificationDate] timeIntervalSinceReferenceDate]];
        if ([[attrs fileType] isEqualToString:NSFileTypeDirectory]) {
            NSArray *names = [[fm contentsOfDirectoryAtPath:path error:NULL]
                                 sortedArrayUsingSelector:@selector(compare:)];
            [signature appendString:[names componentsJoinedByString:@"/"] ?: @""];
            [signature appendString:@"\n"];
        }
    }
    return signature;
}

@implementation MBAppNames
{
    NSString *_appListPath;
    NSArray *_directories;
    NSDictionary *_bundleNames;
    NSString *_bundleSignature;
    NSArray *_entries;
    NSString *_entriesSignature;
}

+ (instancetype)sharedNames
{
    static MBAppNames *names = nil;
    @synchronized ([MBAppNames class]) {
        if (names != nil) {
            return names;
        }
        NSArray *library = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory,
                                                               NSUserDomainMask, YES);
        NSString *list = [library count] > 0
            ? [[library[0] stringByAppendingPathComponent:@"Services"]
                  stringByAppendingPathComponent:@".GNUstepAppList"]
            : nil;
        NSArray *dirs = MenuDesktopEntryDirectories([[NSProcessInfo processInfo] environment],
                                                    NSHomeDirectory());
        names = [[MBAppNames alloc] initWithAppListPath:list desktopEntryDirectories:dirs];
        return names;
    }
}

- (instancetype)initWithAppListPath:(NSString *)appListPath
            desktopEntryDirectories:(NSArray *)directories
{
    self = [super init];
    if (self) {
        _appListPath = [appListPath copy];
        _directories = [directories copy] ?: @[];
    }
    return self;
}

/* Installed bundles by the classes of their programs, as the Dock knows
   them: make_services' list and each bundle's GSX11WindowClass. */
- (NSDictionary *)bundleNames
{
    NSString *now = FilesSignature(_appListPath ? @[ _appListPath ] : @[]);
    if (_bundleNames != nil && [now isEqualToString:_bundleSignature]) {
        return _bundleNames;
    }
    NSData *data = _appListPath ? [NSData dataWithContentsOfFile:_appListPath] : nil;
    id list = data ? [NSDeserializer deserializePropertyListFromData:data mutableContainers:NO]
                   : nil;
    if (![list isKindOfClass:[NSDictionary class]]) {
        list = @{};
    }
    NSMutableDictionary *hints = [NSMutableDictionary dictionary];
    for (id path in [list allValues]) {
        if (![path isKindOfClass:[NSString class]]) {
            continue;
        }
        /* Read directly: NSBundle would keep every bundle it opened. */
        for (NSString *plist in @[ @"Resources/Info-gnustep.plist", @"Resources/Info.plist",
                                   @"Contents/Info.plist" ]) {
            NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:
                                     [path stringByAppendingPathComponent:plist]];
            if (info != nil) {
                NSArray *classes = MenuQuitClassHintsInInfo(info);
                if ([classes count] > 0) {
                    hints[path] = classes;
                }
                break;
            }
        }
    }
    _bundleNames = MenuQuitBundleNamesByClass(list, hints);
    _bundleSignature = now;
    return _bundleNames;
}

- (NSArray *)desktopEntries
{
    NSString *now = FilesSignature(_directories);
    if (_entries != nil && [now isEqualToString:_entriesSignature]) {
        return _entries;
    }
    NSMutableArray *found = [NSMutableArray array];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *dir in _directories) {
        NSDirectoryEnumerator *e = [fm enumeratorAtPath:dir];
        NSString *relative;
        while ((relative = [e nextObject]) != nil) {
            if (![[relative pathExtension] isEqualToString:@"desktop"]) {
                continue;
            }
            NSString *text = [NSString stringWithContentsOfFile:
                                 [dir stringByAppendingPathComponent:relative]
                                                       encoding:NSUTF8StringEncoding
                                                          error:NULL];
            NSMutableDictionary *fields = [MenuDesktopEntryFields(text) mutableCopy];
            if (fields != nil) {
                fields[@"file"] = [[relative lastPathComponent] stringByDeletingPathExtension];
                [found addObject:fields];
            }
        }
    }
    _entries = found;
    _entriesSignature = now;
    return _entries;
}

- (NSString *)nameForRecord:(NSDictionary *)record
{
    NSString *instance = record[@"instance"];
    NSString *class = record[@"class"];
    NSArray *entries;
    /* While prepare reads the lists on its thread, the caller waits for
       them instead of reading them a second time. */
    @synchronized (self) {
        NSString *bundle = MenuQuitBundleNameForWindow(instance, class, [self bundleNames]);
        if ([bundle length] > 0) {
            return bundle;
        }
        entries = [self desktopEntries];
    }
    NSDictionary *entry = MenuDesktopEntryForWindow(instance, class, entries);
    if (entry != nil) {
        return MenuDesktopEntryShortName(entry[@"Name"], @[ class ?: @"", instance ?: @"" ]);
    }
    return MenuQuitFallbackName(record);
}

- (void)prepare
{
    @autoreleasepool {
        @synchronized (self) {
            (void)[self bundleNames];
            (void)[self desktopEntries];
        }
    }
}

@end
