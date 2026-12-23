/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * GSTestUseEnglish - call it first in a test tool that checks strings a
 * component shows.
 *
 * Localized strings follow the languages of whoever runs the test (their
 * NSLanguages, or LANG when that is unset), so on a German desktop "Close"
 * comes back as "Schliessen" and a test passing in CI fails there.  The
 * languages set here are volatile and outrank every saved setting (the
 * argument domain does not: the defaults copy the languages into a higher
 * domain when they start), so the test reads the English tables wherever
 * it runs, and nothing is written to the user's defaults.
 *
 * Test makefiles reach this header with
 *   ADDITIONAL_INCLUDE_DIRS += -I<path to the repository>/Tests
 */

#ifndef GS_TEST_LANGUAGE_H
#define GS_TEST_LANGUAGE_H

#import <Foundation/Foundation.h>

static inline void GSTestUseEnglish(void)
{
  /* Its own pool, so it may run before the caller has one */
  @autoreleasepool
    {
      [NSUserDefaults setUserLanguages: [NSArray arrayWithObject: @"English"]];
    }
}

#endif
