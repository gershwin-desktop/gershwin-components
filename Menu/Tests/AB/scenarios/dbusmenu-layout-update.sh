#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Three seconds after its start the program renames Open and disables Copy
# and announces LayoutUpdated; the bar shows both without a window switch.
# QUIRKS: Q141, Q153, Q158; check-dbusmenu-client.sh, case layout-update-after.
. "$(dirname "$0")/../lib.sh"
record start
client dbusmenu-client --layout-update-after 3
activate_until "$CLIENT_PID" windowMenus
wait_title View
record before
wait_title "Open Changed" 20
record after
expect "changed label shown" has_title "Open Changed"
expect "disabled item shown disabled" is_disabled Copy
