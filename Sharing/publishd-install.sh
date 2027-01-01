#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Installs publishd and the start script of the system's init, or removes
# them.  With DESTDIR set it only stages the files; without, it also
# enables publishd and starts it, so the Sharing services are announced
# without a reboot.  Also removes gershwin-sharing-mdns, which publishd
# replaces.
#
#   sh publishd-install.sh install|uninstall TOOLDIR [DESTDIR]

set -u
action=$1
tooldir=$2
dest=${3:-}
here=$(cd "$(dirname "$0")" && pwd)
os=$(uname -s)

live() { [ -z "$dest" ]; }

remove_legacy() {
  rm -f "$dest$tooldir/gershwin-sharing-mdns.sh"
  if [ -f "$dest/etc/systemd/system/gershwin-sharing-mdns.service" ]; then
    if live; then
      systemctl disable --now gershwin-sharing-mdns.service >/dev/null 2>&1 || true
    fi
    rm -f "$dest/etc/systemd/system/gershwin-sharing-mdns.service"
  fi
}

init_kind() {
  case $os in
    NextBSD) echo launchd ;;
    FreeBSD|DragonFly) echo freebsd ;;
    OpenBSD) echo openbsd ;;
    *)
      if [ -d /run/systemd/system ] || command -v systemctl >/dev/null 2>&1; then
        echo systemd
      elif [ -d /etc/init.d ]; then
        echo sysv
      else
        echo none
      fi
      ;;
  esac
}

install_publishd() {
  mkdir -p "$dest$tooldir"
  install -m 755 "$here/obj/publishd" "$dest$tooldir/publishd"
  remove_legacy
  case $(init_kind) in
    launchd)
      plist=/System/Library/LaunchDaemons/io.github.gershwin-desktop.publishd.plist
      mkdir -p "$dest/System/Library/LaunchDaemons"
      sed "s|@TOOLDIR@|$tooldir|" "$here/publishd.plist" > "$dest$plist"
      chmod 644 "$dest$plist"
      if live; then
        # unload fails when the job was not loaded, as on a first install
        launchctl unload "$plist" >/dev/null 2>&1 || true
        launchctl load "$plist" || echo "publishd: starts at the next boot"
      fi
      ;;
    freebsd)
      mkdir -p "$dest/usr/local/etc/rc.d"
      install -m 555 "$here/publishd.rc" "$dest/usr/local/etc/rc.d/publishd"
      if live; then
        service publishd restart >/dev/null 2>&1 || service publishd start || true
      fi
      ;;
    openbsd)
      mkdir -p "$dest/etc/rc.d"
      install -m 555 "$here/publishd.openbsd" "$dest/etc/rc.d/publishd"
      if live; then
        rcctl enable publishd && rcctl restart publishd || true
      fi
      ;;
    systemd)
      mkdir -p "$dest/etc/systemd/system"
      install -m 644 "$here/publishd.service" "$dest/etc/systemd/system/publishd.service"
      if live; then
        systemctl daemon-reload >/dev/null 2>&1 || true
        systemctl enable publishd.service >/dev/null 2>&1 || true
        systemctl restart publishd.service >/dev/null 2>&1 || true
      fi
      ;;
    sysv)
      mkdir -p "$dest/etc/init.d"
      install -m 755 "$here/publishd.init" "$dest/etc/init.d/publishd"
      if live; then
        if command -v update-rc.d >/dev/null 2>&1; then
          update-rc.d publishd defaults >/dev/null 2>&1 || true
        fi
        /etc/init.d/publishd restart >/dev/null 2>&1 || true
      fi
      ;;
    none)
      echo "publishd: no start script for this system; it is not started at boot"
      ;;
  esac
}

uninstall_publishd() {
  case $(init_kind) in
    launchd)
      plist=/System/Library/LaunchDaemons/io.github.gershwin-desktop.publishd.plist
      live && launchctl unload "$plist" >/dev/null 2>&1
      rm -f "$dest$plist"
      ;;
    freebsd)
      live && service publishd onestop >/dev/null 2>&1
      rm -f "$dest/usr/local/etc/rc.d/publishd"
      ;;
    openbsd)
      live && { rcctl stop publishd; rcctl disable publishd; } >/dev/null 2>&1
      rm -f "$dest/etc/rc.d/publishd"
      ;;
    systemd)
      live && systemctl disable --now publishd.service >/dev/null 2>&1
      rm -f "$dest/etc/systemd/system/publishd.service"
      live && systemctl daemon-reload >/dev/null 2>&1
      ;;
    sysv)
      live && /etc/init.d/publishd stop >/dev/null 2>&1
      live && command -v update-rc.d >/dev/null 2>&1 && update-rc.d -f publishd remove >/dev/null 2>&1
      rm -f "$dest/etc/init.d/publishd"
      ;;
  esac
  rm -f "$dest$tooldir/publishd"
  remove_legacy
}

case $action in
  install) install_publishd ;;
  uninstall) uninstall_publishd ;;
  *) echo "usage: $0 install|uninstall TOOLDIR [DESTDIR]" >&2; exit 2 ;;
esac
exit 0
