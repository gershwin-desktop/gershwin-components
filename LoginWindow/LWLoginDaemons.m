/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import "LWLoginDaemons.h"
#include <string.h>

BOOL LWReleasesLoginDaemon(const char *name)
{
    return name != NULL && strcmp(name, "gpbs") == 0;
}

NSDictionary *LWLoginWindowDefaults(void)
{
    /* libs-gui's workspace notification center re-raises any failure to
       reach gdnc unless this is set. */
    return [NSDictionary dictionaryWithObject:[NSNumber numberWithBool:YES]
                                       forKey:@"GSLogWorkspaceTimeout"];
}
