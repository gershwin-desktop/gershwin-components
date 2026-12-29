#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The Name= of the program's desktop entry wins over the class.
# QUIRKS: Q278 (naming like the Dock); check-nomenu-client.sh case 3.
. "$(dirname "$0")/../lib.sh"
record start
client nomenu-client --class Foo-bar --desktop-entry --desktop-name "Pretty Name"
activate_until "$CLIENT_PID" addedMenu
record shown
expect "named from the entry" has_title "Pretty Name"
expect "Quit item" has_title "Quit Pretty Name"
