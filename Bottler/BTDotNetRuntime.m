/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#import "BTDotNetRuntime.h"

#include <string.h>

static NSString * const coreName = @"Microsoft.NETCore.App";
static NSString * const desktopName = @"Microsoft.WindowsDesktop.App";
static NSString * const webName = @"Microsoft.AspNetCore.App";

/* A real one has a few hundred bytes. */
static const uint64_t largestSettings = 1024 * 1024;

@implementation BTDotNetRuntime

@synthesize name = _name;
@synthesize major = _major;
@synthesize minor = _minor;
@synthesize architecture = _architecture;

- (id)initWithName:(NSString *)name major:(int)major minor:(int)minor architecture:(BTArchitecture)architecture
{
    self = [super init];
    if (self != nil) {
        _name = [name copy];
        _major = major;
        _minor = minor;
        _architecture = architecture;
    }
    return self;
}

- (void)dealloc
{
    [_name release];
    [super dealloc];
}

static uint64_t number(const uint8_t *bytes, int size)
{
    uint64_t value = 0;
    for (int i = size - 1; i >= 0; i--) {
        value = value << 8 | bytes[i];
    }
    return value;
}

/* A program of one file ends in a list of what was packed into it.  Where
   the list starts stands before a mark that .NET puts into every such file. */
static NSData *settingsInside(NSString *path)
{
    static const uint8_t mark[32] = {
        0x8b, 0x12, 0x02, 0xb9, 0x6a, 0x61, 0x20, 0x38, 0x72, 0x7b, 0x93, 0x02, 0x14, 0xd7, 0xa0, 0x32,
        0x13, 0xf5, 0xb9, 0xe6, 0xef, 0xae, 0x33, 0x18, 0xee, 0x3b, 0x2d, 0xce, 0x24, 0xb3, 0x6a, 0xae
    };
    NSData *data = [NSData dataWithContentsOfMappedFile:path];
    const uint8_t *bytes = [data bytes];
    uint64_t length = [data length];
    const uint8_t *found = bytes == NULL ? NULL : memmem(bytes, (size_t)length, mark, sizeof(mark));
    if (found == NULL || found - bytes < 8) {
        return nil;
    }
    uint64_t list = number(found - 8, 8);
    /* Two version numbers, a count and the length of a name; before version
       2 the list had no place of its own for the settings. */
    if (list == 0 || list > length || length - list < 13 || number(bytes + list, 4) < 2) {
        return nil;
    }
    uint64_t places = list + 13 + bytes[list + 12];
    if (places > length || length - places < 32) {
        return nil;
    }
    uint64_t start = number(bytes + places + 16, 8);
    uint64_t size = number(bytes + places + 24, 8);
    if (size == 0 || size > largestSettings || start > length || size > length - start) {
        return nil;
    }
    return [data subdataWithRange:NSMakeRange((NSUInteger)start, (NSUInteger)size)];
}

static id valueOfClass(id container, NSString *key, Class wanted)
{
    id value = [container isKindOfClass:[NSDictionary class]] ? [container objectForKey:key] : nil;
    return [value isKindOfClass:wanted] ? value : nil;
}

+ (NSArray *)runtimesOfProgramAtPath:(NSString *)path
{
    BTProgramFile *file = [BTProgramFile programFileWithPath:path error:NULL];
    if (file == nil) {
        return @[];
    }
    NSData *data = [NSData dataWithContentsOfFile:
        [[path stringByDeletingPathExtension] stringByAppendingPathExtension:@"runtimeconfig.json"]];
    if (data == nil) {
        data = settingsInside(path);
    }
    if (data == nil) {
        return @[];
    }
    id options = valueOfClass([NSJSONSerialization JSONObjectWithData:data options:0 error:NULL],
                              @"runtimeOptions", [NSDictionary class]);
    NSMutableArray *named = [NSMutableArray arrayWithArray:valueOfClass(options, @"frameworks", [NSArray class]) ?: @[]];
    id only = valueOfClass(options, @"framework", [NSDictionary class]);
    if (only != nil) {
        [named addObject:only];
    }
    NSMutableDictionary *versions = [NSMutableDictionary dictionary];
    for (id framework in named) {
        NSString *name = valueOfClass(framework, @"name", [NSString class]);
        NSString *version = valueOfClass(framework, @"version", [NSString class]);
        if ([@[coreName, desktopName, webName] containsObject:name ?: @""] && [version intValue] > 0) {
            [versions setObject:version forKey:name];
        }
    }
    /* The one for desktop programs brings the core along, the one for web
       programs needs it. */
    if ([versions objectForKey:desktopName] != nil) {
        [versions removeObjectForKey:coreName];
    } else if ([versions objectForKey:webName] != nil && [versions objectForKey:coreName] == nil) {
        [versions setObject:[versions objectForKey:webName] forKey:coreName];
    }
    NSMutableArray *runtimes = [NSMutableArray array];
    for (NSString *name in @[desktopName, coreName, webName]) {
        NSArray *numbers = [[versions objectForKey:name] componentsSeparatedByString:@"."];
        if (numbers != nil) {
            int minor = [numbers count] > 1 ? [[numbers objectAtIndex:1] intValue] : 0;
            [runtimes addObject:[[[self alloc] initWithName:name major:[[numbers objectAtIndex:0] intValue] minor:minor
                                               architecture:[file architecture]] autorelease]];
        }
    }
    return runtimes;
}

- (NSString *)wingetIdentifier
{
    NSString *kind = [_name isEqual:desktopName] ? @"DesktopRuntime" : [_name isEqual:webName] ? @"AspNetCore" : @"Runtime";
    /* Until version 5 each minor version was a product of its own. */
    return _major < 5 ? [NSString stringWithFormat:@"Microsoft.DotNet.%@.%d_%d", kind, _major, _minor]
        : [NSString stringWithFormat:@"Microsoft.DotNet.%@.%d", kind, _major];
}

- (NSString *)title
{
    NSString *format = [_name isEqual:webName] ? NSLocalizedString(@".NET %@ runtime for web programs", @"Part with a version")
        : NSLocalizedString(@".NET %@ runtime", @"Part with a version");
    return [NSString stringWithFormat:format, _major < 5 ? [NSString stringWithFormat:@"%d.%d", _major, _minor]
        : [NSString stringWithFormat:@"%d", _major]];
}

- (BOOL)isInstalledOnDrive:(NSString *)drive
{
    NSString *programs = _architecture == BTArchitectureX86 ? @"Program Files (x86)" : @"Program Files";
    NSString *folder = [[[drive stringByAppendingPathComponent:programs]
        stringByAppendingPathComponent:@"dotnet/shared"] stringByAppendingPathComponent:_name];
    for (NSString *version in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:folder error:NULL]) {
        NSArray *numbers = [version componentsSeparatedByString:@"."];
        if ([numbers count] > 1 && [[numbers objectAtIndex:0] intValue] == _major
            && [[numbers objectAtIndex:1] intValue] >= _minor) {
            return YES;
        }
    }
    return NO;
}

@end
