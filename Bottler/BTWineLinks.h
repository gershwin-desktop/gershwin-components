/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

extern NSString * const BTWineLinksErrorDomain;

/**
 * Wine puts a copy of every file of its own into each program's Windows
 * folder, about 550 MB.  This replaces the copies by links into the shared
 * Wine, and brings the copies back.
 *
 * An installer must never run on links: it would write through them into the
 * shared Wine, and read-only permissions do not stop it, because Wine clears
 * them for a file of the same person.
 */
@interface BTWineLinks : NSObject

/** Replaces every file that is byte-identical to one of Wine's by a link. */
+ (BOOL)linkPrefix:(NSString *)prefix toWine:(NSString *)wine error:(NSError **)error;

/** Replaces every link into a Wine by a writable copy of its file. */
+ (BOOL)copyLinkedFilesInPrefix:(NSString *)prefix error:(NSError **)error;

/**
 * Points the links at this Wine folder when they name another one, as after
 * the person's home moved.  Reads one link when nothing has to be done.
 */
+ (BOOL)pointPrefix:(NSString *)prefix atWine:(NSString *)wine error:(NSError **)error;

@end
