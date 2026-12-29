#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Submenus come empty until AboutToShow, as Electron does it; Menu asks for
# items 1, 2 and 3 itself while loading.
# QUIRKS: Q156, Q168; check-dbusmenu-client.sh, case children-on-about-to-show.
. "$(dirname "$0")/../lib.sh"
record start
client dbusmenu-client --children-on-about-to-show
activate_until "$CLIENT_PID" windowMenus
wait_title View
record shown
asked() {
  grep -q '^about-to-show 1' "$CLIENT_LOG" && grep -q '^about-to-show 2' "$CLIENT_LOG" \
    && grep -q '^about-to-show 3' "$CLIENT_LOG"
}
expect "submenus filled" in_menu Edit Copy
expect "AboutToShow sent for items 1, 2 and 3" asked
