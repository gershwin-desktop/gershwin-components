/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BTPartScript.h"

extern NSString * const BTPartMatcherErrorDomain;

/** What can supply one missing library. */
@interface BTPartMatch : NSObject
{
    NSString *_fileName;
    BTArchitecture _architecture;
    NSArray *_candidates;
    NSString *_verb;
    NSString *_wingetIdentifier;
    NSDictionary *_download;
    NSString *_title;
    NSString *_family;
    long long _downloadSize;
}

@property (nonatomic, readonly) NSString *fileName;
@property (nonatomic, readonly) BTArchitecture architecture;
/** Names of all winetricks entries that install the file. */
@property (nonatomic, readonly) NSArray *candidates;
/** The entry to use, or nil: none, or several and no rule decides. */
@property (nonatomic, readonly) NSString *verb;
/** The winget package with the same runtime, preferred to the entry. */
@property (nonatomic, readonly) NSString *wingetIdentifier;
/** URL, SHA256, Size and Files of the rule, preferred to both others, or nil. */
@property (nonatomic, readonly) NSDictionary *download;
/** Plain name for the person, such as "Visual Basic 6 runtime". */
@property (nonatomic, readonly) NSString *title;
/** Name of the rule that decided, or nil. */
@property (nonatomic, readonly) NSString *family;

/** Bytes; 0 when it is small or not known. */
@property (nonatomic, assign) long long downloadSize;
/** The title, with the size when that is worth a thought: "... (317 MB)". */
- (NSString *)titleWithSize;

/** A part that is known without a missing file. */
+ (instancetype)matchWithTitle:(NSString *)title winget:(NSString *)winget architecture:(BTArchitecture)architecture;
+ (instancetype)matchWithTitle:(NSString *)title entry:(NSString *)entry megabytes:(long long)megabytes;

/** YES when a part was found and it is clear which one. */
- (BOOL)isDecided;
/** YES when several entries install the file and nothing decides. */
- (BOOL)isAmbiguous;
/** "download:SHA256", "winget:ID", "winetricks:ENTRY" or nil; equal for files of one part. */
- (NSString *)partIdentifier;

@end

/**
 * Finds the part that supplies a missing library: the candidates come from
 * the winetricks script in use, the choice between them from PartRules.plist,
 * where the first rule that covers a file decides.
 *
 * A rule covers a family of libraries and has these keys:
 *   Family     name of the rule
 *   Title      plain name of the part for the person
 *   Files      name patterns; without them the rule covers all files its
 *              Entries install
 *   Entries    entry name patterns in the order of preference; of several
 *              that match one pattern the highest number wins
 *   Winget     winget package id by architecture
 *   Download   a cabinet or .msi file with libraries for 32-bit programs: URL,
 *              SHA256, Size and Files, the names of those to take from it;
 *              every one is found for the rule; Register is YES when
 *              programs find them through the registry; Needs names a
 *              file whose part has to be there before
 *   Megabytes  what the entry downloads, when that is much
 */
@interface BTPartMatcher : NSObject
{
    BTPartScript *_script;
    NSArray *_rules;
}

- (id)initWithScript:(BTPartScript *)script rules:(NSArray *)rules;
+ (instancetype)matcherWithScriptPath:(NSString *)scriptPath
                            rulesPath:(NSString *)rulesPath
                                error:(NSError **)error;

@property (nonatomic, readonly) BTPartScript *script;
@property (nonatomic, readonly) NSArray *rules;

/** Never nil; a match without candidates and winget id means "not known". */
- (BTPartMatch *)matchForFile:(NSString *)fileName architecture:(BTArchitecture)architecture;

@end
