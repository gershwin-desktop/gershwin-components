/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * GSTestUsePlainTheme - call it in a GUI test tool before
 * [NSApplication sharedApplication].
 *
 * The desktop theme loads GershwinBehaviors.bundle, which connects to the
 * session's menu server (one name per user, whichever display it runs on)
 * while NSApplication starts.  A test on a private Xvfb then waits for a
 * Menu.app it does not own; while that Menu.app has a menu open it does not
 * answer, and the test hangs in -[NSConnection rootProxy].  The plain
 * theme with no user bundles talks to nobody, so tests run the same
 * whatever the session is doing.
 *
 * Test makefiles reach this header with
 *   ADDITIONAL_INCLUDE_DIRS += -I<path to the repository>/Tests
 */

#ifndef GS_TEST_PLAIN_THEME_H
#define GS_TEST_PLAIN_THEME_H

#import <Foundation/Foundation.h>

static inline void GSTestUsePlainTheme(void)
{
  /* Its own pool, so it may run before the caller has one */
  @autoreleasepool
    {
      NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
      NSMutableDictionary *arguments =
        [NSMutableDictionary dictionaryWithDictionary:
          [defaults volatileDomainForName: NSArgumentDomain]];

      [arguments setObject: @"GNUstep" forKey: @"GSTheme"];
      [arguments setObject: [NSArray array] forKey: @"GSAppKitUserBundles"];
      [defaults removeVolatileDomainForName: NSArgumentDomain];
      [defaults setVolatileDomain: arguments forName: NSArgumentDomain];
    }
}

#endif
