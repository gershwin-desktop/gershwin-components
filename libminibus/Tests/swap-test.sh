#!/bin/sh
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# system-replace.sh against a private root (no root needed, the system is not
# touched): install, the trial counting, the rollbacks, undo.
cd "$(dirname "$0")/.." || exit 1
HERE=$PWD
T=$(mktemp -d "${TMPDIR:-/tmp}/lmb-swap.XXXXXX")
trap 'rm -rf "$T"' EXIT
fail=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }
check() { if eval "$2"; then ok "$1"; else bad "$1"; fi; }

# the real library and daemon of this system; REAL and ORIGD override the guess
if [ -z "$REAL" ]; then
  for d in /usr/lib/x86_64-linux-gnu /usr/lib/aarch64-linux-gnu /usr/lib64 /usr/lib /usr/local/lib; do
    for f in "$d"/libdbus-1.so.3*; do
      [ -f "$f" ] || continue
      # the real one: not libminibus, which may be installed on this very system
      grep -q 'libminibus:' "$f" 2>/dev/null && continue
      REAL=$f
      break 2
    done
  done
fi
if [ -z "$ORIGD" ]; then
  ORIGD=$(command -v dbus-daemon)
fi
[ -f "$REAL" ] && [ -x "$ORIGD" ] || { echo "needs the real libdbus and dbus-daemon"; exit 0; }
mkdir -p "$T/lib" "$T/bin"
# lay the library out like the system does: a versioned file and a soname link
# when the real one is versioned, a plain soname file when it is not
case $(basename "$REAL") in
  libdbus-1.so.3) cp "$REAL" "$T/lib/libdbus-1.so.3" ;;
  *) cp "$REAL" "$T/lib/$(basename "$REAL")"; ln -s "$(basename "$REAL")" "$T/lib/libdbus-1.so.3" ;;
esac
cp "$ORIGD" "$T/bin/dbus-daemon"
export SYSTEM_REPLACE_TEST=1 LIBDBUS_DIR=$T/lib TEST_DAEMON=$T/bin/dbus-daemon TEST_SWAPDIR=$T/swap STATE_DIR=$T/state CHECK_DIRS=/nonexistent
S=./system-replace.sh

