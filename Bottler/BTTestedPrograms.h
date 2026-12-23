/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BTPartMatcher.h"

/** In TestedPrograms.plist: variables the program is started with. */
#define BTTestedEnvironment @"Environment"
/** Libraries of Wine the program must not find, without ".dll". */
#define BTTestedHiddenLibraries @"HiddenLibraries"
/**
 * Parts nothing in the program's files tells of: a list with the winetricks
 * entry, a plain title and the size of the download.
 */
#define BTTestedParts @"Parts"
#define BTTestedPartEntry @"Entry"
#define BTTestedPartTitle @"Title"
#define BTTestedPartMegabytes @"Megabytes"
/** What goes wrong without the setting, in every entry. */
#define BTTestedReason @"Reason"
/** What the test was made with, in every entry. */
#define BTTestedProgramVersion @"ProgramVersion"
#define BTTestedWineVersion @"WineVersion"
#define BTTestedDate @"Date"

/**
 * Settings single programs from the list need, each found by our own test
 * with and without it.  Everything works without an entry; most programs
 * need none.
 */
@interface BTTestedPrograms : NSObject
{
    NSDictionary *_entries;
}

/** Nil when the file is damaged or an entry does not say how it was tested. */
- (id)initWithPath:(NSString *)path error:(NSError **)error;

/** Name -> value, or nil when the program needs none. */
- (NSDictionary *)environmentForIdentifier:(NSString *)identifier;
/** Names, or nil when the program needs none hidden. */
- (NSArray *)hiddenLibrariesForIdentifier:(NSString *)identifier;
/** BTPartMatch objects, empty when the program needs none. */
- (NSArray *)partsForIdentifier:(NSString *)identifier;

@end
