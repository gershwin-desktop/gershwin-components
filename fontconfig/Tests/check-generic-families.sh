#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The generic families must resolve to the desktop's own text faces.
# Without an alias fontconfig takes whichever installed font scores best,
# which was a Fraktur face from the user's Fonts folder.
#
# Usage: sh Tests/check-generic-families.sh   (from the fontconfig directory)

conf="$(cd "$(dirname "$0")/.." && pwd)/files/System/Library/Preferences/fonts.conf"
failed=0

expect() {
	got=$(FONTCONFIG_FILE="$conf" fc-match -f '%{family[0]}' "$1")
	if [ "$got" = "$2" ]; then
		echo "PASS: $1 -> $got"
	else
		echo "FAIL: $1 -> $got, expected $2"
		failed=1
	fi
}

expect sans-serif Inter
expect sans Inter
expect system-ui Inter
expect serif "Nimbus Roman"
expect monospace "Nimbus Mono PS"
# A family nobody has installed falls back to the sans-serif face.
expect "No Such Family" Inter
# Named families still win over the generic ones.
expect Helvetica "Nimbus Sans"
expect "Luxi Sans" "Luxi Sans"
expect Times "Nimbus Roman"
expect Courier "Nimbus Mono PS"
expect Palatino Palladio

exit $failed
