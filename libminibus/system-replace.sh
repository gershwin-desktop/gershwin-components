#!/bin/sh
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# Put libminibus where the system's libdbus-1.so.3 is, keeping the original.
#
#   system-replace.sh check     which programs would lose a function they use (no root)
#   system-replace.sh install   needs root; refuses when check finds a loss (FORCE=1 overrides)
#   system-replace.sh undo      needs root; brings the original back
#   system-replace.sh where     show what was found and what would be done (no root)
#   system-replace.sh confirm   after a reboot into the replacement worked: make it permanent
#   system-replace.sh status    show the trial state
#
# It replaces BOTH libdbus and dbus-daemon: the original daemon cannot run on
# libminibus, so a reboot with only the library swapped would have no system
# bus. dbus-daemon becomes dbus-daemon-wrapper.sh (see there), which runs
# minibus, falls back to the original daemon on any failure, and rolls
# everything back when a trial boot is not confirmed.
#
# Environment: LIBDBUS_DIR (the directory holding the real libdbus-1.so.3, when
# it cannot be found by itself), DRYRUN=1 (print the changing commands, run
# none), LIB (the libminibus to install, default obj/libdbus-1.so),
# CHECK_DIRS (where check looks for programs, default per OS).
#
# Per OS, because the loaders differ:
#   Linux    the loader follows the libdbus-1.so.3 symlink, and ldconfig keeps
#            that symlink on the HIGHEST version file, so ours is installed as
#            3.99.0 (above the original's 3.x.y) and the symlink repointed.
#   FreeBSD, NextBSD  the loader opens the file named by the soname: the original is
#            kept (renamed when it is a regular file), libdbus-1.so.3 becomes a
#            symlink to ours, ldconfig -m refreshes the hints.
#   OpenBSD  the loader takes the highest minor of libdbus-1.so.3.<minor>: ours
#            is added as minor 9999, the original untouched, hints rebuilt.
# Anything else stops: nothing is guessed. Only the Linux path is tested.
#
# The original library is never modified or deleted. A package upgrade of
# libdbus may undo the replacement.

HERE=$(cd "$(dirname "$0")" && pwd)
MINIBUS=${MINIBUS:-$HERE/../minibus/obj/minibus}
WRAPPER=$HERE/dbus-daemon-wrapper.sh
UUIDGEN=$HERE/dbus-uuidgen-replacement.sh
LAUNCH=$HERE/../minibus/minibus-launch
LIB=${LIB:-$HERE/obj/libdbus-1.so}
OS=$(uname -s)
SONAME=libdbus-1.so.3
REC=.libdbus-1.so.3.minibus-record
STATE=${STATE_DIR:-/var/lib/minibus-swap}

die() { echo "system-replace: $*" >&2; exit 1; }

run() {
  if [ -n "$DRYRUN" ]; then echo "+ $*"; else "$@" || die "failed: $*"; fi
}

real() { readlink -f "$1" 2>/dev/null || realpath "$1"; }

case "$OS" in
  Linux)
    NEW=libdbus-1.so.3.99.0
    CANDIDATES="/usr/lib/x86_64-linux-gnu /usr/lib/aarch64-linux-gnu /usr/lib/arm-linux-gnueabihf /usr/lib/riscv64-linux-gnu /usr/lib64 /usr/lib /lib64 /lib"
    DEFAULT_CHECK_DIRS="/usr/bin /usr/sbin /usr/libexec /usr/lib /usr/lib64 /opt"
    DAEMON=/usr/bin/dbus-daemon
    SWAPDIR=/usr/libexec/minibus-swap
    PIDFILE=/run/dbus/pid
    STATE=${STATE_DIR:-/var/lib/minibus-swap}
    ;;
  FreeBSD|NextBSD)
    NEW=libdbus-1.so.3.minibus
    CANDIDATES="/usr/local/lib /usr/lib"
    DEFAULT_CHECK_DIRS="/usr/bin /usr/sbin /usr/libexec /usr/local/bin /usr/local/sbin /usr/local/libexec /usr/local/lib /usr/lib"
    DAEMON=/usr/local/bin/dbus-daemon
    SWAPDIR=/usr/local/libexec/minibus-swap
    PIDFILE=/var/run/dbus/pid
    STATE=${STATE_DIR:-/var/db/minibus-swap}
    ;;
  OpenBSD)
    NEW=libdbus-1.so.3.9999
    CANDIDATES="/usr/local/lib /usr/lib"
    DEFAULT_CHECK_DIRS="/usr/bin /usr/sbin /usr/libexec /usr/local/bin /usr/local/sbin /usr/local/libexec /usr/local/lib /usr/lib"
    DAEMON=/usr/local/bin/dbus-daemon
    SWAPDIR=/usr/local/libexec/minibus-swap
    PIDFILE=/var/run/dbus/pid
    STATE=${STATE_DIR:-/var/db/minibus-swap}
    ;;
  *) die "no installation logic for $OS (supported: Linux, FreeBSD, NextBSD, OpenBSD); add it here, nothing is guessed" ;;
