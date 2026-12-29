#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# A program without a Quit: Menu adds its own to the application menu.
# QUIRKS: Q266, Q269; check-dbusmenu-client.sh, case no-quit.
. "$(dirname "$0")/../lib.sh"
record start
client dbusmenu-client --no-quit
activate_until "$CLIENT_PID" windowMenus
wait_title View
record shown
expect "Menu adds Quit to the application menu" in_menu "Dbusmenu Client" "Quit Dbusmenu Client"
