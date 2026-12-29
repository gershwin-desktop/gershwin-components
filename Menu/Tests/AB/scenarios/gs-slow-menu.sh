#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The program blocks its main loop for 2.5 s when Menu asks for the menu;
# the bar keeps answering and shows the menu afterwards.
# QUIRKS: Q113, Q119 (hung or slow client); check-gs-client.sh case 8.
. "$(dirname "$0")/../lib.sh"
record start
client gs-client -slowMenuMs 2500
sleep 1
expect "the bar answers while the program stalls" "$inspect" snapshot
activate_until "$CLIENT_PID" windowMenus 20
wait_title File
record shown
expect "menu shows in the end" is_shows windowMenus
