#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Stands where the program of an application was: starts the program of the
# platform directory this computer can run, and has Build compile it from
# Resources/Sources when there is none.
me=$(realpath "$0") || exit 1
dir=${me%/*}
name=${me##*/}
libdirs=${GW_LIBRARY_DIRS:-"/System/Library/Libraries /Local/Library/Libraries"}

installed() {
  for l in $libdirs; do
    [ -e "$l/$1" ] && return 0
  done
  return 1
}

case $(uname -s) in
  Linux)
    os=linux_gnu
    ls /lib/ld-musl-* >/dev/null 2>&1 && os=linux_musl
    machine=$(uname -m) ;;
  OpenBSD)
    os=openbsd$(uname -r)
    machine=$(uname -p) ;;
  *)
    os=$(uname -s | tr '[:upper:]' '[:lower:]')$(uname -r | cut -d. -f1)
    machine=$(uname -p) ;;
esac

find_program() {
  found=
  # Sorted by name, so the last usable one has the highest versions.
  for d in "$dir/$os-$machine"-objc*-base*; do
    [ -x "$d/$name" ] || continue
    platform=${d##*/}
    base=${platform##*-base}
    base=${base%%-*}
    installed "libgnustep-base.so.$base" || continue
    case $platform in
      *-gui*) installed "libgnustep-gui.so.${platform##*-gui}" || continue ;;
    esac
    found=$platform
  done
}

find_program
if [ -z "$found" ] && [ -f "$dir/Resources/Sources/GWBuild.plist" ]; then
  build=${GW_BUILD:-/System/Applications/Build.app/Build}
  [ -x "$build" ] || { echo "$name: Build is not installed" >&2; exit 1; }
  "$build" -buildBundle "$dir" || exit $?
  find_program
fi

if [ -z "$found" ]; then
  echo "$name: not built for this computer" >&2
  exit 1
fi
# libs-base does not look for resources next to the platform directory on its
# own; it strips the directory named by this variable.
GNUSTEP_TARGET_DIR=$found exec "$dir/$found/$name" "$@"
