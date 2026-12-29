/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBSearchIndex.h"
#import "MBMenuNode.h"
#import "MenuDesktopEntryNames.h"

const NSUInteger MBSearchMaxResults = 15;

/* Fewer menu results than this bring programs and paths in (Q325). */
static const NSUInteger MBSearchFewMenuResults = 3;

@interface MBSearchResult ()
@property (nonatomic, readwrite, copy) NSString *title;
@property (nonatomic, readwrite, strong) MBMenuNode *node;
@property (nonatomic, readwrite, copy) NSString *group;
@property (nonatomic, readwrite, copy) NSString *topMenu;
@property (nonatomic, readwrite) BOOL enabled;
@property (nonatomic, readwrite) BOOL bringsProgramForward;
/* The item's own title, which the first three ranks look at. */
@property (nonatomic, copy) NSString *name;
@end

@implementation MBSearchResult
@end

@implementation MBSearchPrograms
@end

static MBSearchResult *Result(NSString *title, NSString *group, MBMenuNode *node, BOOL enabled)
{
    MBSearchResult *result = [[MBSearchResult alloc] init];
    result.title = title;
    result.name = title;
    result.group = group;
    result.node = node;
    result.enabled = enabled;
    return result;
}

static MBSearchResult *Open(NSString *title, NSString *group, NSString *path, BOOL enabled)
{
    MBSearchResult *result = Result(title, group, [MBMenuNode itemWithTitle:title
                                                                       token:@{@"open": path}],
                                    enabled);
    result.bringsProgramForward = [[path pathExtension] isEqualToString:@"app"];
    return result;
}

static void Collect(NSArray *nodes, NSString *path, NSString *top, NSMutableArray *entries)
{
    for (MBMenuNode *node in nodes) {
        NSDictionary *token = [node.token isKindOfClass:[NSDictionary class]] ? node.token : nil;
        if ([node isSeparator] || [token[@"command"] isEqualToString:@"search"]) {
            continue;
        }
        NSString *title = node.children != nil ? [node.title stringByAppendingString:@" \u25B7"]
                                               : node.title;
        NSString *itemPath = path != nil ? [NSString stringWithFormat:@"%@ %@", path, title] : title;
        if (node.children != nil) {
            Collect(node.children, itemPath, top ?: node.title, entries);
        } else if (node.token != nil) {
            MBSearchResult *entry = Result(itemPath, @"menu", node, node.enabled);
            entry.name = node.title;
            entry.topMenu = top;
            entry.bringsProgramForward = [[token[@"open"] pathExtension] isEqualToString:@"app"];
            [entries addObject:entry];
        }
    }
}

NSArray *MBSearchMenuEntries(NSArray *menus)
{
    NSMutableArray *entries = [NSMutableArray array];
    Collect(menus, nil, nil, entries);
    return entries;
}

NSArray *MBSearchExecArguments(NSString *exec)
{
    NSMutableArray *argv = [NSMutableArray array];
    NSMutableString *word = nil;
    BOOL quoted = NO;
    NSUInteger length = [exec length];
    for (NSUInteger i = 0; i < length; i++) {
        unichar c = [exec characterAtIndex:i];
        unichar next = i + 1 < length ? [exec characterAtIndex:i + 1] : 0;
        if (c == '"') {
            quoted = !quoted;
            word = word ?: [NSMutableString string];
        } else if (c == '\\' && quoted && next != 0) {
            [word appendFormat:@"%C", next];
            i++;
        } else if (c == '%' && next != 0) {
            /* A field code stands for files or URLs the program is opened
               with; the search opens it with none. */
            if (next == '%') {
                word = word ?: [NSMutableString string];
                [word appendString:@"%"];
            }
            i++;
        } else if ((c == ' ' || c == '\t') && !quoted) {
            if (word != nil) {
                [argv addObject:word];
            }
            word = nil;
        } else {
            word = word ?: [NSMutableString string];
            [word appendFormat:@"%C", c];
        }
    }
    if (word != nil) {
        [argv addObject:word];
    }
    return argv;
}

static NSUInteger Rank(MBSearchResult *entry, NSString *query)
{
    NSString *title = [entry.name lowercaseString];
    if ([title hasPrefix:query]) {
        return 0;
    }
    if ([title rangeOfString:[@" " stringByAppendingString:query]].location != NSNotFound) {
        return 1;
    }
    if ([title rangeOfString:query].location != NSNotFound) {
        return 2;
    }
    if ([[entry.title lowercaseString] rangeOfString:query].location != NSNotFound) {
        return 3;
    }
    return NSNotFound;
}

