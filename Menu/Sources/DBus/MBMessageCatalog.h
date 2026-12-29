/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* GNU message catalogs (.mo files), read without libintl: some systems,
 * NextBSD among them, have none, and Menu needs only a few entries of
 * GTK's catalogs (Q236).  Pure: no locale, no environment of its own. */

/* The translations in a catalog whose message id begins with prefix,
   keyed by the id without the prefix; for a plural entry the singular
   form.  nil when data is no catalog or is damaged. */
NSDictionary *MBMessageCatalogEntries(NSData *data, NSString *prefix);

/* The language names gettext tries for environment, best first: the list
   of LANGUAGE (which counts only when a locale is set), then the locale of
   LC_ALL, LC_MESSAGES or LANG, each also without its codeset, territory
   and modifier ("de_DE.UTF-8" gives "de_DE.UTF-8", "de_DE", "de").  Empty
   for the C locale. */
NSArray *MBMessageCatalogLanguages(NSDictionary *environment);

/* The path of domain's catalog for language below directory, as gettext
   lays them out: directory/language/LC_MESSAGES/domain.mo. */
NSString *MBMessageCatalogPath(NSString *directory, NSString *language, NSString *domain);
