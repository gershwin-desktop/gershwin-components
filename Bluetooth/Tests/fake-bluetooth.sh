#!/bin/sh
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# Stands in for NextBSD's bluetooth(8) in t_NextBSDBackend: the same verbs,
# output formats and exit statuses, for a few made-up devices. State is
# kept in $FAKE_BLUETOOTH_DIR; every call is logged to calls there.
#   11:11:11:11:11:11  pairs with no question (a mouse)
#   22:22:22:22:22:22  asks to compare 042917, then pairs on "yes"
#   33:33:33:33:33:33  shows a passkey to type on it, and pairs by itself
#   44:44:44:44:44:44  rejects pairing
#   55:55:55:55:55:55  asks for a PIN, then pairs on "0000"

dir=${FAKE_BLUETOOTH_DIR:?}
echo "$*" >> "$dir/calls"
touch "$dir/paired"

# bluetoothd not running: bluetooth(8) cannot look up its Mach service.
# The dash in its message is an em dash, written here as its bytes.
if [ -e "$dir/down" ]; then
	printf 'bluetooth: cannot reach org.nextbsd.bluetooth \342\200\224 is bluetoothd running?\n' >&2
	exit 1
fi
# bluetoothd died during the call.
if [ -e "$dir/died" ]; then
	echo "bluetooth: RPC failed" >&2
	exit 1
fi

is_paired() {
	grep -qx "$1" "$dir/paired"
}

case "$1" in
status)
	if [ -e "$dir/nocontroller" ]; then
		printf 'state:         idle (no controller)\npower:         on\n'
		printf 'discoverable:  off\nauto-connect:  on\npaired:        0\ncontrollers:   none\n'
		exit 0
	fi
	printf 'state:         active\npower:         on\ndiscoverable:  off\n'
	printf 'auto-connect:  on\npaired:        %d\n' "$(wc -l < "$dir/paired")"
	if is_paired 11:11:11:11:11:11; then
		printf 'connected:     Device 11:11:11:11:11:11 11:11:11:11:11:11 (HOGP), battery 64%%\n'
	fi
	printf '\ncontroller:    ubt0\n  transport:   USB 8087:0a2b\n  state:       on\n'
	printf '  address:     A4:34:D9:01:02:03\n  name:        fake\n'
	printf '  powered:     on\n  discoverable: off\n  features:    SSP LE EIR\n'
	;;
list)
	if [ ! -s "$dir/paired" ]; then
		echo "no paired devices"
		exit 0
	fi
	printf '%-24s %-24s %-6s %-8s %-4s %-12s %s\n' ADDRESS NAME CLASS LINK AUTO STATE PROFILES
	while read -r a; do
		state=disconnected
		if [ "$a" = 11:11:11:11:11:11 ]; then
			state=connected
		fi
		printf '%-24s %-24.24s %06x %-8s %-4s %-12s %s\n' "$a" "Long name of device $a" 2360344 BR/EDR yes $state -
	done < "$dir/paired"
	;;
scan)
	echo "scanning for $3 seconds..." >&2
	printf '%-24s %-28s %-15s %-6s %-12s %s\n' ADDRESS NAME CLASS LINK SIGNAL PAIRED
	printf '%-24s %-28.28s %-15s %-6s %-12s %s\n' 11:11:11:11:11:11 "MX Master 3" mouse LE "***  -58" no
	printf '%-24s %-28.28s %-15s %-6s %-12s %s\n' 22:22:22:22:22:22 Phone phone BR/EDR "**   -66" no
	printf '%-24s %-28.28s %-15s %-6s %-12s %s\n' 66:66:66:66:66:66 "Long name of device 66:66:66:66:66:66" \
	    speaker BR/EDR "*    -77" no
	;;
pair)
	case "$2" in
	11:11:11:11:11:11)
		echo "$2" >> "$dir/paired"
		echo "paired with $2"
		;;
	22:22:22:22:22:22)
		echo "address=$2 method=numeric-comparison passkey=042917 expires=2"
		exit 3
		;;
	33:33:33:33:33:33)
		echo "$2" >> "$dir/paired"
		echo "address=$2 method=passkey-display passkey=123456 expires=2"
		exit 3
		;;
	55:55:55:55:55:55)
		echo "address=$2 method=pin passkey= expires=2"
		exit 3
		;;
	*)
		echo "bluetooth: pair: pairing rejected" >&2
		exit 1
		;;
	esac
	;;
confirm)
	echo "$3" > "$dir/answer"
	if [ "$3" = no ]; then
		exit 0
	fi
	if [ "$2" = 55:55:55:55:55:55 ] && [ "$3" != 0000 ]; then
		exit 0
	fi
	echo "$2" >> "$dir/paired"
	;;
device)
	echo "$2"
	echo "  name:        Long name of device $2"
	echo "  class:       240418 headphones"
	if is_paired "$2"; then
		echo "  paired:      yes"
	else
		echo "  paired:      no"
	fi
	echo "  state:       disconnected"
	echo "  battery:     75% (Battery Service)"
	;;
connect)
	echo "bluetooth: could not connect to $2" >&2
	exit 1
	;;
disconnect | unpair | autoconnect | power | discoverable)
	;;
*)
	echo "usage: bluetooth ..." >&2
	exit 2
	;;
esac
exit 0