static BOOL Full(NSArray *results)
{
    return [results count] >= MBSearchMaxResults;
}

static void AddPrograms(NSMutableArray *results, NSString *query, MBSearchPrograms *programs)
{
    NSMutableSet *taken = [NSMutableSet set];
    for (NSDictionary *app in programs.applications) {
        if ([[app[@"name"] lowercaseString] hasPrefix:query] && !Full(results)) {
            [results addObject:Open(app[@"name"], @"app", app[@"path"], YES)];
        }
        [taken addObject:app[@"name"]];
    }
    for (NSDictionary *entry in programs.entries) {
        NSArray *argv = entry[@"argv"];
        if ([[entry[@"name"] lowercaseString] hasPrefix:query] && !Full(results)
            && ![taken containsObject:entry[@"name"]]) {
            MBSearchResult *result = Result(entry[@"name"], @"entry",
                                            [MBMenuNode itemWithTitle:entry[@"name"]
                                                                token:@{@"run": argv}],
                                            YES);
            result.bringsProgramForward = YES;
            [results addObject:result];
        }
        [taken addObject:[argv[0] lastPathComponent]];
    }
    for (NSDictionary *command in programs.commands) {
        if ([[command[@"name"] lowercaseString] hasPrefix:query] && !Full(results)
            && ![taken containsObject:command[@"name"]]) {
            MBSearchResult *result = Result(command[@"path"], @"command",
                                            [MBMenuNode itemWithTitle:command[@"name"]
                                                                token:@{@"run": @[ command[@"path"] ]}],
                                            YES);
            result.bringsProgramForward = YES;
            [results addObject:result];
        }
    }
}

static void AddPaths(NSMutableArray *results, NSString *query,
                     NSArray *(^contents)(NSString *folder), BOOL (^isDirectory)(NSString *path))
{
    /* A path ending in a slash lists that folder; else the folder it is
       in, by its last part. */
    BOOL inside = [query hasSuffix:@"/"];
    NSString *expanded = [query stringByExpandingTildeInPath];
    NSString *folder = [(inside ? expanded : [expanded stringByDeletingLastPathComponent])
                           stringByStandardizingPath];
    NSString *prefix = inside ? @"" : [[expanded lastPathComponent] lowercaseString];
    if ([folder length] == 0) {
        folder = @"/";
    }
    for (NSString *name in contents(folder)) {
        /* hasPrefix: answers NO for an empty prefix. */
        if (([prefix length] == 0 || [[name lowercaseString] hasPrefix:prefix]) && !Full(results)) {
            NSString *path = [folder stringByAppendingPathComponent:name];
            [results addObject:Open(path, @"path", path, isDirectory(path))];
        }
    }
}

NSArray *MBSearchResults(NSArray *entries, NSString *query, MBSearchPrograms *programs,
                         NSArray *(^contents)(NSString *folder),
                         BOOL (^isDirectory)(NSString *path))
{
    NSMutableArray *results = [NSMutableArray array];
    NSString *lower = [query lowercaseString];
    if ([lower length] == 0) {
        return results;
    }
    /* Ranked before the cap: "Player" before "MPlayer" for "play". */
    for (NSUInteger rank = 0; rank < 4 && !Full(results); rank++) {
        for (MBSearchResult *entry in entries) {
            if (Rank(entry, lower) == rank && !Full(results)) {
                [results addObject:entry];
            }
        }
    }
    if ([results count] < MBSearchFewMenuResults) {
        if ([query hasPrefix:@"/"] || [query hasPrefix:@"~"] || [query hasPrefix:@"."]) {
            AddPaths(results, query, contents, isDirectory);
        } else {
            AddPrograms(results, lower, programs);
        }
    }
    return results;
}

BOOL MBSearchWantsFiles(NSArray *results, NSString *query)
{
    NSUInteger menuResults = 0;
    for (MBSearchResult *result in results) {
        menuResults += [result.group isEqualToString:@"menu"] ? 1 : 0;
    }
    return menuResults < MBSearchFewMenuResults && [query length] >= 2;
}

