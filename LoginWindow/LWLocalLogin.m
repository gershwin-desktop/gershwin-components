/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "LWLocalLogin.h"

#include <stdio.h>

int LWVirtualTerminalFromActiveName(NSString *text)
{
    NSString *name = [text stringByTrimmingCharactersInSet:
                      [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (![name hasPrefix:@"tty"] || [name length] == 3) {
        return 0;
    }
    NSString *digits = [name substringFromIndex:3];
    NSCharacterSet *nonDigits = [[NSCharacterSet decimalDigitCharacterSet] invertedSet];
    if ([digits rangeOfCharacterFromSet:nonDigits].location != NSNotFound) {
        return 0;
    }
    int vt = [digits intValue];
    // tty0 is "the current terminal", not a terminal of its own, and the
    // kernel has at most 63.
    if (vt < 1 || vt > 63) {
        return 0;
    }
    return vt;
}

int LWActiveVirtualTerminal(void)
{
#if defined(__linux__)
    NSString *text = [NSString stringWithContentsOfFile:@"/sys/class/tty/tty0/active"
                                               encoding:NSUTF8StringEncoding
                                                  error:NULL];
    if (text != nil) {
        return LWVirtualTerminalFromActiveName(text);
    }
#endif
    return 0;
}

int LWPAMDescribeLocalLogin(pam_handle_t *pamh, const char *display, int vt)
{
    int result = pam_set_item(pamh, PAM_TTY, display);
    if (result != PAM_SUCCESS) {
        return result;
    }
#ifdef PAM_XDISPLAY
    result = pam_set_item(pamh, PAM_XDISPLAY, display);
    if (result != PAM_SUCCESS) {
        return result;
    }
#endif
    // A remote host, even this machine's own name, makes pam_systemd
    // register a remote session, which never gets a seat.
    pam_set_item(pamh, PAM_RHOST, NULL);

    result = pam_putenv(pamh, "XDG_SESSION_TYPE=x11");
    if (result == PAM_SUCCESS) {
        result = pam_putenv(pamh, "XDG_SESSION_CLASS=user");
    }
    // logind accepts seat0 only together with the terminal the session is
    // shown on, so without a known terminal neither is given.
    if (result == PAM_SUCCESS && vt > 0) {
        char vtnr[32];
        snprintf(vtnr, sizeof(vtnr), "XDG_VTNR=%d", vt);
        result = pam_putenv(pamh, "XDG_SEAT=seat0");
        if (result == PAM_SUCCESS) {
            result = pam_putenv(pamh, vtnr);
        }
    }
    return result;
}
