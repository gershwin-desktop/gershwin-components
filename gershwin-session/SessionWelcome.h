/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
/*
 * The first-run assistant: Setup Assistant greets an account that has no
 * password yet, the state of every new system and Live ISO, and offers to
 * give it one and to turn Remote Login off.  The session starts it once,
 * after the desktop is up, unless the account has seen it already; the
 * assistant itself decides whether there is anything to ask, and leaves
 * the marker either way, so later logins cost one stat().
 */
#ifndef GERSHWIN_SESSION_WELCOME_H
#define GERSHWIN_SESSION_WELCOME_H

#include <stddef.h>
#include <sys/types.h>

/* The marker Setup Assistant leaves in the home folder,
 * Library/Preferences/.SetupAssistantDone.  Returns 0, or -1 when it does
 * not fit into size. */
int GSSessionWelcomeMarker(const char *home, char *buf, size_t size);

typedef enum {
  GSSessionWelcomeNotWanted,  /* seen already, or no home folder */
  GSSessionWelcomeMissing,    /* not seen, but the program is not installed */
  GSSessionWelcomeStart       /* not seen, and installed */
} GSSessionWelcomeState;

/* Whether the session starts the program for this account.  A system
 * without Setup Assistant is no error: the session goes on without it. */
GSSessionWelcomeState GSSessionWelcomeCheck(const char *home, const char *program);

/* 1 when the program is installed and the account has no marker yet. */
int GSSessionWelcomeWanted(const char *home, const char *program);

/* Starts the program with -SAStartedAtLogin YES, detached: it is not
 * supervised (quitting it is final), and init reaps it.  Returns the pid
 * of the started program, or -1. */
pid_t GSSessionStartWelcome(const char *program);

#endif
