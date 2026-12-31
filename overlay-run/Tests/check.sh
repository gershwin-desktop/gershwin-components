#!/bin/sh
# Runs programs through the loader. Needs a FreeBSD or NextBSD system.
loader=$(realpath "$1")
work=$(mktemp -d) || exit 1
trap 'rm -rf "$work"' EXIT
failed=0

expect() {
	name=$1 want=$2
	shift 2
	got=$("$@" 2>&1)
	if [ "$got" != "$want" ]; then
		echo "FAIL $name: $got"
		failed=1
	fi
}

# a folder that does not exist anywhere but in the overlay
from=/usr/overlay-check
mkdir -p "$work/to/bin" "$work/to/share"
echo inside >"$work/to/share/file"
cp /bin/cat /bin/ls "$work/to/bin/"
ln -s ../share/file "$work/to/bin/link"
printf '#!/bin/sh\n%s/bin/cat %s/share/file "$@"\n' "$from" "$from" >"$work/to/bin/script"
chmod +x "$work/to/bin/script"

run() {
	program=$1
	shift
	env OVERLAY_MAP="$from=$work/to" OVERLAY_PROGRAM="$program" "$loader" "$@"
}

expect read inside run "$from/bin/cat" "$from/share/file"
expect link inside run "$from/bin/cat" "$from/bin/link"
expect list file run "$from/bin/ls" "$from/share"
expect host-program inside run /bin/sh -c "/bin/cat $work/to/share/file"
expect exec inside run /bin/sh -c "exec $from/bin/cat $from/share/file"
expect fork inside run /bin/sh -c "$from/bin/cat $from/share/file; true"
expect script inside run /bin/sh -c "$from/bin/script"
[ $failed = 0 ] && echo PASSED
exit $failed
