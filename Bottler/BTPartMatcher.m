/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTPartMatcher.h"
#include <fnmatch.h>

NSString * const BTPartMatcherErrorDomain = @"BTPartMatcherErrorDomain";

static BOOL Matches(NSString *name, NSString *pattern)
{
    return fnmatch([pattern UTF8String], [name UTF8String], 0) == 0;
}

@interface BTPartMatch ()
- (id)initWithFile:(NSString *)fileName architecture:(BTArchitecture)architecture
        candidates:(NSArray *)candidates verb:(NSString *)verb winget:(NSString *)winget
             title:(NSString *)title family:(NSString *)family;
- (id)initWithFile:(NSString *)fileName download:(NSDictionary *)download title:(NSString *)title family:(NSString *)family;
@end

@implementation BTPartMatch

@synthesize fileName = _fileName;
@synthesize architecture = _architecture;
@synthesize candidates = _candidates;
@synthesize verb = _verb;
@synthesize wingetIdentifier = _wingetIdentifier;
@synthesize download = _download;
@synthesize title = _title;
@synthesize family = _family;
@synthesize downloadSize = _downloadSize;

- (id)initWithFile:(NSString *)fileName architecture:(BTArchitecture)architecture
        candidates:(NSArray *)candidates verb:(NSString *)verb winget:(NSString *)winget
             title:(NSString *)title family:(NSString *)family
{
    self = [super init];
    if (self != nil)
    {
        _fileName = [fileName copy];
        _architecture = architecture;
        _candidates = [candidates copy];
        _verb = [verb copy];
        _wingetIdentifier = [winget copy];
        _title = [title copy];
        _family = [family copy];
    }
    return self;
}

- (void)dealloc
{
    [_fileName release];
    [_candidates release];
    [_verb release];
    [_wingetIdentifier release];
    [_download release];
    [_title release];
    [_family release];
    [super dealloc];
}

- (id)initWithFile:(NSString *)fileName download:(NSDictionary *)download title:(NSString *)title family:(NSString *)family
{
    self = [self initWithFile:fileName architecture:BTArchitectureX86 candidates:[NSArray array] verb:nil
                       winget:nil title:title family:family];
    if (self != nil)
    {
        _download = [download copy];
        _downloadSize = [[download objectForKey:@"Size"] longLongValue];
    }
    return self;
}

+ (instancetype)matchWithTitle:(NSString *)title winget:(NSString *)winget architecture:(BTArchitecture)architecture
{
    return [[[self alloc] initWithFile:nil architecture:architecture candidates:[NSArray array] verb:nil
                                winget:winget title:title family:nil] autorelease];
}

+ (instancetype)matchWithTitle:(NSString *)title entry:(NSString *)entry megabytes:(long long)megabytes
{
    BTPartMatch *match = [[[self alloc] initWithFile:nil architecture:BTArchitectureUnknown candidates:[NSArray array]
                                                verb:entry winget:nil title:title family:nil] autorelease];
    [match setDownloadSize:megabytes * 1000000];
    return match;
}

- (NSString *)titleWithSize
{
    long long megabytes = (_downloadSize + 500000) / 1000000;
    if (megabytes < 10)
    {
        return _title;
    }
    return [NSString stringWithFormat:NSLocalizedString(@"%@ (%lld MB)", @"Part with the size of its download"),
                     _title, megabytes];
}

- (BOOL)isDecided
{
    return _verb != nil || _wingetIdentifier != nil || _download != nil;
}

- (BOOL)isAmbiguous
{
    return ![self isDecided] && [_candidates count] > 0;
}

- (NSString *)partIdentifier
{
    if (_download != nil)
    {
        return [@"download:" stringByAppendingString:[_download objectForKey:@"SHA256"]];
    }
    if (_wingetIdentifier != nil)
    {
        return [@"winget:" stringByAppendingString:_wingetIdentifier];
    }
    return _verb != nil ? [@"winetricks:" stringByAppendingString:_verb] : nil;
}

@end

@implementation BTPartMatcher

@synthesize script = _script;
@synthesize rules = _rules;

- (id)initWithScript:(BTPartScript *)script rules:(NSArray *)rules
{
    self = [super init];
    if (self != nil)
    {
        _script = [script retain];
        _rules = [rules copy];
    }
    return self;
}

static id Fail(NSError **error, NSString *text)
{
    if (error != NULL)
    {
        *error = [NSError errorWithDomain:BTPartMatcherErrorDomain
                                     code:1
                                 userInfo:[NSDictionary dictionaryWithObject:text
                                                                      forKey:NSLocalizedDescriptionKey]];
    }
    return nil;
}

static BOOL IsListOfStrings(id value)
{
    if (![value isKindOfClass:[NSArray class]] || [value count] == 0)
    {
        return NO;
    }
    for (id item in value)
    {
        if (![item isKindOfClass:[NSString class]])
        {
            return NO;
        }
    }
    return YES;
}

static BOOL IsDownload(id value)
{
    return [value isKindOfClass:[NSDictionary class]]
        && [[value objectForKey:@"URL"] isKindOfClass:[NSString class]]
        && [[value objectForKey:@"SHA256"] isKindOfClass:[NSString class]]
        && [[value objectForKey:@"Size"] longLongValue] > 0
        && IsListOfStrings([value objectForKey:@"Files"]);
}

