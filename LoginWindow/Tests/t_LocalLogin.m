/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What LoginWindow tells PAM about a login: the display as the terminal, no
 * remote host, and on a known virtual terminal seat0 with that terminal, so
 * pam_systemd registers a local session that logind grants the machine's
 * devices to (the render node VA-API decodes on, the sound cards). */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "../LWLocalLogin.m"

#include <string.h>

static int quietConversation(int count, const struct pam_message **messages,
                             struct pam_response **responses, void *data)
{
    (void)count;
    (void)messages;
    (void)responses;
    (void)data;
    return PAM_CONV_ERR;
}

static BOOL itemIs(pam_handle_t *pamh, int item, const char *expected)
{
    const void *value = NULL;
    if (pam_get_item(pamh, item, &value) != PAM_SUCCESS) {
        return NO;
    }
    if (expected == NULL) {
        return value == NULL;
    }
    return value != NULL && strcmp((const char *)value, expected) == 0;
}

static BOOL envIs(pam_handle_t *pamh, const char *name, const char *expected)
{
    const char *value = pam_getenv(pamh, name);
    if (expected == NULL) {
        return value == NULL;
    }
    return value != NULL && strcmp(value, expected) == 0;
}

/* gnustep-2.0 makes short @"" literals tagged objects: one long literal
   keeps the constant string section the runtime links against. */
static NSString *const suiteName = @"local login on seat0";

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];

    NSLog(@"%@", suiteName);

    PASS(LWVirtualTerminalFromActiveName(@"tty7\n") == 7, "tty7 is terminal 7");
    PASS(LWVirtualTerminalFromActiveName(@"tty1") == 1, "tty1 is terminal 1");
    PASS(LWVirtualTerminalFromActiveName(@"tty63") == 63, "tty63 is the last terminal");
    PASS(LWVirtualTerminalFromActiveName(@"tty64") == 0, "there is no terminal 64");
    PASS(LWVirtualTerminalFromActiveName(@"tty0") == 0, "tty0 is no terminal of its own");
    PASS(LWVirtualTerminalFromActiveName(@"tty") == 0, "no number, no terminal");
    PASS(LWVirtualTerminalFromActiveName(@"ttyS0") == 0, "a serial line is no virtual terminal");
    PASS(LWVirtualTerminalFromActiveName(@"") == 0, "empty text, no terminal");
    PASS(LWVirtualTerminalFromActiveName(nil) == 0, "no text, no terminal");

    struct pam_conv conversation = { quietConversation, NULL };
    pam_handle_t *pamh = NULL;
    int started = pam_start("loginwindow-test", "nobody", &conversation, &pamh);
    PASS(started == PAM_SUCCESS && pamh != NULL, "a PAM handle to describe the login on");
    if (pamh != NULL) {
        // What LoginWindow used to set: the machine's own name as remote host
        // and a console terminal.
        pam_set_item(pamh, PAM_RHOST, "somehost");
        pam_set_item(pamh, PAM_TTY, "/dev/console");

        PASS(LWPAMDescribeLocalLogin(pamh, ":0", 7) == PAM_SUCCESS, "the login is described");
        PASS(itemIs(pamh, PAM_TTY, ":0"), "the terminal is the display");
#ifdef PAM_XDISPLAY
        PASS(itemIs(pamh, PAM_XDISPLAY, ":0"), "the X display is given");
#endif
        PASS(itemIs(pamh, PAM_RHOST, NULL), "no remote host");
        PASS(envIs(pamh, "XDG_SESSION_TYPE", "x11"), "an X11 session");
        PASS(envIs(pamh, "XDG_SESSION_CLASS", "user"), "a user session");
        PASS(envIs(pamh, "XDG_SEAT", "seat0"), "on seat0");
        PASS(envIs(pamh, "XDG_VTNR", "7"), "on terminal 7");
        pam_end(pamh, PAM_SUCCESS);
    }

    pamh = NULL;
    pam_start("loginwindow-test", "nobody", &conversation, &pamh);
    if (pamh != NULL) {
        PASS(LWPAMDescribeLocalLogin(pamh, ":0", 0) == PAM_SUCCESS,
             "a login on an unknown terminal is described");
        PASS(envIs(pamh, "XDG_SESSION_TYPE", "x11"), "still an X11 session");
        PASS(envIs(pamh, "XDG_SEAT", NULL) && envIs(pamh, "XDG_VTNR", NULL),
             "no seat without a terminal, which logind would refuse");
        pam_end(pamh, PAM_SUCCESS);
    }

    [arp release];
    return 0;
}
