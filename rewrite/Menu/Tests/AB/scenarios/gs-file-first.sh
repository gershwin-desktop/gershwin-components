#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# A GNUstep program whose first menu is File and holds its Quit (the GIMP
# layout): as for other programs, Quit moves into an application menu named
# after the program (fixed in the old Menu, S05; it put an empty disabled menu
# there and left Quit in File).
# QUIRKS: S05, Q285 (the move for other programs); check-gs-client.sh case 4.
. "$(dirname "$0")/../lib.sh"
record start
client gs-client -fileFirst YES
activate_until "$CLIENT_PID" windowMenus
wait_title File
record shown
not_in_file() {
  ! in_menu File "Quit gs-client"
}
expect "Quit is in the application menu" in_menu gs-client "Quit gs-client"
expect "Quit left File" not_in_file
