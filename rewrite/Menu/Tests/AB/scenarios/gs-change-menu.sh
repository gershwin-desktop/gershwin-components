#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The program renames Save and disables Revert 5 s after its start; both
# changes reach the bar without a window switch.
# QUIRKS: Q108, Q127 (pushed changes); check-gs-client.sh case 6.  S45:
# the old Menu's inspector loses the source of pushed menus, so the trees
# of "after" are compared without their source labels.
. "$(dirname "$0")/../lib.sh"
label_bug S45 after
record start
client gs-client -changeMenuAfter 5
activate_until "$CLIENT_PID" windowMenus
wait_title Save
record before
wait_title "Save As Changed" 20
record after
expect "renamed item shows" has_title "Save As Changed"
expect "disabled item shows" is_disabled Revert
