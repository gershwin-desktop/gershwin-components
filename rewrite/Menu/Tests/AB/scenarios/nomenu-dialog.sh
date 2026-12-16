#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Focus on the program's transient dialog keeps the program's menu, and
# goes back with the focus.
# QUIRKS: Q018, Q026, Q038, Q060; check-nomenu-client.sh case 6.
. "$(dirname "$0")/../lib.sh"
record start
client nomenu-client --dialog
main=$CLIENT_WIN
dialog=0x$(client_line dialog)
focus_until "$dialog" addedMenu
record dialog
focus_until "$main" addedMenu
record main
expect "same menu as the main window" has_title "Quit Nomenu"
expect "bar follows back to the main window" bar_window_is "$main"
