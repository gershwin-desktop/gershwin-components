/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef PLCameraCard_h
#define PLCameraCard_h

#import <Foundation/Foundation.h>

/// One line of the mount table.
@interface PLMount : NSObject
@property (nonatomic, copy) NSString *device;
@property (nonatomic, copy) NSString *mountPoint;
@property (nonatomic, copy) NSString *type;
@end

/**
 * A memory card, or a camera the system mounts as a folder: a volume
 * with a DCIM folder, where cameras keep what they record.
 */
@interface PLCameraCard : NSObject
@property (nonatomic, readonly, copy) NSString *mountPoint;
/// The volume's name, as the person knows the card.
@property (nonatomic, readonly, copy) NSString *name;
/// The block device, when the mount table names one.
@property (nonatomic, readonly, copy) NSString *device;
@property (nonatomic, readonly, copy) NSString *dcimPath;
/// Which file system the DCIM folder is on and when it was made, so a
/// card put in where another was, under the same name and device, is
/// not taken for the one before.
@property (nonatomic, copy) NSString *stamp;

- (instancetype)initWithMountPoint:(NSString *)mountPoint device:(NSString *)device dcim:(NSString *)dcim;
@end

/**
 * Finds the cards that are mounted.  Everything but -systemMounts works
 * on what it is given, so the rules can be checked without a card.
 */
@interface PLCardDetector : NSObject

/// The mounts of a table in the format of /proc/self/mounts (and
/// fstab), with the octal escapes of names undone.
+ (NSArray *)mountsFromMountTable:(NSString *)text;

/// Where desktops mount removable volumes for USER: /media/USER,
/// /run/media/USER, /media and /mnt.
+ (NSArray *)mountRootsForUser:(NSString *)user;

/// The cards among MOUNTS and the folders directly in ROOTS: those
/// holding a DCIM folder.  Only mounts in ROOTS or of a type cards use
/// are looked into, so a slow network mount is never touched.  Sorted
/// by name, each once.
+ (NSArray *)cardsFromMounts:(NSArray *)mounts roots:(NSArray *)roots;

/// What the source list calls each of CARDS: its name, and when two
/// have the same name, its device after it ("NO NAME (sdb1)"), or a
/// number when there is no device to tell them apart.
+ (NSArray *)titlesForCards:(NSArray *)cards;

/// This computer's mount table.
+ (NSArray *)systemMounts;

/// The cards mounted now, for the user running the program.
+ (NSArray *)currentCards;

/// udisksctl in the folders of SEARCHPATH (a PATH value), else nil.
+ (NSString *)ejectToolInSearchPath:(NSString *)searchPath;

/// The udisksctl argument lists that eject CARD (unmount, then power
/// off), or nil when its device is not known.
+ (NSArray *)ejectArgumentsForCard:(PLCameraCard *)card;

/// What to tell the person when the eject step ARGUMENTS of TOOL ended
/// with STATUS (-1 when it could not be started) and wrote OUTPUT: a
/// busy card is one a program still uses; anything else is said as the
/// tool said it.
+ (NSString *)ejectFailureMessageForTool:(NSString *)tool arguments:(NSArray *)arguments status:(int)status
                                  output:(NSString *)output;

@end

#endif /* PLCameraCard_h */
