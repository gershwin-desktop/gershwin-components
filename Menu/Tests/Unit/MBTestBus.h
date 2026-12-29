/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The shell command that starts a private session bus for a test and
   prints its address and pid on two lines.  Where minibus is installed it
   is the bus: it is the one Gershwin runs, and with libminibus installed
   as libdbus-1 the distribution's dbus-daemon no longer starts at all
   (it needs private functions of the real libdbus).  Elsewhere it is
   dbus-daemon.  MINIBUS names another minibus, one built in the tree. */
#define MB_TEST_BUS_COMMAND \
    "m=\"${MINIBUS:-/System/Library/Tools/minibus}\"; " \
    "if [ -x \"$m\" ]; then " \
    "d=$(mktemp -d \"${TMPDIR:-/tmp}/bus.XXXXXX\") && " \
    "exec \"$m\" --address=unix:path=\"$d/bus\" --fork --print-address=1 --print-pid=1; " \
    "else exec dbus-daemon --session --fork --print-address=1 --print-pid=1; fi"
