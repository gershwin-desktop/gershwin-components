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
# S12: CPU, RAM, sound and keyboard show their values; each item shown
# opens its menu: a click on the clock at the bar's right end, then Left
# from item to item, as the keyboard moves between the titles' menus; the
# keyboard item's menu switches the layout with Down and Return.
# Battery, Brightness and Bluetooth show only where the computer has them.
# S14: the Menu pane's choice reaches the bar (Q377).
# QUIRKS: Q373, Q377, Q384, Q387, Q392 (order kept by the saved places).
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
    io.github.gershwin-desktop.menuextra.buildmonitor, io.github.gershwin-desktop.menuextra.media,
    io.github.gershwin-desktop.menuextra.cpu, io.github.gershwin-desktop.menuextra.ram,
    io.github.gershwin-desktop.menuextra.sound, io.github.gershwin-desktop.menuextra.battery,
    io.github.gershwin-desktop.menuextra.brightness, io.github.gershwin-desktop.menuextra.bluetooth)'
# The keyboard item shows with two layouts to switch between.
defaults write KeyboardPreferences menuLayouts '({layout = us;}, {layout = de;})'
defaults write KeyboardPreferences layout us
setxkbmap us 2> /dev/null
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

# S14: the Menu pane unticks the CPU item and ticks it again (its write
# and notification, Tests/Clients/pane-client): the bar follows within a
# second.  Command-drag is not compared: the old Menu has none.
pane=$ab_clients/obj/pane-client
if [ -x "$pane" ]; then
  # The items chosen at the start.
  ticked=""
  for kind in clock keyboard notifications wlan buildmonitor media cpu ram sound battery \
              brightness bluetooth; do
    ticked="$ticked io.github.gershwin-desktop.menuextra.$kind"
  done
  # shellcheck disable=SC2086
  "$pane" $(echo "$ticked" | sed 's/ [^ ]*\.cpu / /')
  wait_for 1 hides_item cpu
  expect "the pane unticks the CPU item: it leaves the bar" hides_item cpu
  # shellcheck disable=SC2086
  "$pane" $ticked
  wait_for 1 shows_item cpu
  expect "the pane ticks it again: it is back" shows_item cpu
else
  note "skipped the pane: build pane-client (gmake in Tests/Clients)"
fi

# S12: the values of CPU, RAM, sound and keyboard, and every item's menu.
# item_title KIND: the title of the shown item whose identifier ends in
# KIND (the old Menu's menuextra.KIND, the status item's statusitem.KIND).
item_title() {
  "$inspect" snapshot 2> /dev/null | awk -v kind="$1" '
    /"extras"/ { inside = 1; next }
    inside && /^  \]/ { exit }
    inside && /"identifier"/ { found = ($0 ~ "\\." kind "\"") }
    inside && /"title"/ { title = $0; sub(/^[^:]*: *"/, "", title); sub(/".*/, "", title) }
    inside && /^    }/ { if (found) print title; found = 0; title = "" }'
}
percent_shown() {
  item_title "$1" | grep -q '^[0-9][0-9]*%$'
}
keyboard_shows() {
  [ "$(item_title keyboard)" = "$1" ]
}

for kind in cpu ram sound keyboard battery brightness bluetooth; do
  if shows_item "$kind"; then
    note "$kind: shown, title '$(item_title "$kind")'"
  else
    note "$kind: not shown"
  fi
done
expect "the CPU item shows the load" percent_shown cpu
expect "the RAM item shows the share in use" percent_shown ram
expect "the sound item is shown" shows_item sound
expect "the keyboard item shows the layout" keyboard_shows US

# The clock is the rightmost item; the old Menu's inspector does not answer
# while a menu is open, so only the windows on screen are counted there.
# The notification sent above stays on screen until it is closed, and a
# click on the bar takes it away, which would hide the menu that opens.
notify_id=$(echo "$notify_reply" | sed -n 's/^(uint32 \([0-9]*\),)$/\1/p')
if [ -n "$notify_id" ]; then
  gdbus call --session --dest org.freedesktop.Notifications \
    --object-path /org/freedesktop/Notifications \
    --method org.freedesktop.Notifications.CloseNotification "$notify_id" > /dev/null 2>&1
fi
wait_for 5 menu_windows_are 1
frame=$("$inspect" snapshot 2> /dev/null | awk '/"barFrame"/ { on = 1; next } on && /[0-9]/ { n++; gsub(/[ ,]/, ""); if (n == 3) { print; exit } }')
where=$(xdotool getmouselocation --shell 2> /dev/null)
px=$(echo "$where" | sed -n 's/^X=//p')
py=$(echo "$where" | sed -n 's/^Y=//p')
count=$(shown_items | grep -c .)
before=$(menu_windows)
xdotool mousemove $((${frame:-1920} - 30)) 11 click 1
if wait_for 5 more_menu_windows "$before"; then
  echo opened > "$AB_RESULT/clock.opened"
fi
# Left from each item to the next: every one keeps a menu open.
i=1
while [ "$i" -lt "$count" ]; do
  xdotool key Left
  sleep 0.5
  if ! more_menu_windows "$before"; then
    break
  fi
  i=$((i + 1))
done
echo "$i" > "$AB_RESULT/items.opened"
note "menus opened with the keyboard: $i of $count"
xdotool key Escape
wait_for 3 menu_windows_are "$before"
all_opened() {
  [ "$(cat "$AB_RESULT/items.opened")" = "$count" ]
}
expect "a click on the clock opens its menu" menu_opened clock
expect "Left opens each item's menu in turn" all_opened
expect "Escape closes the item's menu" menu_windows_are "$before"

# The keyboard item stands left of the clock: Left, then the second layout.
xdotool mousemove $((${frame:-1920} - 30)) 11 click 1
wait_for 5 more_menu_windows "$before"
xdotool key Left
sleep 0.5
xdotool key Down
sleep 0.3
xdotool key Down
sleep 0.3
xdotool key Return
wait_for 3 menu_windows_are "$before"
xdotool mousemove "$px" "$py"
wait_for 5 keyboard_shows DE
expect "the keyboard item's menu switches the layout" keyboard_shows DE
