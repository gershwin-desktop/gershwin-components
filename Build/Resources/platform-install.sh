#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Runs an install command, then moves the program of every application it
# installed into a directory named after the platform it needs:
#
#   App.app/<os>-<machine>-objc<abi>-base<version>[-gui<version>]/App
#
# and puts a launcher where the program was.  Done after the install so that
# no project has to change its makefile.
#
# Usage: platform-install.sh APPLICATION_ROOTS COMMAND [ARGUMENT...]
# APPLICATION_ROOTS is a colon separated list of folders.

set -eu

roots=$1
shift

marker=$(mktemp)
trap 'rm -f "$marker"' EXIT
"$@"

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

abi=$(sed -n 's/^DEFAULT_OBJC_RUNTIME_ABI *= *gnustep-//p' \
  /System/Library/Makefiles/config.make)
[ -n "$abi" ] || { echo "platform-install: no Objective-C ABI in config.make" >&2; exit 1; }

write_launcher() {
  cat >"$1" <<'LAUNCHER'
#!/bin/sh
# Starts the program of the platform directory this computer can run.
me=$(realpath "$0") || exit 1
dir=${me%/*}
name=${me##*/}

installed() {
  [ -e "/System/Library/Libraries/$1" ] || [ -e "/Local/Library/Libraries/$1" ]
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

if [ -z "$found" ]; then
  echo "$name: not built for this computer" >&2
  exit 1
fi
# libs-base does not look for resources next to the platform directory on its
# own; it strips the directory named by this variable.
GNUSTEP_TARGET_DIR=$found exec "$dir/$found/$name" "$@"
LAUNCHER
  chmod 755 "$1"
}

convert() {
  app=$1
  name=${app##*/}
  name=${name%.app}
  program=$app/$name

  # Only programs this install wrote, and only compiled ones.
  [ -f "$program" ] || return 0
  [ -n "$(find "$program" -cnewer "$marker")" ] || return 0
  [ "$(dd if="$program" bs=1 skip=1 count=3 2>/dev/null)" = ELF ] || return 0

  libraries=$(ldd "$program")
  base=$(echo "$libraries" | sed -n 's/.*libgnustep-base\.so\.\([0-9]*\.[0-9]*\).*/\1/p' | head -n 1)
  gui=$(echo "$libraries" | sed -n 's/.*libgnustep-gui\.so\.\([0-9]*\.[0-9]*\).*/\1/p' | head -n 1)
  # A program without Base is not found by NSBundle either way.
  [ -n "$base" ] || return 0

  # Libraries found relative to the program would be lost one level down.
  if readelf -d "$program" | grep -E '(RPATH|RUNPATH)' | grep -q 'ORIGIN'; then
    echo "platform-install: $program finds libraries relative to itself" >&2
    exit 1
  fi

  platform=$os-$machine-objc$abi-base$base
  [ -z "$gui" ] || platform=$platform-gui$gui

  mkdir -p "$app/$platform"
  mv -f "$program" "$app/$platform/$name"
  write_launcher "$program"
  echo "platform-install: $app uses $platform"
}

IFS=:
for root in $roots; do
  [ -d "$root" ] || continue
  apps=$(find "$root" -maxdepth 3 -type d -name '*.app')
  IFS='
'
  for app in $apps; do
    convert "$app"
  done
  IFS=:
done
