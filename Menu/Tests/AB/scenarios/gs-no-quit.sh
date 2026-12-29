#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# A GNUstep program without a Quit item gets none: its menus are its own, on
# purpose (not a bug).
# QUIRKS: S05, Q274; check-gs-client.sh case 3.
. "$(dirname "$0")/../lib.sh"
record start
client gs-client -noQuit YES
activate_until "$CLIENT_PID" windowMenus
wait_title File
record shown
no_quit() {
  ! has_title "Quit gs-client"
}
expect "Menu adds no Quit to a GNUstep program that has none" no_quit
