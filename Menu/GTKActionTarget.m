/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "GTKActionTarget.h"

/* gedit before GTK published its window path on the window. */
static NSString *const kGeditMenuPrefix = @"/org/gnome/gedit/menus/";

void GTKActionTargetResolve(NSString *action,
                            NSString *menuPath,
                            NSString *applicationPath,
                            NSString *windowPath,
                            NSString **nameOut,
                            NSString **pathOut)
{
    NSString *name = action;
    NSString *path = menuPath;
    BOOL gedit = [menuPath hasPrefix:kGeditMenuPrefix];

    if ([action hasPrefix:@"unity."]) {
        /* appmenu-gtk-module exports these on the menu path itself. */
        name = [action substringFromIndex:6];
    } else if ([action hasPrefix:@"app."]) {
        name = [action substringFromIndex:4];
        if ([applicationPath length] > 0) {
            path = applicationPath;
        } else if (gedit) {
            path = @"/org/gnome/gedit";
        }
    } else if ([action hasPrefix:@"win."]) {
        name = [action substringFromIndex:4];
        if ([windowPath length] > 0) {
            path = windowPath;
        } else if (gedit) {
            path = @"/org/gnome/gedit/window/1";
        } else if ([menuPath hasPrefix:@"/com/canonical/menu/"]) {
            path = @"/org/appmenu/gtk/window/0";
        }
    } else if ([applicationPath length] > 0) {
        path = applicationPath;
    } else if (gedit) {
        path = @"/org/gnome/gedit/window/1";
    }

    if (nameOut != NULL) {
        *nameOut = name;
    }
    if (pathOut != NULL) {
        *pathOut = path;
    }
}
