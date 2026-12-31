#!/bin/sh
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Fails when the repository tracks a file that does not belong in it: a
# core dump (by its name or by its ELF header, whatever it is called) or a
# file larger than LIMIT bytes that is not named in ALLOWED.  Every file
# here is copied into each installation image, and a 66 MB core dump of
# System Preferences once was, because .gitignore does not stop a file that
# is added on purpose.  CI runs this on every push; run it from anywhere
# inside the checkout with "sh Tests/check-tracked-files.sh".

LIMIT=5242880

# Large files that are wanted, by path, one per line.
#   PackageManager/Resources/headers.db: the bundled header database
ALLOWED="
PackageManager/Resources/headers.db
"

cd "$(git rev-parse --show-toplevel)" || exit 2

failed=0
list=$(mktemp) || exit 2
trap 'rm -f "$list"' EXIT
git ls-files -z | tr '\0' '\n' > "$list"

while IFS= read -r path; do
	[ -f "$path" ] || continue
	name=${path##*/}

	case "$name" in
	core | core.[0-9]* | *.core | vgcore.*)
		echo "core dump by its name: $path"
		failed=1
		continue
		;;
	esac

	# An ELF file whose e_type (offset 16, in the byte order EI_DATA at
	# offset 5 names) is ET_CORE, 4.
	head=$(od -A n -t u1 -N 18 "$path" 2>/dev/null | tr -s ' \n' '  ')
	set -- $head
	if [ $# -ge 18 ] && [ "$1" = 127 ] && [ "$2" = 69 ] && [ "$3" = 76 ] && [ "$4" = 70 ]; then
		if [ "$6" = 2 ]; then
			type=$(( ${17} * 256 + ${18} ))
		else
			type=$(( ${18} * 256 + ${17} ))
		fi
		if [ "$type" = 4 ]; then
			echo "core dump by its contents: $path"
			failed=1
			continue
		fi
	fi

	size=$(wc -c < "$path" | tr -d ' ')
	if [ "$size" -gt "$LIMIT" ]; then
		case "$ALLOWED" in
		*"
$path
"*) ;;
		*)
			echo "larger than $LIMIT bytes ($size): $path"
			echo "  (if it must be here, add it to ALLOWED in Tests/check-tracked-files.sh)"
			failed=1
			;;
		esac
	fi
done < "$list"

if [ "$failed" = 0 ]; then
	echo "tracked files: no core dumps, nothing unexpectedly large"
fi
exit "$failed"
