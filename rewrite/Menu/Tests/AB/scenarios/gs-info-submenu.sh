#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The Info submenu of a GNUstep program is flattened: "About gs-client",
# a separator and "Preferences..." in the program's menu.
# QUIRKS: Q121; check-gs-client.sh case 2.
. "$(dirname "$0")/../lib.sh"
record start
client gs-client -infoSubmenu YES
activate_until "$CLIENT_PID" windowMenus
wait_title "About gs-client"
record shown
expect "About names the program" has_title "About gs-client"
expect "Preferences kept" has_title "Preferences..."
expect "no Info submenu left" sh -c '! "$1" outline | grep -qx "Info"' sh "$inspect"
expect "Quit item" has_title "Quit gs-client"
