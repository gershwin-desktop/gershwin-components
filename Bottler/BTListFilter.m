/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTListFilter.h"

#include <ctype.h>
#include <string.h>

/*
 * The texts lie behind each other as UTF-8, each ended by a zero byte.
 * Searching strings one object at a time took longer than the time between
 * two keys; no character of UTF-8 is found inside of another one.
 */
struct BTFilterText
{
    size_t name;
    /* Short name, identifier and tags, one per line. */
    size_t others;
};

typedef enum
{
    BTRankNameBegins,
    BTRankWordsBegin,
    BTRankInName,
    BTRankElsewhere,
    BTRankCount,
    BTRankNone = BTRankCount
} BTRank;

static NSArray *WordsOfText(NSString *text)
{
    NSString *plain = [text stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch
                                                locale:nil];
    NSMutableArray *words = [NSMutableArray array];
    for (NSString *word in [plain componentsSeparatedByCharactersInSet:
             [NSCharacterSet whitespaceAndNewlineCharacterSet]]) {
        if ([word length] > 0) {
            [words addObject:word];
        }
    }
    return words;
}

static size_t AppendText(NSMutableData *bytes, NSString *text)
{
    size_t start = [bytes length];
    const char *plain = [text UTF8String];
    [bytes appendBytes:plain length:strlen(plain) + 1];
    return start;
}

static BOOL BeginsWordOfName(const char *name, const char *word)
{
    for (const char *found = strstr(name, word); found != NULL; found = strstr(found + 1, word)) {
        /* Letters outside of ASCII have the high bit in each byte. */
        unsigned char before = found == name ? ' ' : (unsigned char)found[-1];
        if (before < 0x80 && !isalnum(before)) {
            return YES;
        }
    }
    return NO;
}

static BTRank RankOfTexts(const char *name, const char *others, const char *text,
                          const char **words, NSUInteger count)
{
    if (strncmp(name, text, strlen(text)) == 0) {
        return BTRankNameBegins;
    }
    BTRank rank = BTRankWordsBegin;
    for (NSUInteger i = 0; i < count; i++) {
        if (strstr(name, words[i]) == NULL) {
            if (strstr(others, words[i]) == NULL) {
                return BTRankNone;
            }
            rank = BTRankElsewhere;
        } else if (rank == BTRankWordsBegin && !BeginsWordOfName(name, words[i])) {
            rank = BTRankInName;
        }
    }
    return rank;
}

@implementation BTListFilter

@synthesize entries = _entries;

- (id)initWithEntries:(NSArray *)entries
{
    self = [super init];
    if (self != nil) {
        /* Lower case for both, because without a language set the comparison
           puts all capital letters first. */
        _entries = [[entries sortedArrayUsingComparator:^NSComparisonResult(BTCatalogEntry *a, BTCatalogEntry *b) {
            NSComparisonResult order = [[[a name] lowercaseString]
                localizedStandardCompare:[[b name] lowercaseString]];
            return order != NSOrderedSame ? order : [[a identifier] compare:[b identifier]];
        }] copy];
        _bytes = [[NSMutableData alloc] init];
        _texts = calloc([_entries count] + 1, sizeof(struct BTFilterText));
        if (_texts == NULL) {
            [self release];
            return nil;
        }
        NSUInteger index = 0;
        for (BTCatalogEntry *entry in _entries) {
            NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
            NSMutableArray *others = [NSMutableArray array];
            NSArray *texts = [[NSArray arrayWithObjects:[entry identifier], [entry moniker], nil]
                arrayByAddingObjectsFromArray:[entry tags]];
            for (NSString *text in texts) {
                [others addObject:[WordsOfText(text) componentsJoinedByString:@" "]];
            }
            _texts[index].name = AppendText(_bytes, [WordsOfText([entry name]) componentsJoinedByString:@" "]);
            _texts[index].others = AppendText(_bytes, [others componentsJoinedByString:@"\n"]);
            index++;
            [pool release];
        }
    }
    return self;
}

- (void)dealloc
{
    [_entries release];
    [_bytes release];
    free(_texts);
    [super dealloc];
}

- (NSArray *)entriesMatchingText:(NSString *)text
{
    NSArray *words = WordsOfText(text);
    NSUInteger count = [words count];
    if (count == 0) {
        return _entries;
    }
    const char *plainWords[count];
    for (NSUInteger i = 0; i < count; i++) {
        plainWords[i] = [[words objectAtIndex:i] UTF8String];
    }
    const char *plainText = [[words componentsJoinedByString:@" "] UTF8String];
    const char *bytes = [_bytes bytes];
    NSMutableArray *groups[BTRankCount];
    for (int i = 0; i < BTRankCount; i++) {
        groups[i] = [NSMutableArray array];
    }
    NSUInteger index = 0;
    for (BTCatalogEntry *entry in _entries) {
        BTRank rank = RankOfTexts(bytes + _texts[index].name, bytes + _texts[index].others, plainText,
                                  plainWords, count);
        if (rank != BTRankNone) {
            [groups[rank] addObject:entry];
        }
        index++;
    }
    for (int i = 1; i < BTRankCount; i++) {
        [groups[0] addObjectsFromArray:groups[i]];
    }
    return groups[0];
}

@end
