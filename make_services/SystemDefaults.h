/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The applications the system opens a file type with until the user
 * chooses another one.
 *
 * NSWorkspace picks the application for a double-clicked file from the
 * user's choices in ~/Library/Services/.GNUstepExtPrefs and, without one,
 * from the applications that list the extension, taking the first Editor
 * it meets over any Viewer. Wrapped applications and AppImages register
 * their .desktop MimeType= types without a role, which counts as Editor,
 * so a browser or graphics program listing PDF, a picture or a sound type
 * would win over the system's own Preview or Player, which register as
 * Viewers. make_services writes the system's own applications into the
 * user's choices for the types they register, marked as its own, so that
 * a choice the user makes always stays and a default goes away again with
 * its application.
 */

#import <Foundation/Foundation.h>

/* Key in an extension's entry naming the application make_services put
 * there as the system default; an entry without it is the user's. */
extern NSString *const MSSystemDefaultKey;

/* Bundle identifiers of the system's own applications start with this. */
extern NSString *const MSSystemApplicationPrefix;

/* Extension (lowercase) to application name ("Preview.app"), given
 * make_services' extensions map (extension to the applications that list
 * it) and the names of the system's own applications installed. Each
 * system application opens the types it registers, minus exclusions in
 * SystemDefaults.m and types it lists in the role None; where several list
 * a type, the precedence there decides. */
NSDictionary *MSSystemDefaultApplications(NSDictionary *extensionsMap,
                                          NSSet *systemApps);

/* Returns the extension preferences with the system defaults applied, or
 * nil when nothing changes. For each extension in defaults whose
 * application is in installedApps, an entry with no user choice (no Editor,
 * and no Viewer except one make_services set) gets the application as its
 * Viewer. Entries make_services set earlier lose that Viewer again when
 * their extension left the table or the application is not installed. */
NSDictionary *MSApplySystemDefaults(NSDictionary *prefs,
                                    NSDictionary *defaults,
                                    NSSet *installedApps);
