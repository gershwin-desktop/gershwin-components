/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BTCatalog.h"

/**
 * Finds programs while somebody types.  All texts are prepared once, which
 * takes a moment with the whole list, so make it on a background thread.
 */
@interface BTListFilter : NSObject
{
    NSArray *_entries;
    struct BTFilterText *_texts;
    NSMutableData *_bytes;
}

/** Takes BTCatalogEntry objects in any order. */
- (id)initWithEntries:(NSArray *)entries;

/** All of them, in the order of the alphabet of the person's language. */
@property (nonatomic, readonly) NSArray *entries;

/**
 * The entries that have every word of the text in their name, short name,
 * tags or identifier; case and accents do not matter.  First those whose name
 * begins with the text, then those where each word begins a word of the name,
 * then those with all words somewhere in the name, then the rest; each group
 * in the order of the alphabet.  Without a word: all entries.
 */
- (NSArray *)entriesMatchingText:(NSString *)text;

@end
