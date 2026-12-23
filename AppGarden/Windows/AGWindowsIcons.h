/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Where the icon of a program is, and what of it is shown. */
@interface AGWindowsIcon : NSObject

@property (nonatomic, strong, readonly) NSURL *URL;

/*
 * The file from there as a PNG file, the largest picture of an ICO file. Nil
 * for another file than the one whose checksum is known, a rejected picture,
 * one too small for a card and anything else. The data is not trusted.
 */
- (NSData *)pictureInData:(NSData *)data;

@end

/*
 * Chooses the icons of Windows programs. The icon winget's manifest names is
 * the program's own and comes with a checksum. UniGetUI's list, which has
 * more, is asked after it. It names packages of several collections in short,
 * so a name counts only when one program of our list is called like that.
 *
 * A wrong icon is worse than none: Resources/WindowsIcons.plist has the
 * pictures and the matches found to be wrong, each with the reason.
 */
@interface AGWindowsIcons : NSObject

/* path is where UniGetUI's list is kept, rulesPath the property list. */
- (instancetype)initWithPath:(NSString *)path rulesPath:(NSString *)rulesPath NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/* Downloads the list when there is none of today; NO when nothing new came.
   Waits for the network. */
- (BOOL)refresh;

/* Reads the stored list for the programs with these identifiers. */
- (void)readForIdentifiers:(NSArray<NSString *> *)identifiers;

/* Nil when none is known. The address and the checksum are those of the
   manifest, or nil. */
- (AGWindowsIcon *)iconForIdentifier:(NSString *)identifier
                   manifestURLString:(NSString *)urlString
                              sha256:(NSString *)sha256;

@end
