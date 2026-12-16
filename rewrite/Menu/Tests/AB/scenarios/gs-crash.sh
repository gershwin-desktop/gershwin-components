#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The program ends abruptly 3 s after its start.  The user needs the bar
# back at the system menu within 2 s (fixed in the old Menu, S04; it kept the
# dead program's menus for about 13 s).
# QUIRKS: S04, Q042, Q110 (crashed programs); check-gs-client.sh case 9.
. "$(dirname "$0")/../lib.sh"
record start
client gs-client -crashAfterMs 3000
activate_until "$CLIENT_PID" windowMenus
wait_title File
record before
dead() {
  ! alive "$CLIENT_PID"
}
wait_for 10 dead
mark=$("$inspect" now)
wait_shows systemMenuOnly 30
crash_ms=$(ms_since "$mark")
note "bar back to the system menu $crash_ms ms after the program ended"
record after
within_two_seconds() {
  [ "$crash_ms" -lt 2000 ]
}
expect "the bar is back at the system menu" is_shows systemMenuOnly
expect "the dead program's menus go within 2 s" within_two_seconds
