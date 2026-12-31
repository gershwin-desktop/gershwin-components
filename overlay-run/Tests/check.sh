#!/bin/sh
# Runs programs of this system through the loader.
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
mkdir -p "$work/to/bin" "$work/to/share" "$work/second"
echo inside >"$work/to/share/file"
echo other >"$work/second/file"
cp "$(command -v cat)" "$(command -v ls)" "$work/to/bin/"
cp "$(command -v readlink)" "$(command -v env)" "$work/to/bin/"
ln -s ../share/file "$work/to/bin/link"
printf '#!/bin/sh\n%s/bin/cat %s/share/file "$@"\n' "$from" "$from" >"$work/to/bin/script"
chmod +x "$work/to/bin/script"

run() {
	program=$1
	shift
	env OVERLAY_MAP="$from=$work/to:${from}2=$work/second" OVERLAY_PROGRAM="$program" "$loader" "$@"
}

expect read inside run "$from/bin/cat" "$from/share/file"
expect second-map other run "$from/bin/cat" "${from}2/file"
expect link inside run "$from/bin/cat" "$from/bin/link"
expect list file run "$from/bin/ls" "$from/share"
expect from-host-shell inside run /bin/sh -c "$from/bin/cat $from/share/file </dev/null"
expect exec inside run /bin/sh -c "exec $from/bin/cat $from/share/file"
expect fork inside run /bin/sh -c "$from/bin/cat $from/share/file; true"
expect script inside run /bin/sh -c "$from/bin/script"
expect clean-environment inside run /bin/sh -c "$from/bin/env -i $from/bin/cat $from/share/file"
expect no-such-program 127 run /bin/sh -c "$from/bin/nothing 2>/dev/null; echo \$?"
# a program that restarts itself over and over must not run out of anything
cat >"$work/to/bin/again" <<'END'
#!/bin/sh
if [ "$1" -lt 600 ]; then exec "$0" $(($1 + 1)); fi
exec cat "${0%/bin/again}/share/file"
END
chmod +x "$work/to/bin/again"
expect restarts inside run /bin/sh -c "exec $from/bin/again 0 </dev/null"
if [ "$(uname -s)" = Linux ]; then
	expect own-name "$(realpath "$work")/to/bin/readlink" run "$from/bin/readlink" /proc/self/exe
fi
# what a program of the overlay starts from outside keeps seeing it
if [ "$(uname -s)" = Linux ]; then
	expect host-program inside run /bin/sh -c "/bin/cat $from/share/file </dev/null; true"
	printf '#!/bin/sh\ncat %s/share/file\n' "$from" >"$work/host-script"
	chmod +x "$work/host-script"
	expect host-script inside run /bin/sh -c "$work/host-script; true"
fi
# spawned children reset their signal handlers and block every signal
if [ "$(uname -s)" = Linux ] && command -v python3 >/dev/null; then
	expect spawn inside run "$(command -v python3)" -c "
import os
pid = os.posix_spawn('$from/bin/cat', ['cat', '$from/share/file'], {})
os.waitpid(pid, 0)"
	expect spawned-shell inside run "$(command -v python3)" -c "
import subprocess
subprocess.run(['$from/bin/script'])"
	expect spawned-host-program inside run "$(command -v python3)" -c "
import subprocess
subprocess.run(['/bin/sh', '-c', 'cat $from/share/file; true'])"
	expect blocked-signals inside run "$(command -v python3)" -c "
import signal
signal.pthread_sigmask(signal.SIG_BLOCK, signal.valid_signals())
signal.signal(signal.SIGSYS, signal.SIG_DFL)
print(open('$from/share/file').read(), end='')"
	expect thread inside run "$(command -v python3)" -c "
import threading
t = threading.Thread(target=lambda: print(open('$from/share/file').read(), end=''))
t.start(); t.join()"
fi
[ $failed = 0 ] && echo PASSED
exit $failed
