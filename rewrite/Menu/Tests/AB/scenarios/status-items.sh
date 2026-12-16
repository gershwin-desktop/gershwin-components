#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The status items: with them on, the clock shows the time at the bar's
# right end, and after Menu restarts the items show in the same order.
# Menu is restarted with its status items (AB_EXTRAS=1) after the first
# record, so the records of the two Menus stay the same size (the old
# Menu has more items than the rewrite).
# S13: the bell, WLAN and build monitor items show; the bell's server
# answers a notification sent over D-Bus; the media item shows while a
# player (Tests/Clients/mpris-client) runs and leaves the bar when it quits.
# QUIRKS: Q373, Q384, Q387, Q392 (order kept by the saved places).
. "$(dirname "$0")/../lib.sh"

# shows_item NAME: an item whose identifier ends in .NAME is shown (the
# old extras and the status items share the last part of their names).
shows_item() {
  shown_items | grep -q "\\.$1\$"
}

hides_item() {
  ! shows_item "$1"
}

# shown_items: the names of the items shown, left to right, one a line.
shown_items() {
  "$inspect" snapshot 2> /dev/null | awk '
    /"extras"/ { inside = 1; next }
    inside && /^  \]/ { exit }
    inside && /"hidden"/ { hidden = ($0 ~ /: *1/) }
    inside && /"identifier"/ { id = $0; sub(/^[^:]*: *"/, "", id); sub(/".*/, "", id) }
    inside && /^    }/ { if (!hidden && id != "") print id; hidden = 0; id = "" }'
}

# clock_time: the title of the shown clock item.
clock_time() {
  "$inspect" snapshot 2> /dev/null | awk '
    /"extras"/ { inside = 1; next }
    inside && /^  \]/ { exit }
    inside && /"identifier"/ { clock = ($0 ~ /\.clock"/) }
    inside && /"title"/ { title = $0; sub(/^[^:]*: *"/, "", title); sub(/".*/, "", title) }
    inside && /^    }/ { if (clock) print title; clock = 0; title = "" }'
}

clock_shows_time() {
  clock_time | grep -q '^[0-2][0-9]:[0-5][0-9]$'
}

same_order() {
  [ -n "$order" ] && [ "$(shown_items)" = "$order" ]
}

record start
# On a new account the old Menu shows only the items that ask to be on by
# default, and it saved the empty list it was started with as the
# person's choice (SLICES.md S11 "Old Menu bugs"): the clock and the
# keyboard are chosen in its settings, as the Menu Bar Items pane would.
defaults write io.github.gershwin-desktop.Menu GSMenuExtraEnabled \
  '(io.github.gershwin-desktop.menuextra.clock, io.github.gershwin-desktop.menuextra.keyboard,
    io.github.gershwin-desktop.menuextra.notifications, io.github.gershwin-desktop.menuextra.wlan,
    io.github.gershwin-desktop.menuextra.buildmonitor, io.github.gershwin-desktop.menuextra.media)'
AB_EXTRAS=1
export AB_EXTRAS
restart_menu
wait_for 15 clock_shows_time
expect "the clock shows the time" clock_shows_time
order=$(shown_items)
note "items: $(echo $order)"
restart_menu
wait_for 15 clock_shows_time
expect "after a restart the clock is there again" clock_shows_time
expect "after a restart the items keep their order" same_order

# S13: the last four items.
expect "the notifications item shows" shows_item notifications
expect "the WLAN item shows" shows_item wlan
expect "the build monitor item shows" shows_item buildmonitor
notify_reply=$(gdbus call --session --dest org.freedesktop.Notifications \
  --object-path /org/freedesktop/Notifications --method org.freedesktop.Notifications.Notify \
  status-items 'uint32 0' '' 'Build finished' 'All twelve tests passed' \
  '@as []' '@a{sv} {}' 'int32 -1' 2> /dev/null)
note "Notify answered: $notify_reply"
expect "the bell's server answers Notify" test -n "$(echo "$notify_reply" | grep '^(uint32 ')"
expect "no player: no media item" hides_item media
mpris=$ab_clients/obj/mpris-client
if [ -x "$mpris" ]; then
  "$mpris" --identity 'Test Player' --status Playing --title 'A Track' > "$AB_RESULT/mpris.log" 2>&1 &
  mpris_pid=$!
  AB_PIDS="$AB_PIDS $mpris_pid"
  wait_for 15 shows_item media
  expect "a player: the media item shows" shows_item media
  record player
  stop_client "$mpris_pid"
  wait_for 15 hides_item media
  expect "the player quit: the media item leaves the bar" hides_item media
else
  note "skipped the media item: build mpris-client (gmake in Tests/Clients)"
fi
