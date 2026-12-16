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
# QUIRKS: Q373, Q384, Q387, Q392 (order kept by the saved places).
. "$(dirname "$0")/../lib.sh"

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
  '(io.github.gershwin-desktop.menuextra.clock, io.github.gershwin-desktop.menuextra.keyboard)'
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
