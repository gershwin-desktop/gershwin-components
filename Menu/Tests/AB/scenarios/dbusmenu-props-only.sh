#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Only the X properties, no RegisterWindow: the menu is found when the
# window is activated.
# QUIRKS: Q152; check-dbusmenu-client.sh, case props-only.
. "$(dirname "$0")/../lib.sh"
record start
client dbusmenu-client --props-only
activate_until "$CLIENT_PID" windowMenus
wait_title View
record shown
expect "menu found from the X properties" has_title View