esac

# Test hooks: a private root instead of the system (see Tests/swap-test.sh).
SWAPDIR=${TEST_SWAPDIR:-$SWAPDIR}
DAEMON=${TEST_DAEMON:-$DAEMON}

# The directory holding the real library: LIBDBUS_DIR, else exactly one candidate.
find_dir() {
  if [ -n "$LIBDBUS_DIR" ]; then DIR=$LIBDBUS_DIR; return; fi
  found=""
  for d in $CANDIDATES; do
    [ -d "$d" ] || continue
    if [ "$OS" = OpenBSD ]; then ls "$d"/libdbus-1.so.3.* >/dev/null 2>&1 || continue
    else [ -e "$d/$SONAME" ] || [ -L "$d/$SONAME" ] || continue; fi
    p=$(cd "$d" && pwd -P)
    case " $found " in *" $p "*) ;; *) found="$found $p" ;; esac
  done
  set -- $found
  [ $# -eq 1 ] || die "found $# directories with $SONAME ($*); set LIBDBUS_DIR"
  DIR=$1
}

version_nodes() {
  readelf -V "$1" 2>/dev/null | sed -n '/Version definition section/,/^$/p' | sed -n 's/.*Name: *//p' | sed -n '2,$p' | sort
}

have_symbols() { nm -D --defined-only "$LIB" | awk '{print $NF}' | sed 's/@.*//' | sort -u; }

# Programs and libraries that import dbus_ functions we do not define.
cmd_check() {
  [ -f "$LIB" ] || die "build first: gmake -C $HERE"
  command -v nm >/dev/null || die "nm not found"
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/lmb-check.XXXXXX") || exit 1
  trap 'rm -rf "$tmp"' EXIT
  have_symbols > "$tmp/have"
  [ -s "$tmp/have" ] || die "nm -D shows no symbols in $LIB"
  # only what the real libdbus exports counts: other libraries (dbus-glib, qemu) have dbus_ names too
  origfile=$DIR/$(orig_lib_file)
  [ -f "$origfile" ] || die "cannot find the original library $origfile"
  nm -D --defined-only "$origfile" | awk '{print $NF}' | sed 's/@.*//' | sort -u > "$tmp/real"
  [ -s "$tmp/real" ] || die "nm -D shows no symbols in $origfile"
  # a program records the version node it needs (LIBDBUS_PRIVATE_1.16.4 differs per
  # libdbus release): ours must define the same nodes or the loader refuses it
  version_nodes "$origfile" > "$tmp/nodes.orig"
  version_nodes "$LIB" > "$tmp/nodes.ours"
  if ! cmp -s "$tmp/nodes.orig" "$tmp/nodes.ours"; then
    echo "version nodes differ: original [$(tr '\n' ' ' < "$tmp/nodes.orig")] ours [$(tr '\n' ' ' < "$tmp/nodes.ours")]"
    echo "rebuild for this system: tools/gen-stubs.sh $origfile && gmake -C $HERE"
    return 1
  fi
  : > "$tmp/files"
  if [ -d /proc/self ] && [ "$OS" = Linux ]; then
    # also what is running now, which catches programs outside the usual dirs (AppImages)
    for p in /proc/[0-9]*; do
      grep -q 'libdbus-1.so' "$p/maps" 2>/dev/null || continue
      readlink "$p/exe" 2>/dev/null
      awk '{print $6}' "$p/maps" 2>/dev/null | grep '\.so'
    done | grep -v '^/tmp/\.mount_' >> "$tmp/files"
  fi
  for d in ${CHECK_DIRS:-$DEFAULT_CHECK_DIRS}; do
    [ -d "$d" ] && find "$d" -type f \( -perm -u+x -o -name '*.so*' \) 2>/dev/null >> "$tmp/files"
  done
  sort -u "$tmp/files" | grep -v ' ' > "$tmp/list"
  # one nm per batch; -A puts the file name before every symbol
  xargs nm -D -A --undefined-only < "$tmp/list" 2>/dev/null | awk -v have="$tmp/have" -v real="$tmp/real" '
    BEGIN { while ((getline s < have) > 0) h[s] = 1; while ((getline s < real) > 0) r[s] = 1 }
    { i = index($0, ":"); f = substr($0, 1, i - 1); n = split(substr($0, i + 1), a, " "); s = a[n]; sub(/@.*/, "", s)
      if ((s in r) && !(s in h)) m[f] = m[f] " " s }
    END { for (f in m) { print "WOULD BREAK " f ":" m[f]; bad = 1 } exit bad }' > "$tmp/out"
  rc=$?
  cat "$tmp/out"
  [ $rc = 0 ] && echo "check: every checked program only uses functions libminibus has"
  return $rc
}

