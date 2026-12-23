/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTListNames.h"

static const NSUInteger BTShownTags = 6;

static NSString *LettersAndDigits(NSString *text)
{
    /* Kept: turning the set around takes 140 KB each time. */
    static NSCharacterSet *others = nil;
    if (others == nil) {
        others = [[[NSCharacterSet alphanumericCharacterSet] invertedSet] retain];
    }
    return [[[text lowercaseString] componentsSeparatedByCharactersInSet:others] componentsJoinedByString:@""];
}

static NSArray *PartsOfIdentifier(BTCatalogEntry *entry)
{
    return [[entry identifier] componentsSeparatedByString:@"."];
}

/* How many parts at the start all identifiers have in common; at least one
   part of each stays over. */
static NSUInteger CommonParts(NSArray *entries)
{
    NSArray *first = PartsOfIdentifier([entries objectAtIndex:0]);
    NSUInteger common = [first count] - 1;
    for (BTCatalogEntry *entry in entries) {
        NSArray *parts = PartsOfIdentifier(entry);
        NSUInteger same = 0;
        while (same < common && same + 1 < [parts count]
               && [[parts objectAtIndex:same] caseInsensitiveCompare:[first objectAtIndex:same]] == NSOrderedSame) {
            same++;
        }
        common = same;
    }
    return common;
}

/* The makers when they are all different, else what follows the common part,
   without a repetition of the name as long as that leaves them different. */
static NSArray *DifferencesOfEntries(NSArray *entries)
{
    NSUInteger common = CommonParts(entries);
    NSMutableArray *makers = [NSMutableArray array];
    NSMutableArray *rests = [NSMutableArray array];
    NSMutableArray *shorterRests = [NSMutableArray array];
    for (BTCatalogEntry *entry in entries) {
        NSArray *parts = PartsOfIdentifier(entry);
        NSArray *rest = [parts subarrayWithRange:NSMakeRange(common, [parts count] - common)];
        [makers addObject:[parts objectAtIndex:0]];
        [rests addObject:[rest componentsJoinedByString:@" "]];
        if ([LettersAndDigits([rest objectAtIndex:0]) isEqualToString:LettersAndDigits([entry name])]) {
            rest = [rest subarrayWithRange:NSMakeRange(1, [rest count] - 1)];
        }
        [shorterRests addObject:[rest componentsJoinedByString:@" "]];
    }
    for (NSArray *texts in [NSArray arrayWithObjects:makers, shorterRests, nil]) {
        NSMutableSet *different = [NSMutableSet set];
        for (NSString *text in texts) {
            [different addObject:[text lowercaseString]];
        }
        if ([different count] == [texts count]) {
            return texts;
        }
    }
    return rests;
}

@implementation BTListNames

- (id)initWithEntries:(NSArray *)entries
{
    self = [super init];
    if (self != nil) {
        NSMutableDictionary *byName = [NSMutableDictionary dictionary];
        for (BTCatalogEntry *entry in entries) {
            NSString *name = [[entry name] lowercaseString];
            NSMutableArray *same = [byName objectForKey:name];
            if (same == nil) {
                same = [NSMutableArray array];
                [byName setObject:same forKey:name];
            }
            [same addObject:entry];
        }
        NSMutableDictionary *differences = [NSMutableDictionary dictionary];
        for (NSString *name in byName) {
            NSArray *same = [byName objectForKey:name];
            if ([same count] > 1) {
                NSArray *texts = DifferencesOfEntries(same);
                for (NSUInteger i = 0; i < [same count]; i++) {
                    [differences setObject:[texts objectAtIndex:i] forKey:[[same objectAtIndex:i] identifier]];
                }
            }
        }
        _differences = [differences copy];
    }
    return self;
}

- (void)dealloc
{
    [_differences release];
    [super dealloc];
}

- (NSString *)nameForEntry:(BTCatalogEntry *)entry
{
    NSString *difference = [_differences objectForKey:[entry identifier]];
    if ([difference length] == 0) {
        return [entry name];
    }
    return [NSString stringWithFormat:@"%@ (%@)", [entry name], difference];
}

+ (NSString *)hintForEntry:(BTCatalogEntry *)entry
{
    NSString *maker = [PartsOfIdentifier(entry) objectAtIndex:0];
    /* Many programs carry the same tags once more in other scripts. */
    NSMutableArray *tags = [NSMutableArray array];
    for (NSString *tag in [entry tags]) {
        if ([tags count] < BTShownTags && [tag canBeConvertedToEncoding:NSASCIIStringEncoding]) {
            [tags addObject:tag];
        }
    }
    if ([tags count] == 0) {
        return maker;
    }
    return [NSString stringWithFormat:@"%@ - %@", maker, [tags componentsJoinedByString:@", "]];
}

@end
