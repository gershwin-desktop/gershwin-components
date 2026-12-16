#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Unmapped and override-redirect helper windows change nothing; the bar
# stays for the main window.
# QUIRKS: Q055, Q058, Q067; check-nomenu-client.sh case 7.
. "$(dirname "$0")/../lib.sh"
record start
client nomenu-client --helper-windows 3
activate_until "$CLIENT_PID" addedMenu
sleep 1
record shown
expect "bar for the main window" bar_window_is "$CLIENT_WIN"
expect "named after WM_CLASS" has_title Nomenu
