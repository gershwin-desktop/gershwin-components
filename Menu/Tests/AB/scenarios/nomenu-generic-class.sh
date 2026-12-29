#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# A class that names no program (java): the executable names it.
# QUIRKS: Q279; check-nomenu-client.sh case 5.
. "$(dirname "$0")/../lib.sh"
record start
client nomenu-client --class java --no-desktop-entry
activate_until "$CLIENT_PID" addedMenu
record shown
expect "named after the executable" has_title "Nomenu Client"