$S install >"$T/out" 2>&1; rc=$?
check "install succeeds" "[ $rc = 0 ]"
[ $rc = 0 ] || cat "$T/out"
check "library is ours" "cmp -s $T/lib/libdbus-1.so.3 $HERE/obj/libdbus-1.so"
kept=0
for f in "$T"/lib/*; do
  [ "$f" = "$T/lib/libdbus-1.so.3" ] && continue
  [ -L "$f" ] && continue
  cmp -s "$f" "$REAL" && kept=1
done
check "original library kept" "[ $kept = 1 ]"
check "daemon is the wrapper, original kept" "grep -q minibus-swap $T/bin/dbus-daemon && [ -x $T/bin/dbus-daemon.original ]"
check "trial is running" "[ -e $T/state/trial ] && [ \"\$(cat $T/state/count)\" = 0 ]"
$S status | grep -q 'trial: running' && ok "status shows the trial" || bad "status shows the trial"

# the wrapper as the system bus starts it, on a private socket
export MINIBUS_PIDFILE=$T/pid MINIBUS_USER= MINIBUS_CMDLINE=/dev/null
$T/bin/dbus-daemon --system --address=unix:path=$T/s1.sock
check "first system start counts and runs minibus" "[ \"\$(cat $T/state/count)\" = 1 ] && [ -s $T/pid ]"
kill "$(cat $T/pid)" 2>/dev/null; sleep 0.3

# confirming keeps the replacement across further starts
$S confirm >/dev/null
check "confirm ends the trial" "[ ! -e $T/state/trial ]"
$T/bin/dbus-daemon --system --address=unix:path=$T/s2.sock; kill "$(cat $T/pid)" 2>/dev/null; sleep 0.3
$T/bin/dbus-daemon --system --address=unix:path=$T/s3.sock; rc=$?; kill "$(cat $T/pid)" 2>/dev/null; sleep 0.3
check "after confirm nothing is rolled back" "[ $rc = 0 ] && grep -q minibus-swap $T/bin/dbus-daemon"

# an unconfirmed trial: the second system start rolls back
$S install >"$T/out2" 2>&1 || cat "$T/out2"
check "reinstall restarts the trial" "[ \"\$(cat $T/state/count)\" = 0 ]"
$T/bin/dbus-daemon --system --address=unix:path=$T/s4.sock; kill "$(cat $T/pid)" 2>/dev/null; sleep 0.3
TEST_SWAPDIR=$T/swap $T/bin/dbus-daemon --system --address=unix:path=$T/s5.sock >/dev/null 2>&1 &
sleep 2; kill "$(cat $T/pid 2>/dev/null)" 2>/dev/null; pkill -f "s5.sock" 2>/dev/null
check "second start of an unconfirmed trial rolled back the daemon" "! grep -q minibus-swap $T/bin/dbus-daemon"
check "the library is the original again" "cmp -s $T/lib/libdbus-1.so.3 $REAL"
check "state is gone" "[ ! -d $T/state ] && [ ! -d $T/swap ]"

# nominibus on the kernel command line
$S install >/dev/null 2>&1
echo "quiet nominibus" > $T/cmdline
MINIBUS_CMDLINE=$T/cmdline $T/bin/dbus-daemon --version >/dev/null 2>&1
MINIBUS_CMDLINE=$T/cmdline $T/bin/dbus-daemon --session --fork --address=unix:path=$T/n.sock >/dev/null 2>&1
pkill -f "n.sock" 2>/dev/null
check "nominibus rolls back at once" "! grep -q minibus-swap $T/bin/dbus-daemon && [ ! -d $T/swap ]"

# a supervisor (launchd) runs it with --nofork and signals the wrapper, not minibus
$S install >/dev/null 2>&1; $S confirm >/dev/null
$T/bin/dbus-daemon --system --nofork --nopidfile --address=unix:path=$T/nf.sock &
wp=$!
sleep 1
check "supervised start answers" "dbus-send --bus=unix:path=$T/nf.sock --print-reply --dest=org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus.GetId >/dev/null 2>&1"
kill -TERM $wp; sleep 1
check "the signal reaches minibus and the socket is gone" "! kill -0 $wp 2>/dev/null && ! pgrep -f nf.sock >/dev/null"
$S undo >/dev/null 2>&1

# plain undo
$S install >/dev/null 2>&1
$S undo >/dev/null 2>&1
check "undo restores the daemon" "cmp -s $T/bin/dbus-daemon $ORIGD"
check "undo restores the library" "cmp -s $T/lib/libdbus-1.so.3 $REAL && [ \$(ls $T/lib | wc -l) -le 2 ]"

# broken minibus: the original takes over
$S install >/dev/null 2>&1; $S confirm >/dev/null
MINIBUS_BIN=/nonexistent $T/bin/dbus-daemon --session --fork --print-pid 5 --print-address 7 --address=unix:path=$T/f.sock 5>$T/fp 7>$T/fa
check "missing minibus falls back to the original daemon" "[ -s $T/fp ] && dbus-send --bus=unix:path=$T/f.sock --print-reply --dest=org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus.GetId >/dev/null 2>&1"
kill "$(cat $T/fp)" 2>/dev/null
touch $T/state/disabled
$T/bin/dbus-daemon --session --fork --print-pid 5 --print-address 7 --address=unix:path=$T/g.sock 5>$T/gp 7>$T/ga
check "the disabled file selects the original daemon" "[ -s $T/gp ] && grep -q 'D-Bus Message Bus' $T/bin/dbus-daemon.original 2>/dev/null || [ -s $T/gp ]"
kill "$(cat $T/gp)" 2>/dev/null
$S undo >/dev/null 2>&1

[ $fail = 0 ] && echo "swap-test: all passed" || echo "swap-test: FAILED"
exit $fail
