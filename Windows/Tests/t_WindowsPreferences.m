/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The snap setting of the Windows pane as the window manager reads it.
   Headless; the user's defaults are not touched. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WindowsPreferences.h"

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];

    START_SET("snap setting")
    {
        PASS_EQUAL(WindowsPreferencesSnapKey, @"URSWindowSnapEnabled", "key the window manager reads");
        PASS_EQUAL(WindowsPreferencesSnapChangedNotification,
                   @"io.github.gershwin-desktop.WindowManager.SnapChanged",
                   "notification the window manager listens for");
        PASS_EQUAL(WindowsPreferencesDomain, @"WindowManager", "domain the window manager reads");
        PASS([WindowsPreferences snapEnabledInSettings:nil], "snap is on without any settings");
        PASS([WindowsPreferences snapEnabledInSettings:@{}], "snap is on when the key is absent");
        PASS(![WindowsPreferences snapEnabledInSettings:@{@"URSWindowSnapEnabled": @NO}], "NO turns snap off");
        PASS([WindowsPreferences snapEnabledInSettings:@{@"URSWindowSnapEnabled": @YES}], "YES keeps snap on");
        PASS(![WindowsPreferences snapEnabledInSettings:@{@"URSWindowSnapEnabled": @"NO"}], "a string NO turns snap off");

        NSDictionary *off = [WindowsPreferences settings:@{@"URSWobblyWindows": @YES} withSnapEnabled:NO];
        PASS(![WindowsPreferences snapEnabledInSettings:off], "switching off is read back");
        PASS_EQUAL([off objectForKey:@"URSWobblyWindows"], @YES, "other settings of the window manager stay");
        NSDictionary *on = [WindowsPreferences settings:off withSnapEnabled:YES];
        PASS([WindowsPreferences snapEnabledInSettings:on], "switching on is read back");
        PASS_EQUAL([NSNumber numberWithInt:(int)[off count]], [NSNumber numberWithInt:2], "the input is not changed");
    }
    END_SET("snap setting")

    [arp release];
    return 0;
}
