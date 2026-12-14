/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Which file types of an application get a document icon drawn by
 * make_services, and whether a drawn icon is still current.  Foundation
 * only, so it can be tested without a display. */

#import <Foundation/Foundation.h>

/* The icon file a type names (NSIcon, else CFBundleTypeIconFile), nil when
 * it names none. */
NSString *MSIconFileOfType(NSDictionary *type);

/* The icon file of the application itself (NSIcon, else CFBundleIconFile). */
NSString *MSIconFileOfApplication(NSDictionary *info);

/* YES when a type names no icon of its own, or names the application's own
 * icon: either way a file of that type would not show the shape of a
 * document (the unknown-file icon, or the application icon).  Never for a
 * type in the role None: the application only accepts those files. */
BOOL MSTypeNeedsDocumentIcon(NSDictionary *type, NSDictionary *info);

/* The text written on the document: the extension in capitals. */
NSString *MSDocumentIconLabel(NSString *extension);

/* YES when a drawn icon of that date is at least as new as every source
 * (dates may be nil for a source that does not exist). */
BOOL MSDocumentIconIsCurrent(NSDate *icon, NSArray *sources);

/* An icon an application brings for a type is what that application's
 * authors drew for its files, so it wins over a drawn one: for every
 * extension some application gives its own icon, the entries whose icon was
 * drawn (keys of drawn, which maps each drawn icon's path to the type as the
 * application declared it) get the declared type back without any icon, so
 * NSWorkspace, which shows the first icon it finds, cannot pick theirs.
 * extensionsMap maps extensions to mutable dictionaries of applications. */
void MSPreferOwnDocumentIcons(NSDictionary *extensionsMap, NSDictionary *drawn);
