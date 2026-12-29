#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The program renames Save and disables Revert 5 s after its start; both
# changes reach the bar without a window switch.
# QUIRKS: Q108, Q127 (pushed changes); check-gs-client.sh case 6.  S45:
# the pushed menus keep the source they came from (the inspector named
# them Menu's own once).
. "$(dirname "$0")/../lib.sh"
record start
client gs-client -changeMenuAfter 5
activate_until "$CLIENT_PID" windowMenus
wait_title Save
record before
wait_title "Save As Changed" 20
record after
expect "renamed item shows" has_title "Save As Changed"
expect "disabled item shows" is_disabled Revert
# S45: the File menu, which the program changed, is still named as the
# program's (gnustep), not as Menu's own.
file_from_program() {
  "$inspect" sources 2> /dev/null | grep -qx "File	gnustep"
}
expect "the changed menus keep their source" file_from_program
