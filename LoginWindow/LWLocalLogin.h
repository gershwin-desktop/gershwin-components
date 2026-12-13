/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#include <security/pam_appl.h>

/* What LoginWindow tells PAM about a login, so the session modules see a
 * person sitting at this machine's display. On Linux, pam_systemd turns that
 * into a local session on seat0, and logind then grants the person the
 * machine's devices (the graphics card's render node for video decoding,
 * sound cards) for as long as that session is the active one. A remote host
 * or a missing seat makes it a remote session that gets none of them. */

/* The terminal number in the text of /sys/class/tty/tty0/active ("tty7\n"
 * gives 7), or 0 when the text names no virtual terminal. */
int LWVirtualTerminalFromActiveName(NSString *text);

/* The virtual terminal the console shows now, which is the X server's while
 * LoginWindow is on screen; 0 where the system does not say (not Linux). */
int LWActiveVirtualTerminal(void);

/* Sets PAM_TTY (and PAM_XDISPLAY where PAM has it) to display, leaves
 * PAM_RHOST unset, and puts XDG_SESSION_TYPE and XDG_SESSION_CLASS into the
 * PAM environment; with a vt above 0 also XDG_SEAT and XDG_VTNR. Returns
 * PAM_SUCCESS or the first error. */
int LWPAMDescribeLocalLogin(pam_handle_t *pamh, const char *display, int vt);