verify() {
  prog=$(command -v dbus-send) || return 0
  got=$(ldd "$prog" 2>/dev/null | awk '/libdbus-1/ {for (i = 1; i <= NF; i++) if ($i ~ /^\//) print $i}' | head -1)
  [ -n "$got" ] || return 0
  echo "dbus-send loads: $(real "$got")"
}

need_root() {
  [ -n "$DRYRUN" ] || [ -n "$SYSTEM_REPLACE_TEST" ] || [ "$(id -u)" = 0 ] || die "run as root"
}

refresh_hints() {
  [ -z "$SYSTEM_REPLACE_TEST" ] || return 0
  case "$OS" in
    Linux) run ldconfig ;;
    FreeBSD|NextBSD) run ldconfig -m "$DIR" ;;
    OpenBSD)
      # ldconfig on OpenBSD rebuilds the hints from the directories it is given,
      # so give it the ones the current hints search or other libraries vanish.
      dirs=$(ldconfig -r 2>/dev/null | sed -n 's/^search directories: //p' | tr ':' ' ')
      [ -n "$dirs" ] || die "cannot read the current search directories from ldconfig -r"
      run ldconfig $dirs ;;
  esac
}

# ---------------------------------------------------------------- library

# The file name of the original library in $DIR.
orig_lib_file() {
  if [ -f "$DIR/$REC" ]; then
    read -r kind val < "$DIR/$REC"
  elif [ -f "$DIR/.libdbus-1.so.3.original" ]; then
    kind=link
    val=$(cat "$DIR/.libdbus-1.so.3.original")
  else
    kind=""
  fi
  case "$kind" in
    link|file) echo "$val" ;;
    added) ls "$DIR"/libdbus-1.so.3.* | sed 's|.*/||' | grep -vx "$NEW" | sort -t. -k4 -n | tail -1 ;;
    *)
      if [ -L "$DIR/$SONAME" ]; then readlink "$DIR/$SONAME"; else echo "$SONAME"; fi ;;
  esac
}

lib_install() {
  cd "$DIR" || exit 1
  run cp "$LIB" "$NEW.tmp"
  run chmod 644 "$NEW.tmp"
  # rename, never overwrite in place: running processes have the old file mapped
  run mv -f "$NEW.tmp" "$NEW"
  case "$OS" in
    Linux|FreeBSD|NextBSD)
      if [ -L "$SONAME" ]; then
        cur=$(readlink "$SONAME")
        if [ "$cur" != "$NEW" ] && [ -z "$DRYRUN" ]; then
          echo "link $cur" > "$REC"
        fi
      elif [ -f "$SONAME" ]; then
        [ ! -e "$SONAME.original" ] || die "$SONAME.original exists already, stopping"
        run mv "$SONAME" "$SONAME.original"
        [ -n "$DRYRUN" ] || echo "file $SONAME.original" > "$REC"
      else
        die "$DIR/$SONAME is neither a file nor a symlink"
      fi
      run ln -sfn "$NEW" "$SONAME" ;;
    OpenBSD)
      [ -n "$DRYRUN" ] || echo "added $NEW" > "$REC" ;;
  esac
  [ -n "$DRYRUN" ] || sync
  refresh_hints
  [ -n "$DRYRUN" ] || sync
  if [ -z "$DRYRUN" ] && [ "$OS" != OpenBSD ]; then
    [ "$(readlink "$SONAME")" = "$NEW" ] || die "the symlink was put back by ldconfig"
  fi
}

