#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# As late-export-600 with 3 s: Menu always asks first.  The user needs the
# full menu once the program has exported.
# QUIRKS: S02 (the menu stayed empty after a late export), Q155;
# check-dbusmenu-client.sh.
. "$(dirname "$0")/../lib.sh"
record start
client dbusmenu-client --late-export 3000
activate_until "$CLIENT_PID" windowMenus
wait_for 10 grep -q '^exported' "$CLIENT_LOG"
wait_title View 15
record shown
# The step time is rounded to the polling; the inspector's clock is not (R1).
menus_after_export
expect "full menu once the program has exported" has_title View
