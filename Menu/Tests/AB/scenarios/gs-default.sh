#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# gs-client without a switch: the window's menus, About and Quit gathered in
# a menu named after the program, File and Edit.
# QUIRKS: Q045 (bar states), Q102, Q108 (native menus); check-gs-client.sh case 1.
. "$(dirname "$0")/../lib.sh"
record start
client gs-client
activate_until "$CLIENT_PID" windowMenus
wait_title Edit
record shown
expect "bar shows the window's menus" is_shows windowMenus
expect "File menu" has_title File
expect "Edit menu" has_title Edit
expect "About and Quit gathered in a menu named after the program" in_menu gs-client "Quit gs-client"
