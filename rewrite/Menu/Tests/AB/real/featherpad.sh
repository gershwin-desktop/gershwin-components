#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# FeatherPad (Qt) shows its menus through the Qt toolkit module.
# QUIRKS: Q100 (one source), Q191 (Qt does not wait for a D-Bus menu),
# Q210 (the plugin for this Qt), Q003 (menus come a moment after the
# window).  Harness scene 05.
. "$(dirname "$0")/../lib.sh"
needs featherpad
record start
program featherpad
wait_window featherpad
main=$WINDOW
focus_until "$main" windowMenus 30
wait_title Options
record shown
expect "FeatherPad's menus" has_title Options
expect "the bar is for the window" bar_window_is "$main"
