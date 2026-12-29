#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# A private desktop session for the scenario suite: an X server (the dummy
# Xorg of xorg-dummy.conf, one 1920x1080 screen; the window manager does
# not take over on Xvfb), a D-Bus session bus, the window manager and one
# Menu with its inspector on.
#
#   sh session.sh start N     start the session on display :N (N >= 200)
#   sh session.sh env N       print the environment lines to source
#   sh session.sh menu N      (re)start only Menu in that session
#   sh session.sh stop N      stop everything this script started there
#
# MENU_BINARY chooses the Menu (default: the installed one).  Menu starts
# without status items (-GSMenuExtraEnabled '()', see start_menu);
# AB_EXTRAS=1 keeps them.  Everything
# runs with a private HOME and GNUstep defaults under $AB_ROOT/N (default
# /tmp/ab-session), with the fonts and font configuration of a Gershwin
# session, so no setting of a real account is read or written.  Only the
# processes whose pids this script recorded are stopped.

cmd=${1:-}
n=${2:-}
case "$n" in
  ''|*[!0-9]*) echo "usage: $0 start|env|menu|stop N (N >= 200)" >&2; exit 64 ;;
esac
if [ "$n" -lt 200 ]; then
  echo "session.sh: displays below :200 are left alone" >&2
  exit 64
fi

root=${AB_ROOT:-/tmp/ab-session}/$n
menu=${MENU_BINARY:-/System/Library/CoreServices/Applications/Menu.app/Menu}
wm=/System/Library/CoreServices/Applications/WindowManager.app/WindowManager

write_env() {
  cat > "$root/env.sh" <<EOF
. /System/Library/Makefiles/GNUstep.sh
export DISPLAY=:$n
export HOME=$root/home GNUSTEP_HOME=$root/home
export FONTCONFIG_FILE=/System/Library/Preferences/fonts.conf
export LANG=en_US.UTF-8
# GNUstep keeps the names programs register (their services, Distributed
# Objects names) per user below the temporary directory; a session of its
# own keeps them apart from the user's other sessions, where a second
# WindowManager would otherwise find the first one's name and never take
# over.
export TMP=$root/tmp TEMP=$root/tmp
EOF
  if [ -f "$root/dbus.env" ]; then
    cat "$root/dbus.env" >> "$root/env.sh"
  fi
}

# Waits until the process is gone (up to 5 s, then SIGKILL), so a session
# started right after this one stopped never finds the display still taken.
stop_pid() {
  f=$root/$1.pid
  if [ -f "$f" ]; then
    p=$(cat "$f")
    kill "$p" 2>/dev/null
    i=0
    while kill -0 "$p" 2>/dev/null && [ $i -lt 50 ]; do
      sleep 0.1
      i=$((i + 1))
    done
    kill -9 "$p" 2>/dev/null
    rm -f "$f"
  fi
}

# The daemons programs of the session start for themselves (gdnc, gpbs,
# gmds) outlive the X server; they carry the session's HOME, which no
# process outside the session has, except a shell that sourced env.sh and
# runs this script: this script and its ancestors are left alone.
ancestors() {
  p=$$
  while [ -n "$p" ] && [ "$p" -gt 1 ]; do
    echo "$p"
    p=$(awk '{ print $4 }' "/proc/$p/stat" 2> /dev/null)
  done
}
session_pids() {
  keep=" $(ancestors | tr '\n' ' ') "
  for d in /proc/[0-9]*; do
    case "$keep" in
      *" ${d#/proc/} "*) continue ;;
    esac
    if { tr '\0' '\n' < "$d/environ"; } 2> /dev/null | grep -qxF "HOME=$root/home"; then
      echo "${d#/proc/}"
    fi
  done
}
sweep_session() {
  left=$(session_pids)
  [ -n "$left" ] || return 0
  # shellcheck disable=SC2086
  kill $left 2> /dev/null
  sleep 1
  left=$(session_pids)
  if [ -n "$left" ]; then
    # shellcheck disable=SC2086
    kill -9 $left 2> /dev/null
  fi
}

start_menu() {
  stop_pid menu
  . "$root/env.sh"
  # No status items unless AB_EXTRAS=1: which items show and what they
  # say depends on the machine (battery, brightness and Bluetooth only
  # where there is hardware, the clock and the load change by themselves),
  # so without them a step's grab and the titles found in it are the same
  # on every machine, and no item's refresh adds to what Perf measures.
  # Menu reads a GSMenuExtraEnabled list in the argument domain as the
  # items of this run only (MBStatusItemShownInSession): an empty one hides
  # them all without changing the saved visibility or order.
  if [ "${AB_EXTRAS:-0}" = 1 ]; then
    "$menu" -MenuInspectorEnabled YES > "$root/menu.log" 2>&1 &
  else
    "$menu" -MenuInspectorEnabled YES -GSMenuExtraEnabled '()' > "$root/menu.log" 2>&1 &
  fi
  echo $! > "$root/menu.pid"
  # Wait for the inspector rather than a fixed time: it answers once the
  # bar is up.
  inspect=$(dirname "$0")/obj/menu-inspect
  i=0
  while [ $i -lt 100 ]; do
    if [ -x "$inspect" ] && "$inspect" snapshot > /dev/null 2>&1; then
      return 0
    fi
    sleep 0.1
    i=$((i + 1))
  done
  echo "session.sh: Menu did not answer within 10 s (see $root/menu.log)" >&2
  return 1
}

case "$cmd" in
  start)
    mkdir -p "$root/home" "$root/tmp"
    chmod 700 "$root/tmp"
    # Debian's /usr/bin/Xorg is a wrapper that wants a console.
    xorg=/usr/lib/xorg/Xorg
    [ -x "$xorg" ] || xorg=$(command -v Xorg)
    here=$(cd "$(dirname "$0")" && pwd)
    "$xorg" ":$n" -config "$here/xorg-dummy.conf" -noreset -nolisten tcp \
      -logfile "$root/Xorg.log" > "$root/x.log" 2>&1 &
    echo $! > "$root/x.pid"
    i=0
    while [ ! -e "/tmp/.X11-unix/X$n" ] && [ $i -lt 100 ]; do
      sleep 0.1
      i=$((i + 1))
    done
    dbus-daemon --session --fork --print-address=1 --print-pid=1 > "$root/dbus.out"
    printf 'export DBUS_SESSION_BUS_ADDRESS=%s\n' "$(sed -n 1p "$root/dbus.out")" > "$root/dbus.env"
    sed -n 2p "$root/dbus.out" > "$root/dbus.pid"
    write_env
    . "$root/env.sh"
    "$wm" > "$root/wm.log" 2>&1 &
    echo $! > "$root/wm.pid"
    # Menu decides what to show from what the window manager announces, so
    # it starts once the window manager has taken over.
    i=0
    while ! xprop -root _NET_SUPPORTING_WM_CHECK 2>/dev/null | grep -q window \
          && [ $i -lt 100 ]; do
      sleep 0.1
      i=$((i + 1))
    done
    start_menu
    ;;
  env)
    cat "$root/env.sh"
    ;;
  menu)
    start_menu
    ;;
  stop)
    stop_pid menu
    stop_pid wm
    stop_pid dbus
    stop_pid x
    sweep_session
    ;;
  *)
    echo "usage: $0 start|env|menu|stop N" >&2
    exit 64
    ;;
esac