# Returns 1 when there was nothing to undo.
lib_undo() {
  cd "$DIR" || exit 1
  if [ ! -f "$REC" ] && [ ! -f .libdbus-1.so.3.original ]; then
    echo "library: no installation recorded in $DIR"
    return 1
  fi
  # the first version of this script recorded just the original's file name
  if [ -f "$REC" ]; then read -r kind val < "$REC"; else kind=link; val=$(cat .libdbus-1.so.3.original); fi
  case "$kind" in
    link)
      [ -f "$val" ] || die "the original $val is gone, stopping"
      run ln -sfn "$val" "$SONAME" ;;
    file)
      [ -f "$val" ] || die "the original $val is gone, stopping"
      run rm -f "$SONAME"
      run mv "$val" "$SONAME" ;;
    added) ;;
    *) die "unreadable record $REC" ;;
  esac
  run rm -f "$NEW" libdbus-1.so.3.minibus "$REC" .libdbus-1.so.3.original
  refresh_hints
  [ -n "$DRYRUN" ] || sync
  return 0
}

# ----------------------------------------------------------------- daemon

put() { # put FILE TEXT
  if [ -n "$DRYRUN" ]; then echo "+ echo $2 > $1"; else echo "$2" > "$1"; fi
}

# The original daemon needs the original libdbus once ours is installed. Called
# again after the library switch, because a plain-file original is renamed then.
link_origlib() {
  origlib=$(orig_lib_file)
  [ -f "$DIR/$origlib" ] || [ -n "$DRYRUN" ] || die "cannot find the original library ($origlib) in $DIR"
  run ln -sfn "$DIR/$origlib" "$SWAPDIR/orig-lib/$SONAME"
}

daemon_stage() {
  run mkdir -p "$SWAPDIR/orig-lib" "$STATE"
  run cp "$MINIBUS" "$SWAPDIR/minibus.tmp"
  run chmod 755 "$SWAPDIR/minibus.tmp"
  run mv -f "$SWAPDIR/minibus.tmp" "$SWAPDIR/minibus"
  # the copy the wrapper calls for a rollback: it must not depend on the source tree
  run cp "$HERE/system-replace.sh" "$SWAPDIR/system-replace.sh.tmp"
  run chmod 755 "$SWAPDIR/system-replace.sh.tmp"
  run mv -f "$SWAPDIR/system-replace.sh.tmp" "$SWAPDIR/system-replace.sh"
  link_origlib
  if [ -n "$DRYRUN" ]; then
    echo "+ sed (fill in the paths of $WRAPPER) > $SWAPDIR/dbus-daemon.new"
  else
    sed -e "s|@ORIG@|$DAEMON.original|" -e "s|@SWAPDIR@|$SWAPDIR|g" \
        -e "s|@STATE@|$STATE|" -e "s|@SELF@|$DAEMON|" -e "s|@PIDFILE@|$PIDFILE|" "$WRAPPER" > "$SWAPDIR/dbus-daemon.new" \
      || die "cannot write the wrapper"
    chmod 755 "$SWAPDIR/dbus-daemon.new"
    sh -n "$SWAPDIR/dbus-daemon.new" || die "the wrapper has a syntax error"
    # dbus-uuidgen and dbus-launch call private functions of the real libdbus
    cp "$UUIDGEN" "$SWAPDIR/dbus-uuidgen.new" || die "cannot stage dbus-uuidgen"
    sed -e "s|\\\$DIR/minibus|$SWAPDIR/minibus|" "$LAUNCH" > "$SWAPDIR/dbus-launch.new" || die "cannot stage dbus-launch"
    chmod 755 "$SWAPDIR/dbus-uuidgen.new" "$SWAPDIR/dbus-launch.new"
    sh -n "$SWAPDIR/dbus-uuidgen.new" && sh -n "$SWAPDIR/dbus-launch.new" || die "a staged tool has a syntax error"
  fi
}

