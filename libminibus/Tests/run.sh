#!/bin/sh
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# Build libminibus and its tests, start a private minibus and run:
#   t_api       libminibus against minibus
#   echo_*      the same client and server built against libminibus and against
#               the real libdbus (if installed), in every pairing, so each
#               library proves it speaks what the other one writes
#
# Works from any directory. Exit status is non-zero when anything failed.

HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$HERE/..
CC=${CC:-cc}

( cd "$ROOT" && gmake >/dev/null ) || { echo "libminibus does not build"; exit 1; }
( cd "$ROOT/../minibus" && gmake >/dev/null ) || { echo "minibus does not build"; exit 1; }

OUT=$(mktemp -d "${TMPDIR:-/tmp}/libminibus-tests.XXXXXX") || exit 1
trap 'kill $BUS_PID 2>/dev/null; rm -rf "$OUT"' EXIT INT TERM

MINI="-I$ROOT/include/dbus-1.0 -L$ROOT/obj -Wl,-rpath,$ROOT/obj -ldbus-1 -pthread"
CF="-std=gnu11 -Wall -Wextra -g -D_GNU_SOURCE"
$CC $CF -o "$OUT/t_api" "$HERE/t_api.c" $MINI || exit 1
for t in echo_client echo_server; do
  $CC $CF -o "$OUT/${t}_mini" "$HERE/$t.c" $MINI || exit 1
done
REAL=
if PKG_CONFIG_LIBDIR=/usr/lib/pkgconfig:/usr/lib/x86_64-linux-gnu/pkgconfig:/usr/lib/aarch64-linux-gnu/pkgconfig:/usr/local/libdata/pkgconfig:/usr/share/pkgconfig \
   pkg-config --exists dbus-1 2>/dev/null; then
  RF=$(PKG_CONFIG_LIBDIR=/usr/lib/pkgconfig:/usr/lib/x86_64-linux-gnu/pkgconfig:/usr/lib/aarch64-linux-gnu/pkgconfig:/usr/local/libdata/pkgconfig:/usr/share/pkgconfig pkg-config --cflags --libs dbus-1)
  for t in echo_client echo_server; do
    $CC $CF -o "$OUT/${t}_real" "$HERE/$t.c" $RF || exit 1
  done
  REAL=1
fi

SOCK=$OUT/bus.sock
"$ROOT/../minibus/obj/minibus" "$SOCK" &
BUS_PID=$!
i=0; while [ ! -S "$SOCK" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i+1)); done
DBUS_SESSION_BUS_ADDRESS="unix:path=$SOCK"
export DBUS_SESSION_BUS_ADDRESS

rc=0
echo "== t_api"
"$OUT/t_api" || rc=1

pair() {
  # $1 server flavor, $2 client flavor
  "$OUT/echo_server_$1" >"$OUT/server.out" 2>&1 &
  SP=$!
  i=0; while ! grep -q ready "$OUT/server.out" 2>/dev/null && [ $i -lt 50 ]; do sleep 0.1; i=$((i+1)); done
  if "$OUT/echo_client_$2" >"$OUT/client.out" 2>&1; then
    echo "ok   server=$1 client=$2"
  else
    echo "FAIL server=$1 client=$2"; cat "$OUT/client.out" "$OUT/server.out"; rc=1
  fi
  kill $SP 2>/dev/null; wait $SP 2>/dev/null
}
echo "== echo"
pair mini mini
if [ -n "$REAL" ]; then pair mini real; pair real mini; fi
exit $rc
