#!/bin/sh
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# Installed by system-replace.sh in place of dbus-daemon. It runs minibus where
# that is safe and the original dbus-daemon otherwise, so a broken minibus can
# never leave a machine without a message bus:
#   - the original runs with the ORIGINAL libdbus (the installed one is
#     libminibus, which the original daemon cannot use)
#   - the original runs when minibus is missing, cannot start, or is disabled
#     (a file STATE/disabled, or the kernel command line word "nominibus")
#   - trial boots: until "system-replace.sh confirm" is run, the SECOND start of
#     the system bus rolls the library and this daemon back to the originals
#
# The @NAME@ words are filled in by the installer; the MINIBUS_* variables exist
# so the installer can test this script on a private bus.

ORIG=${MINIBUS_ORIG:-@ORIG@}
BIN=${MINIBUS_BIN:-@SWAPDIR@/minibus}
SWAPDIR=${MINIBUS_SWAPDIR:-@SWAPDIR@}
STATE=${MINIBUS_STATE:-@STATE@}
SELF=${MINIBUS_SELF:-@SELF@}
PIDFILE=${MINIBUS_PIDFILE:-@PIDFILE@}
CMDLINE=${MINIBUS_CMDLINE:-/proc/cmdline}
# The system bus runs as root: it starts services as the users their service files
# name, and the setuid dbus-daemon-launch-helper cannot be used instead because it
# links the libdbus that libminibus replaces. MINIBUS_USER=messagebus gives up
# starting services of other users.
SYSUSER=${MINIBUS_USER-}

note() {
  echo "minibus-swap: $*" >&2
  if command -v logger >/dev/null 2>&1; then logger -t minibus-swap "$*" 2>/dev/null; fi
}

original() {
  # a wrapper standing in as the original would call itself without end
  if [ -f "$ORIG" ] && grep -q 'minibus-swap:' "$ORIG" 2>/dev/null; then
    note "$ORIG is not the original dbus-daemon"
    exit 1
  fi
  if [ -x "$ORIG" ]; then
    LD_LIBRARY_PATH=$SWAPDIR/orig-lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
    export LD_LIBRARY_PATH
    exec "$ORIG" "$@"
  fi
  # the rollback moved the original daemon back onto this very path; the guard
  # stops a broken install from running this script in a loop
  if [ -n "$MINIBUS_SWAP_REENTER" ]; then
    note "no original dbus-daemon found"
    exit 1
  fi
  MINIBUS_SWAP_REENTER=1
  export MINIBUS_SWAP_REENTER
  exec "$SELF" "$@"
}

rollback() {
  note "rolling back to the original libdbus and dbus-daemon: $1"
  "$SWAPDIR/system-replace.sh" undo >/dev/null 2>&1 || note "the rollback failed, using the original daemon directly"
}

system=""
nofork=""
fork=""
nopid=""
session=""
addressed=""
for a in "$@"; do
  case $a in
    --session) session=1 ;;
    --address=*|--config-file=*) addressed=1 ;;
    --nopidfile) nopid=1 ;;
    --system) system=1 ;;
    --nofork) nofork=1 ;;
    --fork) fork=1 ;;
    --introspect|--help|-h|--version) original "$@" ;;
  esac
done

# Linux: the kernel command line; the BSDs: a loader variable (set nominibus=1 in the loader)
if { [ -r "$CMDLINE" ] && grep -qw nominibus "$CMDLINE"; } ||
   { command -v kenv >/dev/null 2>&1 && kenv -q nominibus >/dev/null 2>&1; }; then
  rollback "nominibus at boot"
  original "$@"
fi
[ -e "$STATE/disabled" ] && original "$@"

if [ -n "$system" ] && [ -e "$STATE/trial" ]; then
  n=$(cat "$STATE/count" 2>/dev/null)
  n=$((${n:-0} + 1))
  echo "$n" > "$STATE/count"
  sync
  if [ "$n" -ge 2 ]; then
    rollback "the trial was not confirmed (system-replace.sh confirm)"
    original "$@"
  fi
fi

if [ ! -x "$BIN" ] || ! "$BIN" --version >/dev/null 2>&1; then
  note "minibus cannot run, using the original dbus-daemon"
  original "$@"
fi

if [ -n "$system" ]; then
  extra=""
  [ -n "$nofork" ] || extra="--fork"
  [ -n "$nopid" ] || extra="$extra --pid-file=$PIDFILE"
  if [ -n "$SYSUSER" ] && id -u "$SYSUSER" >/dev/null 2>&1; then
    extra="$extra --user=$SYSUSER"
  fi
  # $extra holds only words without spaces
  # shellcheck disable=SC2086
  if [ -n "$nofork" ]; then
    # run under a supervisor such as launchd: stay in the foreground, pass its
    # signals on, and fall back when minibus dies right at the start
    started=$(date +%s)
    "$BIN" "$@" $extra &
    child=$!
    trap 'kill -TERM "$child" 2>/dev/null' TERM INT HUP
    wait "$child"
    rc=$?
    while kill -0 "$child" 2>/dev/null; do wait "$child"; rc=$?; done
    trap - TERM INT HUP
    if [ $rc -ne 0 ] && [ $(($(date +%s) - started)) -le 3 ]; then
      note "minibus did not start the system bus (exit $rc), using the original dbus-daemon"
      original "$@"
    fi
    exit $rc
  fi
  "$BIN" "$@" $extra
  rc=$?
  if [ $rc -ne 0 ]; then
    note "minibus did not start the system bus (exit $rc), using the original dbus-daemon"
    rm -f "$PIDFILE"
    original "$@"
  fi
  exit 0
fi

# The session.conf of dbus-daemon listens on a fresh socket in /tmp, so every
# dbus-daemon --session (dbus-run-session) gets a bus of its own; minibus alone
# would take the user's bus at $XDG_RUNTIME_DIR/bus and fail while that runs.
if [ -n "$session" ] && [ -z "$addressed" ]; then
  set -- "$@" --address=unix:tmpdir=/tmp
fi

if [ -n "$fork" ]; then
  # dbus-launch style: the parent returns once the bus is up, so a failure is visible
  "$BIN" "$@" && exit 0
  note "minibus did not start (a fork start), using the original dbus-daemon"
  original "$@"
fi

exec "$BIN" "$@"
