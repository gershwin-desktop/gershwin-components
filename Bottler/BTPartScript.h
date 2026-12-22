/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BTProgramFile.h"

extern NSString * const BTPartScriptErrorDomain;

/** One entry of the winetricks script that installs libraries. */
@interface BTPartVerb : NSObject
{
    NSString *_name;
    NSString *_title;
    BOOL _isManualDownload;
    BOOL _isUsable;
    NSSet *_names32;
    NSSet *_names64;
}

@property (nonatomic, readonly) NSString *name;
@property (nonatomic, readonly) NSString *title;
/** The person would have to fetch the files. */
@property (nonatomic, readonly) BOOL isManualDownload;
/** NO when the entry refuses a prefix for 32 and 64-bit programs. */
@property (nonatomic, readonly) BOOL isUsable;

/** Lower-case .dll and .ocx names it puts into the system folder. */
- (NSSet *)fileNamesForArchitecture:(BTArchitecture)architecture;

@end

/**
 * Reads out of the winetricks script which entry installs which library.
 *
 * The script is never run.  Its functions are followed closely enough to see
 * which files end up in the system folders:
 *
 *  - copy, move and extract commands whose target is a system folder, also
 *    inside helper functions and loops over names; these say for which
 *    architecture;
 *  - the installed_file lines of the description;
 *  - libraries the entry sets to "native", and libraries its title lists,
 *    when the entry runs an installer, because then no command names them.
 *
 * What a command extracts with a wildcard counts only for names that another
 * entry spells out.  Entries that only call other entries install nothing of
 * their own.
 */
@interface BTPartScript : NSObject
{
    NSString *_version;
    NSArray *_verbs;
    NSDictionary *_verbsByFile32;
    NSDictionary *_verbsByFile64;
}

+ (instancetype)scriptWithPath:(NSString *)path error:(NSError **)error;
+ (instancetype)scriptWithString:(NSString *)text error:(NSError **)error;

@property (nonatomic, readonly) NSString *version;
/** All entries of the "dlls" category, in the order of the script. */
@property (nonatomic, readonly) NSArray *verbs;

/** Usable entries that install the file, in the order of the script. */
- (NSArray *)verbsForFile:(NSString *)fileName architecture:(BTArchitecture)architecture;
/** All names some usable entry installs, sorted. */
- (NSArray *)fileNamesForArchitecture:(BTArchitecture)architecture;

@end
