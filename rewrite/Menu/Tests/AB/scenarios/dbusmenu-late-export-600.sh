#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The program sets its properties and registers at once, but answers only
# after 600 ms.  The user needs the full menu once it has exported.  Whether
# Menu asks before the export is a race, so this scenario can differ between
# two runs of the same Menu (see README.md).
# QUIRKS: S02 (fixed in the old Menu meanwhile), Q155, Q149; check-dbusmenu-client.sh.
. "$(dirname "$0")/../lib.sh"
record start
client dbusmenu-client --late-export 600
wait_for 10 grep -q '^exported' "$CLIENT_LOG"
activate_until "$CLIENT_PID" windowMenus
wait_title View 10
record shown
# The step time is rounded to the polling; the inspector's clock is not (R1).
menus_after_export
expect "full menu once the program has exported" has_title View
