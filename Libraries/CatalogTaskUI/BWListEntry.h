/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class NSImage;

/* What BWListCell shows of an entry in a list of programs. Foundation only,
   so a model class can adopt it and still be used without a display. */
@protocol BWListEntry <NSObject>
- (NSString *)name;
/* One line about the entry; nil or empty leaves the name on its own. */
- (NSString *)desc;
@optional
/* An entry that answers this has room kept for an icon, also while it is
   nil, so the text does not move when the icon arrives. */
- (NSImage *)icon;
@end