# The wrapper and minibus on private buses, with the real original as fallback.
# $1 = wrapper, $2 = original daemon, $3 = minibus, $4 = swap dir (orig-lib)
daemon_selftest() {
  [ -z "$DRYRUN" ] || { echo "(self test skipped in a dry run)"; return 0; }
  t=$(mktemp -d "${TMPDIR:-/tmp}/lmb-selftest.XXXXXX") || die "mktemp failed"
  ok=1
  export MINIBUS_STATE=$t/state MINIBUS_PIDFILE=$t/pid MINIBUS_USER= MINIBUS_CMDLINE=/dev/null
  export MINIBUS_ORIG=$2 MINIBUS_BIN=$3 MINIBUS_SWAPDIR=$4 MINIBUS_SELF=$1
  for mode in minibus-system minibus-session fallback-session; do
    case $mode in
      minibus-system) "$1" --system --address=unix:path=$t/a.sock || { echo "self test: $mode failed to start"; ok=0; continue; }
        pid=$(cat "$t/pid") ;;
      minibus-session) "$1" --session --fork --print-pid 5 --print-address 7 --address=unix:path=$t/b.sock 5>"$t/p2" 7>"$t/ad2" \
        || { echo "self test: $mode failed to start"; ok=0; continue; }
        pid=$(cat "$t/p2") ;;
      fallback-session) MINIBUS_BIN=/nonexistent "$1" --session --fork --print-pid 5 --print-address 7 --address=unix:path=$t/c.sock 5>"$t/p3" 7>"$t/ad3" \
        || { echo "self test: $mode failed to start"; ok=0; continue; }
        pid=$(cat "$t/p3") ;;
    esac
    sock=$(case $mode in minibus-system) echo a;; minibus-session) echo b;; *) echo c;; esac)
    if dbus-send --bus=unix:path=$t/$sock.sock --print-reply --dest=org.freedesktop.DBus \
         /org/freedesktop/DBus org.freedesktop.DBus.ListNames 2>/dev/null | grep -q '"org.freedesktop.DBus"'; then
      echo "self test: $mode ok"
    else
      echo "self test: $mode did not answer"; ok=0
    fi
    kill "$pid" 2>/dev/null
  done
  unset MINIBUS_STATE MINIBUS_PIDFILE MINIBUS_USER MINIBUS_CMDLINE MINIBUS_ORIG MINIBUS_BIN MINIBUS_SWAPDIR MINIBUS_SELF
  rm -rf "$t"
  [ $ok = 1 ]
}

daemon_switch() {
  if [ ! -e "$DAEMON.original" ]; then
    [ -f "$DAEMON" ] || die "$DAEMON not found"
    if grep -q minibus-swap "$DAEMON" 2>/dev/null; then die "$DAEMON is the wrapper but $DAEMON.original is missing, stopping"; fi
    # a hard link, so the original stays whole whatever happens to the name
    run ln "$DAEMON" "$DAEMON.original"
  fi
  run cp "$SWAPDIR/dbus-daemon.new" "$DAEMON.tmp"
  run mv -f "$DAEMON.tmp" "$DAEMON"
  for t in dbus-uuidgen dbus-launch; do
    tool_switch "$(dirname "$DAEMON")/$t" "$SWAPDIR/$t.new"
  done
}

# Replaces a tool of the D-Bus package that cannot run on libminibus, keeping
# the original beside it. A tool the system does not have stays absent.
tool_switch() {
  [ -f "$1" ] || return 0
  if [ ! -e "$1.original" ]; then
    if grep -q minibus "$1" 2>/dev/null; then die "$1 is ours but $1.original is missing, stopping"; fi
    run ln "$1" "$1.original"
  fi
  run cp "$2" "$1.tmp"
  run mv -f "$1.tmp" "$1"
}

daemon_undo() {
  if [ -e "$DAEMON.original" ]; then
    run mv -f "$DAEMON.original" "$DAEMON"
  fi
  for t in dbus-uuidgen dbus-launch; do
    tool="$(dirname "$DAEMON")/$t"
    if [ -e "$tool.original" ]; then
      run mv -f "$tool.original" "$tool"
    fi
  done
  run rm -rf "$SWAPDIR" "$STATE"
}

