#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Puts programs into directories named after the platform they need:
#
#   App.app/<os>-<machine>-objc<abi>-base<version>[-gui<version>]/App
#
# with a launcher where the program was.  Done after the build so that no
# project has to change its makefile.
#
# Usage:
#   platform-install.sh [--sources DIR] APPLICATION_ROOTS COMMAND [ARGUMENT...]
#       runs an install command, then converts every application it installed
#       and gives each a copy of DIR as its Resources/Sources
#   platform-install.sh --adopt APP BUILT_APP
#       takes the program of BUILT_APP into APP, next to other platforms
#   platform-install.sh --skeleton STAGED_APP ROOT DIR
#       creates ROOT/<name>.app without a program from STAGED_APP and DIR
# APPLICATION_ROOTS is a colon separated list of folders.

set -eu

here=$(dirname "$0")

platform_of() {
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
    "${GW_CONFIG_MAKE:-/System/Library/Makefiles/config.make}")
  [ -n "$abi" ] || { echo "platform-install: no Objective-C ABI in config.make" >&2; exit 1; }

  libraries=$(ldd "$1")
  base=$(echo "$libraries" | sed -n 's/.*libgnustep-base\.so\.\([0-9]*\.[0-9]*\).*/\1/p' | head -n 1)
  gui=$(echo "$libraries" | sed -n 's/.*libgnustep-gui\.so\.\([0-9]*\.[0-9]*\).*/\1/p' | head -n 1)
  # A program without Base is not found by NSBundle either way.
  [ -n "$base" ] || return 0

  # Libraries found relative to the program would be lost one level down.
  if readelf -d "$1" | grep -E '(RPATH|RUNPATH)' | grep -q 'ORIGIN'; then
    echo "platform-install: $1 finds libraries relative to itself" >&2
    exit 1
  fi

  platform=$os-$machine-objc$abi-base$base
  [ -z "$gui" ] || platform=$platform-gui$gui
}

is_elf() {
  [ -f "$1" ] && [ "$(dd if="$1" bs=1 skip=1 count=3 2>/dev/null)" = ELF ]
}

write_launcher() {
  cp "$here/launcher.sh" "$1.new"
  chmod 755 "$1.new"
  # A running launcher keeps its old file.
  mv -f "$1.new" "$1"
}

copy_sources() {
  mkdir -p "$1/Resources/Sources"
  cp -R "$2/." "$1/Resources/Sources/"
}

convert() {
  app=$1
  name=${app##*/}
  name=${name%.app}
  program=$app/$name

  # Only programs this install wrote, and only compiled ones.
  [ -f "$program" ] || return 0
  [ -n "$(find "$program" -cnewer "$marker")" ] || return 0
  is_elf "$program" || return 0

  platform=
  platform_of "$program"
  [ -n "$platform" ] || return 0

  mkdir -p "$app/$platform"
  mv -f "$program" "$app/$platform/$name"
  write_launcher "$program"
  [ -z "$sources" ] || copy_sources "$app" "$sources"
  echo "platform-install: $app uses $platform"
}

case ${1:-} in
  --adopt)
    app=$2
    built=$3
    name=${app##*/}
    name=${name%.app}
    is_elf "$built/$name" || { echo "platform-install: no program in $built" >&2; exit 1; }
    platform=
    platform_of "$built/$name"
    [ -n "$platform" ] || { echo "platform-install: $built/$name does not use Base" >&2; exit 1; }
    mkdir -p "$app/$platform"
    cp "$built/$name" "$app/$platform/$name"
    # Resources some projects only generate while compiling.
    [ ! -d "$built/Resources" ] || cp -Rn "$built/Resources/." "$app/Resources/"
    write_launcher "$app/$name"
    echo "platform-install: $app uses $platform"
    exit 0 ;;
  --skeleton)
    staged=$2
    name=${staged##*/}
    app=$3/$name
    name=${name%.app}
    mkdir -p "$app/Resources"
    cp -R "$staged/Resources/." "$app/Resources/"
    copy_sources "$app" "$4"
    write_launcher "$app/$name"
    echo "platform-install: $app will be compiled when first opened"
    exit 0 ;;
esac

sources=
if [ "${1:-}" = --sources ]; then
  sources=$2
  shift 2
fi

roots=$1
shift

marker=$(mktemp)
trap 'rm -f "$marker"' EXIT
"$@"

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