NSArray *MBSearchResultsWithFiles(NSArray *results, NSArray *paths)
{
    NSMutableArray *merged = [results mutableCopy];
    NSMutableSet *shown = [NSMutableSet set];
    for (MBSearchResult *result in results) {
        [shown addObject:result.title];
    }
    for (NSString *path in paths) {
        if (!Full(merged) && ![shown containsObject:path]) {
            [merged addObject:Open(path, @"file", path, YES)];
            [shown addObject:path];
        }
    }
    return merged;
}

NSArray *MBSearchRows(NSArray *results, NSUInteger maxRows)
{
    NSMutableArray *rows = [NSMutableArray array];
    MBSearchResult *previous = nil;
    NSUInteger shown = 0;
    for (MBSearchResult *result in results) {
        /* Separators are drawn a few pixels high, so only results count. */
        if (shown++ >= maxRows) {
            break;
        }
        if (previous != nil
            && (![result.group isEqualToString:previous.group]
                || ([result.group isEqualToString:@"menu"]
                    && ![result.topMenu isEqualToString:previous.topMenu]))) {
            [rows addObject:[NSNull null]];
        }
        [rows addObject:result];
        previous = result;
    }
    return rows;
}

NSInteger MBSearchStep(NSArray *rows, NSInteger current, NSInteger step)
{
    NSInteger count = (NSInteger)[rows count];
    if (count == 0) {
        return -1;
    }
    NSInteger index = current >= 0 ? current : (step > 0 ? -1 : count);
    for (NSInteger tried = 0; tried < count; tried++) {
        index = (index + step + count) % count;
        MBSearchResult *row = rows[(NSUInteger)index];
        if ([row isKindOfClass:[MBSearchResult class]] && row.enabled) {
            return index;
        }
    }
    return -1;
}

static NSArray *Contents(NSString *folder)
{
    return [[[NSFileManager defaultManager] contentsOfDirectoryAtPath:folder error:NULL]
               sortedArrayUsingSelector:@selector(caseInsensitiveCompare:)] ?: @[];
}

MBSearchPrograms *MBSearchProgramsScan(NSArray *appFolders, NSArray *entryFolders, NSString *path)
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray *applications = [NSMutableArray array];
    for (NSString *folder in appFolders) {
        for (NSString *name in Contents(folder)) {
            if ([[name pathExtension] isEqualToString:@"app"]) {
                [applications addObject:@{@"name": [name stringByDeletingPathExtension],
                                          @"path": [folder stringByAppendingPathComponent:name]}];
            }
        }
    }
    [applications sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"name"] caseInsensitiveCompare:b[@"name"]];
    }];
    NSMutableArray *entries = [NSMutableArray array];
    NSMutableSet *files = [NSMutableSet set];
    for (NSString *folder in entryFolders) {
        for (NSString *file in Contents(folder)) {
            if (![[file pathExtension] isEqualToString:@"desktop"] || [files containsObject:file]) {
                continue;
            }
            [files addObject:file];
            NSString *text = [NSString stringWithContentsOfFile:[folder stringByAppendingPathComponent:file]
                                                       encoding:NSUTF8StringEncoding error:NULL];
            NSDictionary *fields = MenuDesktopEntryFields(text);
            NSString *exec = nil;
            for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
                if ([line hasPrefix:@"NoDisplay=true"]) {
                    fields = nil;
                }
                if (exec == nil && [line hasPrefix:@"Exec="]) {
                    exec = [line substringFromIndex:5];
                }
            }
            NSArray *argv = MBSearchExecArguments(exec);
            if (fields != nil && [argv count] > 0) {
                [entries addObject:@{@"name": fields[@"Name"], @"argv": argv}];
            }
        }
    }
    /* A name in two folders runs from the first, as in a shell. */
    NSMutableArray *commands = [NSMutableArray array];
    NSMutableSet *names = [NSMutableSet set];
    for (NSString *folder in [path componentsSeparatedByString:@":"]) {
        for (NSString *name in [folder length] > 0 ? Contents(folder) : @[]) {
            NSString *file = [folder stringByAppendingPathComponent:name];
            BOOL isDir = NO;
            if (![names containsObject:name] && [fm isExecutableFileAtPath:file]
                && [fm fileExistsAtPath:file isDirectory:&isDir] && !isDir) {
                [commands addObject:@{@"name": name, @"path": file}];
                [names addObject:name];
            }
        }
    }
    MBSearchPrograms *programs = [[MBSearchPrograms alloc] init];
    programs.applications = applications;
    programs.entries = entries;
    programs.commands = commands;
    return programs;
}
