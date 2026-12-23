/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BTCatalog.h"

/**
 * What a list writes for a program from the index alone.  Several hundred
 * programs share their name with another one: other makers, languages,
 * editions.  The index tells them apart by the identifier only.
 */
@interface BTListNames : NSObject
{
    NSDictionary *_differences;
}

/** The BTCatalogEntry objects that stand in one list. */
- (id)initWithEntries:(NSArray *)entries;

/**
 * The name; where others in the list have the same one, followed by what is
 * different: "FreeCAD (Weekly)", "Quill (Automattic)".
 */
- (NSString *)nameForEntry:(BTCatalogEntry *)entry;

/** Maker and tags, until the description is there: "Audacity - audio, mp3". */
+ (NSString *)hintForEntry:(BTCatalogEntry *)entry;

@end
