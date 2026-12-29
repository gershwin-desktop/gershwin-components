#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# A plain X window with no menu: Menu adds a menu named after WM_CLASS with
# Quit.
# QUIRKS: Q062, Q266, Q276, Q279; check-nomenu-client.sh case 1.
. "$(dirname "$0")/../lib.sh"
record start
client nomenu-client
activate_until "$CLIENT_PID" addedMenu
record shown
expect "named after WM_CLASS" has_title Nomenu
expect "Quit item" has_title "Quit Nomenu"
