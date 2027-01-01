/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTProgramEnd.h"
#import "BTProcessList.h"

#include <signal.h>

static const NSTimeInterval patience = 5;

@implementation BTProgramEnd

/* Names of processes and arguments prove nothing: a Windows program carries
   its own, and an editor may have a file called wine open. */
+ (BOOL)isWineAtPath:(NSString *)path
{
    static NSSet *names = nil;
    if (names == nil) {
        names = [[NSSet alloc] initWithObjects:@"wine", @"wine64", @"wine-preloader", @"wine64-preloader",
            @"wineserver", @"wineserver32", @"wineserver64", nil];
    }
    /* What Linux adds when the file was replaced since. */
    NSString *mark = @" (deleted)";
    if ([path hasSuffix:mark]) {
        path = [path substringToIndex:[path length] - [mark length]];
    }
    NSString *name = [path lastPathComponent];
    return [names containsObject:name]
        || ([name isEqual:@"loader"] && [[NSFileManager defaultManager] fileExistsAtPath:
            [[path stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"layers.conf"]]);
}

/* Command lines by process number. */
static NSDictionary *wineProcesses(void)
{
    NSMutableDictionary *found = [NSMutableDictionary dictionary];
    for (NSNumber *number in [BTProcessList processes]) {
        if ([BTProgramEnd isWineAtPath:[BTProcessList executableOfProcess:number]]) {
            [found setObject:[BTProcessList commandLineOfProcess:number] ?: @"" forKey:number];
        }
    }
    return found;
}

+ (BOOL)isAnythingRunning
{
    return [wineProcesses() count] > 0;
}

+ (NSString *)programNameInCommandLine:(NSString *)line
{
    NSRange end = [line rangeOfString:@".exe" options:NSCaseInsensitiveSearch];
    if (end.length == 0) {
        return nil;
    }
    NSString *path = [[line substringToIndex:end.location] stringByReplacingOccurrencesOfString:@"/" withString:@"\\"];
    NSString *name = [[path componentsSeparatedByString:@"\\"] lastObject];
    BOOL isHelper = [path rangeOfString:@":\\windows\\" options:NSCaseInsensitiveSearch].length > 0;
    return isHelper || [name length] == 0 ? nil : name;
}

+ (NSArray *)programNames
{
    NSMutableSet *names = [NSMutableSet set];
    for (NSString *line in [wineProcesses() allValues]) {
        NSString *name = [self programNameInCommandLine:line];
        if (name != nil) {
            [names addObject:name];
        }
    }
    return [[names allObjects] sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
}

+ (NSArray *)endAll
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:patience];
    NSDictionary *left = wineProcesses();
    while ([left count] > 0 && [end timeIntervalSinceNow] > 0) {
        for (NSNumber *number in left) {
            kill([number intValue], SIGKILL);
        }
        [NSThread sleepForTimeInterval:0.05];
        left = wineProcesses();
    }
    return [left allValues];
}

@end
