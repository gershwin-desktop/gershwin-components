#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# After the program with a desktop entry ended and the entry is gone, the
# next run of the class is named after the class again.
# QUIRKS: Q278; check-nomenu-client.sh cases 3 and 4.
. "$(dirname "$0")/../lib.sh"
record start
client nomenu-client --class Foo-bar --desktop-entry --desktop-name "Pretty Name"
activate_until "$CLIENT_PID" addedMenu
record with-entry
stop_client "$CLIENT_PID"
wait_shows systemMenuOnly
client nomenu-client --class Foo-bar --no-desktop-entry
activate_until "$CLIENT_PID" addedMenu
record without-entry
expect "named after the class again" has_title "Foo Bar"