on_failure() {
  trap - EXIT
  if [ "$INSTALLING" = 1 ]; then
    echo "system-replace: install failed half way, rolling back to the originals" >&2
    lib_undo; daemon_undo
  fi
}

# ------------------------------------------------------------------ commands

cmd_install() {
  need_root
  find_dir
  cmd_check || [ -n "$FORCE" ] || die "refusing: see above (FORCE=1 overrides)"
  [ -f "$LIB" ] || die "build first: gmake -C $HERE"
  [ -x "$MINIBUS" ] || die "build the daemon first: gmake -C $HERE/../minibus"
  [ -f "$WRAPPER" ] || die "$WRAPPER is missing"
  [ -f "$UUIDGEN" ] || die "$UUIDGEN is missing"
  [ -f "$LAUNCH" ] || die "$LAUNCH is missing"
  daemon_stage
  # everything is staged; prove the wrapper before touching anything in use
  orig=$DAEMON
  [ ! -e "$DAEMON.original" ] || orig=$DAEMON.original
  daemon_selftest "$SWAPDIR/dbus-daemon.new" "$orig" "$SWAPDIR/minibus" "$SWAPDIR" 2>&1 || die "self test of the staged wrapper failed; nothing was switched"
  [ -z "$DRYRUN" ] && INSTALLING=1 && trap on_failure EXIT
  # the daemon first: the wrapper works with either library, the original daemon only with the original
  daemon_switch
  lib_install
  link_origlib
  # the same test against the installed pieces, now with our library underneath
  daemon_selftest "$DAEMON" "$DAEMON.original" "$SWAPDIR/minibus" "$SWAPDIR" 2>&1 || die "self test after the switch failed"
  put "$STATE/trial" 1
  put "$STATE/count" 0
  INSTALLING=0
  trap - EXIT
  [ -n "$DRYRUN" ] || [ -n "$SYSTEM_REPLACE_TEST" ] || verify
  cat <<M
installed in $DIR and $DAEMON (the originals are kept).
TRIAL BOOT: reboot, log in, check things, then run "$0 confirm".
If the machine is not usable after the reboot: just reboot again, the second
start of the system bus rolls everything back by itself. To roll back at once,
add the word nominibus to the kernel command line. Undo by hand: $0 undo
M
}

cmd_undo() {
  need_root
  find_dir
  libdone=0
  lib_undo && libdone=1
  if [ $libdone = 0 ] && [ ! -e "$DAEMON.original" ]; then
    die "nothing to undo in $DIR or $DAEMON.original"
  fi
  daemon_undo
  [ -n "$DRYRUN" ] || [ -n "$SYSTEM_REPLACE_TEST" ] || verify
  echo "originals restored"
}

cmd_confirm() {
  need_root
  [ -e "$STATE/trial" ] || { echo "no trial is running"; return 0; }
  run rm -f "$STATE/trial" "$STATE/count"
  echo "confirmed: the replacement stays through further reboots"
}

cmd_status() {
  if [ -e "$DAEMON.original" ]; then echo "daemon: wrapper installed ($DAEMON.original is the original)"; else echo "daemon: original"; fi
  if [ -e "$STATE/trial" ]; then echo "trial: running, system bus starts so far: $(cat "$STATE/count" 2>/dev/null)"; else echo "trial: none (confirmed or not installed)"; fi
  [ -e "$STATE/disabled" ] && echo "disabled by $STATE/disabled"
  return 0
}

cmd_where() {
  find_dir
  echo "OS=$OS DIR=$DIR NEW=$NEW DAEMON=$DAEMON SWAPDIR=$SWAPDIR"
  ls -l "$DIR"/libdbus-1.so* 2>/dev/null
  for r in "$DIR/$REC" "$DIR/.libdbus-1.so.3.original"; do
    if [ -f "$r" ]; then echo "record: $(cat "$r")"; fi
  done
  cmd_status
}

case "$1" in
  check) find_dir; cmd_check ;;
  install) cmd_install ;;
  undo) cmd_undo ;;
  confirm) cmd_confirm ;;
  status) find_dir; cmd_status ;;
  where) cmd_where ;;
  *) echo "usage: $0 check|install|undo|confirm|status|where"; exit 2 ;;
esac
