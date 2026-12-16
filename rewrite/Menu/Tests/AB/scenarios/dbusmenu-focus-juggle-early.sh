#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The focus leaves 150 ms after the activation, while Menu still loads the
# menu: the program's menu shows after the juggling.
# QUIRKS: Q002, Q033, Q038; check-dbusmenu-client.sh, case focus-juggle 150.
. "$(dirname "$0")/../lib.sh"
record start
client dbusmenu-client --focus-juggle
activate_until "$CLIENT_PID" windowMenus
wait_for 15 grep -q '^juggle end' "$CLIENT_LOG"
wait_title View
wait_shows windowMenus
record shown
expect "menu shown after the juggling" is_shows windowMenus
expect "View menu" has_title View
