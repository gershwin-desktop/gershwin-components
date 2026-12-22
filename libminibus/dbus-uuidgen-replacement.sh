#!/bin/sh
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# Stands in for dbus-uuidgen while libminibus is the system's libdbus: the real
# dbus-uuidgen calls private functions of the real libdbus, fails, and leaves the
# machine without a machine id, which NetworkManager and others need.
#
#   dbus-uuidgen [--get[=FILE]] [--ensure[=FILE]] [--version]
# Without an option a new random id is printed.

new_id() {
    od -An -N16 -tx1 /dev/urandom | tr -d ' \n'
}

default_file() {
    for f in /etc/machine-id /var/lib/dbus/machine-id /var/db/dbus/machine-id; do
        if [ -s "$f" ]; then
            echo "$f"
            return
        fi
    done
    for d in /var/lib/dbus /var/db/dbus; do
        if [ -d "$d" ]; then
            echo "$d/machine-id"
            return
        fi
    done
    echo /var/lib/dbus/machine-id
}

mode=new
file=
for a in "$@"; do
    case "$a" in
        --get) mode=get ;;
        --get=*) mode=get; file=${a#--get=} ;;
        --ensure) mode=ensure ;;
        --ensure=*) mode=ensure; file=${a#--ensure=} ;;
        --version) echo "dbus-uuidgen (minibus)"; exit 0 ;;
        *) echo "dbus-uuidgen: unknown option $a" >&2; exit 1 ;;
    esac
done

case "$mode" in
    new)
        new_id
        echo
        ;;
    get)
        [ -n "$file" ] || file=$(default_file)
        if [ ! -s "$file" ]; then
            echo "dbus-uuidgen: $file does not exist or is empty" >&2
            exit 1
        fi
        cat "$file"
        ;;
    ensure)
        [ -n "$file" ] || file=$(default_file)
        if [ -s "$file" ]; then
            exit 0
        fi
        mkdir -p "$(dirname "$file")" || exit 1
        tmp=$file.$$
        { new_id; echo; } > "$tmp" || exit 1
        chmod 644 "$tmp"
        mv -f "$tmp" "$file" || exit 1
        ;;
esac
