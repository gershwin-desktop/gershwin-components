#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# A program launched from the Command-Space search: a desktop entry
# "Zqlaunch Stand-in" runs the command zqlaunch-standin, which starts
# nomenu-client.  gs-client is in front; Command-Space, "zqlaunch",
# Return: the stand-in starts, comes forward with the keyboard and the bar
# shows its added menu with Quit.  The old Menu reads no desktop
# entries, so the command is also on Menu's PATH: there the old Menu finds
# it as a Run result, the new one leaves the command out because the entry
# runs it (the launcher's log says which: the entry adds --from-entry).
# QUIRKS: Q325, Q326 (programs offered), Q306 (the launched program keeps
# the keyboard), Q332, Q393 (launching never blocks Menu).
. "$(dirname "$0")/../lib.sh"
record start

# The command goes into the first folder of Menu's PATH (the user tools
# folder of the account running the suite); it and a folder made for it
# are removed when the scenario ends.
menu_pid=$(cat "$AB_ROOT/$AB_N/menu.pid" 2> /dev/null)
menu_path=$({ tr '\0' '\n' < "/proc/$menu_pid/environ"; } 2> /dev/null | sed -n 's/^PATH=//p')
tools=${menu_path%%:*}
if [ -z "$tools" ]; then
  note "no PATH of Menu found"
  tools=$HOME/Library/Tools
fi
made=
if [ ! -d "$tools" ]; then
  mkdir -p "$tools" && made=$tools
fi
launcher=$tools/zqlaunch-standin
launched=$AB_RESULT/launched
search_cleanup() {
  ab_cleanup
  rm -f "$launcher"
  if [ -n "$made" ]; then
    rmdir "$made" 2> /dev/null
  fi
}
trap 'search_cleanup' EXIT
cat > "$launcher" << LAUNCHER
#!/bin/sh
echo "\$\$ \$*" >> "$launched"
exec "$ab_clients/obj/nomenu-client" --class Zqlaunch --title "Zqlaunch Stand-in"
LAUNCHER
chmod +x "$launcher"
entries=${XDG_DATA_HOME:-$HOME/.local/share}/applications
mkdir -p "$entries"
cat > "$entries/zqlaunch.desktop" << ENTRY
[Desktop Entry]
Type=Application
Name=Zqlaunch Stand-in
Exec=zqlaunch-standin --from-entry %U
StartupWMClass=Zqlaunch
ENTRY

client gs-client
activate_until "$CLIENT_PID" windowMenus
wait_title Edit
record shown
before=$(menu_windows)
xdotool key alt+space
wait_for 5 more_menu_windows "$before"
xdotool type --delay 60 zqlaunch
wait_for 5 more_menu_windows "$((before + 1))"
xdotool key Return
started() {
  [ -s "$launched" ]
}
wait_for 15 started
pid=$(sed -n '1s/ .*//p' "$launched" 2> /dev/null)
if [ -n "$pid" ]; then
  AB_PIDS="$AB_PIDS $pid"
fi
note "launched as: $(sed -n 1p "$launched" 2> /dev/null)"
wait_window Zqlaunch "" 15
standin=$WINDOW
standin_in_front() {
  [ -n "$standin" ] && shows_for addedMenu "$standin" && active_window_is "$standin"
}
wait_for 15 standin_in_front
# The tree only: the old Menu launches a command through the Workspace
# application and starts it when it is not running (this session has
# none), and the desktop it draws shows under the bar's shadow, so the
# old grab differs for a reason that is not the bar's.
record_tree launched
expect "Return started the stand-in" started
expect "the stand-in has the keyboard and the bar" standin_in_front
expect "the bar shows its menu with Quit" in_menu Zqlaunch "Quit Zqlaunch"
expect "the search closed" menu_windows_are "$before"
