/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Switches the languages strings are looked up in, as NSLanguages on the
 * command line would, for a test that checks an item in English first and
 * then in another language.  The bundle given reads its strings again:
 * NSBundle keeps a table once read, whatever the languages are later. */

#ifndef MB_TEST_LANGUAGE_H
#define MB_TEST_LANGUAGE_H

#import <Foundation/Foundation.h>

static void MBTestUseLanguage(NSString *language, NSBundle *bundle)
{
    [NSUserDefaults setUserLanguages:[NSArray arrayWithObject:language]];
    [[bundle valueForKey:@"_localizations"] removeAllObjects];
}

#endif