/* What is wrong with a rule, or nil. */
static NSString *Complaint(id rule)
{
    static NSSet *keys = nil;
    if (keys == nil)
    {
        keys = [[NSSet alloc] initWithObjects:@"Family", @"Title", @"Files", @"Entries", @"Winget", @"Download", @"Megabytes", nil];
    }
    if (![rule isKindOfClass:[NSDictionary class]])
    {
        return @"is not a dictionary";
    }
    for (NSString *key in rule)
    {
        if (![keys containsObject:key])
        {
            return [NSString stringWithFormat:@"has the unknown key %@", key];
        }
    }
    if (![[rule objectForKey:@"Family"] isKindOfClass:[NSString class]]
        || ![[rule objectForKey:@"Title"] isKindOfClass:[NSString class]])
    {
        return @"needs a Family and a Title";
    }
    id files = [rule objectForKey:@"Files"];
    id entries = [rule objectForKey:@"Entries"];
    id winget = [rule objectForKey:@"Winget"];
    id download = [rule objectForKey:@"Download"];
    if ((files != nil && !IsListOfStrings(files)) || (entries != nil && !IsListOfStrings(entries))
        || (winget != nil && ![winget isKindOfClass:[NSDictionary class]])
        || (download != nil && !IsDownload(download)))
    {
        return @"has a value of the wrong type";
    }
    if (files == nil && entries == nil && download == nil)
    {
        return @"names neither Files nor Entries";
    }
    if (entries == nil && winget == nil && download == nil)
    {
        return @"names nothing to install";
    }
    return nil;
}

+ (instancetype)matcherWithScriptPath:(NSString *)scriptPath
                            rulesPath:(NSString *)rulesPath
                                error:(NSError **)error
{
    BTPartScript *script = [BTPartScript scriptWithPath:scriptPath error:error];
    if (script == nil)
    {
        return nil;
    }
    NSArray *rules = [NSArray arrayWithContentsOfFile:rulesPath];
    if (rules == nil)
    {
        return Fail(error, [NSString stringWithFormat:@"The rules %@ cannot be read.", rulesPath]);
    }
    NSUInteger number = 0;
    for (id rule in rules)
    {
        number++;
        NSString *complaint = Complaint(rule);
        if (complaint != nil)
        {
            return Fail(error, [NSString stringWithFormat:@"Rule %lu in %@ %@.",
                                         (unsigned long)number, rulesPath, complaint]);
        }
    }
    return [[[self alloc] initWithScript:script rules:rules] autorelease];
}

- (void)dealloc
{
    [_script release];
    [_rules release];
    [super dealloc];
}

/* The first pattern with a hit decides; within it the highest number. */
static BTPartVerb *PreferredVerb(NSArray *verbs, NSArray *patterns)
{
    for (NSString *pattern in patterns)
    {
        BTPartVerb *best = nil;
        for (BTPartVerb *verb in verbs)
        {
            if (Matches([verb name], pattern)
                && (best == nil || [[verb name] compare:[best name] options:NSNumericSearch] == NSOrderedDescending))
            {
                best = verb;
            }
        }
        if (best != nil)
        {
            return best;
        }
    }
    return nil;
}

- (BTPartMatch *)matchForFile:(NSString *)fileName architecture:(BTArchitecture)architecture
{
    NSString *name = [fileName lowercaseString];
    NSArray *verbs = [_script verbsForFile:name architecture:architecture];
    NSMutableArray *names = [NSMutableArray array];
    for (BTPartVerb *verb in verbs)
    {
        [names addObject:[verb name]];
    }

    for (NSDictionary *rule in _rules)
    {
        NSArray *files = [rule objectForKey:@"Files"];
        NSDictionary *download = [rule objectForKey:@"Download"];
        NSString *title = [[NSBundle mainBundle] localizedStringForKey:[rule objectForKey:@"Title"] value:nil table:nil];
        if (architecture == BTArchitectureX86 && [[download objectForKey:@"Files"] containsObject:name])
        {
            return [[[BTPartMatch alloc] initWithFile:name download:download title:title
                                               family:[rule objectForKey:@"Family"]] autorelease];
        }
        BOOL covers = files == nil;
        for (NSString *pattern in files)
        {
            covers = covers || Matches(name, pattern);
        }
        if (!covers)
        {
            continue;
        }
        BTPartVerb *verb = PreferredVerb(verbs, [rule objectForKey:@"Entries"]);
        NSString *winget = [[rule objectForKey:@"Winget"] objectForKey:BTArchitectureName(architecture)];
        if (files == nil && verb == nil)
        {
            continue;
        }
        if (verb == nil && winget == nil)
        {
            continue;
        }
        BTPartMatch *match = [[[BTPartMatch alloc] initWithFile:name architecture:architecture candidates:names
                                                           verb:[verb name] winget:winget
                                                          title:title
                                                         family:[rule objectForKey:@"Family"]] autorelease];
        if (winget == nil)
        {
            [match setDownloadSize:[[rule objectForKey:@"Megabytes"] longLongValue] * 1000000];
        }
        return match;
    }

    BTPartVerb *chosen = [verbs count] == 1 ? [verbs objectAtIndex:0] : nil;
    if (chosen == nil)
    {
        /* An entry named like the file installs just that file. */
        for (BTPartVerb *verb in verbs)
        {
            if ([[verb name] isEqualToString:[name stringByDeletingPathExtension]])
            {
                chosen = verb;
            }
        }
    }
    return [[[BTPartMatch alloc] initWithFile:name architecture:architecture candidates:names
                                         verb:[chosen name] winget:nil title:[chosen title]
                                       family:nil] autorelease];
}

@end
