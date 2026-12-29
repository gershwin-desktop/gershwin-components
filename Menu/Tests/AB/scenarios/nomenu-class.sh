#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The class names the program, not the window title.
# QUIRKS: Q062, Q276, Q279; check-nomenu-client.sh case 2.
. "$(dirname "$0")/../lib.sh"
record start
client nomenu-client --class Foo-bar --title "Some - Page"
activate_until "$CLIENT_PID" addedMenu
record shown
expect "named after the class" has_title "Foo Bar"
expect "Quit item" has_title "Quit Foo Bar"
