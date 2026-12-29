#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The added menu's Quit takes Command-Q: Alt-Q with a program without
# menus in front closes its windows, as choosing Quit does.
# QUIRKS: Q062 (the added menu), Q243 (Command as Alt).
. "$(dirname "$0")/../lib.sh"
record start
client nomenu-client
activate_until "$CLIENT_PID" addedMenu
record shown
gone() {
  ! alive "$CLIENT_PID"
}
xdotool key alt+q
wait_for 10 gone
wait_shows systemMenuOnly 10
record after
expect "Alt-Q quit the program" gone
expect "the bar went back to the system menu" is_shows systemMenuOnly
