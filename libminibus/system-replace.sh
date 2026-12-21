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
#   FreeBSD  the loader opens the file named by the soname: the original is
#            kept (renamed when it is a regular file), libdbus-1.so.3 becomes a
#            symlink to ours, ldconfig -m refreshes the hints.
#   OpenBSD  the loader takes the highest minor of libdbus-1.so.3.<minor>: ours
#            is added as minor 9999, the original untouched, hints rebuilt.
# Anything else stops: nothing is guessed. Only the Linux path is tested.
#
# The original library is never modified or deleted. A package upgrade of
# libdbus may undo the replacement.

HERE=$(cd "$(dirname "$0")" && pwd)
LIB=${LIB:-$HERE/obj/libdbus-1.so}
OS=$(uname -s)
SONAME=libdbus-1.so.3
REC=.libdbus-1.so.3.minibus-record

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
    ;;
  FreeBSD)
    NEW=libdbus-1.so.3.minibus
    CANDIDATES="/usr/local/lib /usr/lib"
    DEFAULT_CHECK_DIRS="/usr/bin /usr/sbin /usr/libexec /usr/local/bin /usr/local/sbin /usr/local/libexec /usr/local/lib /usr/lib"
    ;;
  OpenBSD)
    NEW=libdbus-1.so.3.9999
    CANDIDATES="/usr/local/lib /usr/lib"
    DEFAULT_CHECK_DIRS="/usr/bin /usr/sbin /usr/libexec /usr/local/bin /usr/local/sbin /usr/local/libexec /usr/local/lib /usr/lib"
    ;;
  *) die "no installation logic for $OS (supported: Linux, FreeBSD, OpenBSD); add it here, nothing is guessed" ;;
esac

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
  [ -f "$HERE/libdbus.map" ] || die "libdbus.map missing (tools/gen-stubs.sh makes it)"
  sed -n 's/^    \([A-Za-z_0-9]*\);$/\1/p' "$HERE/libdbus.map" | sort -u > "$tmp/real"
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
  [ -n "$DRYRUN" ] || [ "$(id -u)" = 0 ] || die "run as root"
}

refresh_hints() {
  case "$OS" in
    Linux) run ldconfig ;;
    FreeBSD) run ldconfig -m "$DIR" ;;
    OpenBSD)
      # ldconfig on OpenBSD rebuilds the hints from the directories it is given,
      # so give it the ones the current hints search or other libraries vanish.
      dirs=$(ldconfig -r 2>/dev/null | sed -n 's/^search directories: //p' | tr ':' ' ')
      [ -n "$dirs" ] || die "cannot read the current search directories from ldconfig -r"
      run ldconfig $dirs ;;
  esac
}

cmd_install() {
  need_root
  cmd_check || [ -n "$FORCE" ] || die "refusing: see above (FORCE=1 overrides)"
  [ -f "$LIB" ] || die "build first"
  find_dir
  cd "$DIR" || exit 1
  run cp "$LIB" "$NEW.tmp"
  run chmod 644 "$NEW.tmp"
  # rename, never overwrite in place: running processes have the old file mapped
  run mv -f "$NEW.tmp" "$NEW"
  case "$OS" in
    Linux|FreeBSD)
      if [ -L "$SONAME" ]; then
        cur=$(readlink "$SONAME")
        if [ "$cur" != "$NEW" ]; then
          [ -n "$DRYRUN" ] || echo "link $cur" > "$REC"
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
    [ "$(readlink "$SONAME")" = "$NEW" ] || die "the symlink was put back; run undo"
  fi
  [ -n "$DRYRUN" ] || verify
  echo "installed in $DIR. Undo: $0 undo"
}

cmd_undo() {
  need_root
  find_dir
  cd "$DIR" || exit 1
  [ -f "$REC" ] || [ -f .libdbus-1.so.3.original ] || die "no record of an installation in $DIR, stopping"
  # the first version of this script recorded just the original's file name
  if [ -f "$REC" ]; then read kind val < "$REC"; else kind=link; val=$(cat .libdbus-1.so.3.original); fi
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
  [ -n "$DRYRUN" ] || verify
  echo "original restored in $DIR"
}

cmd_where() {
  find_dir
  echo "OS=$OS DIR=$DIR NEW=$NEW"
  ls -l "$DIR"/libdbus-1.so* 2>/dev/null
  for r in "$DIR/$REC" "$DIR/.libdbus-1.so.3.original"; do
    if [ -f "$r" ]; then echo "record: $(cat "$r")"; fi
  done
}

case "$1" in
  check) find_dir; cmd_check ;;
  install) cmd_install ;;
  undo) cmd_undo ;;
  where) cmd_where ;;
  *) echo "usage: $0 check|install|undo|where"; exit 2 ;;
esac
