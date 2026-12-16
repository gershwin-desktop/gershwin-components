#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# A menu exported over D-Bus with the X properties and RegisterWindow at
# once.  Menu moves the program's Quit into the application menu.
# QUIRKS: Q137, Q138, Q140, Q149, Q285 (Quit moved); check-dbusmenu-client.sh case 1.
. "$(dirname "$0")/../lib.sh"
record start
client dbusmenu-client
activate_until "$CLIENT_PID" windowMenus
wait_title View
record shown
expect "application menu holds the program's Quit" in_menu "Dbusmenu Client" "Quit Dbusmenu Client"
expect "File menu" in_menu File New
expect "Edit menu" in_menu Edit Paste
expect "View menu" in_menu View "Zoom Out"
