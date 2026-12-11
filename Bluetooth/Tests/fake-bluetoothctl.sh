#!/bin/sh
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# Stands in for BlueZ's bluetoothctl in t_BlueZBackend, printing its
# texts (client/main.c, client/agent.c) with their colors. Agent prompts
# end without a newline, as bluetoothctl leaves them waiting for input.
# State and a log of every line typed are kept in $FAKE_BLUETOOTHCTL_DIR.
#   AA:00:00:00:00:01  pairs with no question
#   AA:00:00:00:00:02  asks to confirm passkey 042917
#   AA:00:00:00:00:03  asks for a PIN, pairs with 0000
#   AA:00:00:00:00:04  shows passkey 123456 to type on it
#   AA:00:00:00:00:05  asks to accept the pairing, then to authorize a service
#   AA:00:00:00:00:06  is not available
#   AA:00:00:00:00:07  asks for a passkey to enter, pairs with 123456

dir=${FAKE_BLUETOOTHCTL_DIR:?}
red='\033[0;91m'
off='\033[0m'
agent="${red}[agent]${off} "

if [ "$1" = "--" ]; then
	shift
	echo "$*" >> "$dir/commands"
	case "$1" in
	show)
		printf 'Controller 00:1A:7D:DA:71:13 (public)\n\tName: fake\n\tPowered: yes\n\tDiscoverable: no\n'
		;;
	devices)
		[ -f "$dir/paired" ] && while read -r a; do echo "Device $a Paired $a"; done < "$dir/paired"
		;;
	info)
		printf 'Device %s (public)\n\tName: Device %s\n\tClass: 0x00240418\n' "$2" "$2"
		if grep -qx "$2" "$dir/paired" 2>/dev/null; then
			printf '\tPaired: yes\n'
		else
			printf '\tPaired: no\n'
		fi
		;;
	esac
	exit 0
fi

succeed() {
	echo "$1" >> "$dir/paired"
	printf '[%bCHG%b] Device %s Paired: yes\n' "\033[0;93m" "$off" "$1"
	echo "Pairing successful"
}

answer() {
	if ! read -r reply; then
		echo "eof" >> "$dir/session"
		exit 0
	fi
	echo "answer $reply" >> "$dir/session"
}

printf '\033[0;94m[bluetooth]\033[0m# '
while read -r line; do
	echo "$line" >> "$dir/session"
	case "$line" in
	"agent KeyboardDisplay")
		echo "Agent registered"
		;;
	default-agent)
		echo "Default agent request successful"
		;;
	"pair "*)
		addr=${line#pair }
		echo "Attempting to pair with $addr"
		case "$addr" in
		AA:00:00:00:00:01)
			succeed "$addr"
			;;
		AA:00:00:00:00:02)
			echo "Request confirmation"
			printf '%bConfirm passkey 042917 (yes/no): ' "$agent"
			answer
			if [ "$reply" = yes ]; then
				succeed "$addr"
			else
				echo "Failed to pair: org.bluez.Error.AuthenticationRejected"
			fi
			;;
		AA:00:00:00:00:03)
			echo "Request PIN code"
			printf '%bEnter PIN code: ' "$agent"
			answer
			if [ "$reply" = 0000 ]; then
				succeed "$addr"
			else
				echo "Failed to pair: org.bluez.Error.AuthenticationFailed"
			fi
			;;
		AA:00:00:00:00:04)
			# Printed again as each digit is typed on the device.
			printf '%bPasskey: \033[1;30m\033[1;37m123456\n\033[0m' "$agent"
			printf '%bPasskey: \033[1;30m12\033[1;37m3456\n\033[0m' "$agent"
			printf '%bPasskey: \033[1;30m123456\033[1;37m\n\033[0m' "$agent"
			succeed "$addr"
			;;
		AA:00:00:00:00:05)
			echo "Request authorization"
			printf '%bAccept pairing (yes/no): ' "$agent"
			answer
			echo "Authorize service 0000110d-0000-1000-8000-00805f9b34fb"
			printf '%bAuthorize service 0000110d-0000-1000-8000-00805f9b34fb (yes/no): ' "$agent"
			answer
			succeed "$addr"
			;;
		AA:00:00:00:00:06)
			echo "Device $addr not available"
			;;
		AA:00:00:00:00:07)
			echo "Request passkey"
			printf '%bEnter passkey (number in 0-999999): ' "$agent"
			answer
			if [ "$reply" = 123456 ]; then
				succeed "$addr"
			else
				echo "Failed to pair: org.bluez.Error.AuthenticationFailed"
			fi
			;;
		esac
		;;
	"trust "*)
		echo "Changing ${line#trust } trust succeeded"
		;;
	"scan on")
		echo "Discovery started"
		printf '[%bNEW%b] Device AA:00:00:00:00:05 AA-00-00-00-00-05\n' "\033[0;92m" "$off"
		;;
	devices)
		echo "Device AA:00:00:00:00:05 Speaker"
		;;
	"scan off")
		echo "Discovery stopped"
		;;
	quit)
		exit 0
		;;
	esac
	printf '\033[0;94m[bluetooth]\033[0m# '
done
echo "eof" >> "$dir/session"
