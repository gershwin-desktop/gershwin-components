# libminibus

A small libdbus replacement for Gershwin, BSD-2-Clause. Plain C, libc and
pthreads only. It implements exactly the part of the libdbus API that the code
under `Library/Sources/gershwin-*` calls (101 functions, listed by
`nm -D obj/libdbus-1.so`), with the names, constants and struct layouts of
libdbus 1.16, so no source file changes: `#include <dbus/dbus.h>`,
`pkg-config dbus-1` and `-ldbus-1` keep working.

## Build and install

    gmake            # obj/libdbus-1.so, obj/libdbus-1.a, obj/dbus-1.pc
    gmake check      # t_api against minibus, plus interop with the real libdbus
    gmake install    # SYSTEM domain: Libraries/, Libraries/pkgconfig/, Headers/dbus-1.0/

The wire code (framing, validation, header building) is `../minibus/src/mb_msg.c`,
compiled into the library with `-DMB_REENTRANT`; there is one implementation of
the protocol for daemon and client.

## What is there

- Connections: `unix:path=`, `unix:abstract=` (Linux), `unix:runtime=yes`,
  `;`-separated lists. SASL EXTERNAL, unix fd negotiation and passing.
- Bus: `dbus_bus_get` (shared) and `_get_private`, Hello, RequestName,
  NameHasOwner, AddMatch, RemoveMatch. Session address from
  `DBUS_SESSION_BUS_ADDRESS` (no autolaunch), system from
  `DBUS_SYSTEM_BUS_ADDRESS` or the same socket path minibus defaults to.
- Messages: all basic types, arrays, variants, structs, dict entries, fixed
  arrays, unix fds, both byte orders when reading, `append_args`/`get_args`.
- Connection: send, pending calls (notify, cancel, timeouts), blocking calls,
  filters, object paths and fallbacks, the Peer interface (Ping, GetMachineId),
  automatic UnknownMethod errors, `Local.Disconnected`, exit on disconnect.
- Event loop hooks: watches, timeouts, dispatch status function.
- Threads: one recursive lock per connection; one thread polls, the others
  wait on a condition variable. `dbus_threads_init_default` is a no-op.

## What is not there, on purpose

`DBusServer`, `dbus_message_marshal`, autolaunch, other transports and
authentication mechanisms, `DBUS_TYPE_*_AS_STRING`, memory hooks, message
data slots. Add a function when a caller needs it, not before.

## Caveat

The library is a drop-in for Gershwin's own code. A process that also loads
another libdbus user (Avahi, BlueZ clients, Qt) needs the real library for
that user, so install this one where only Gershwin programs look for it.

## Replacing the system libdbus and dbus-daemon (temporary, undoable)

`system-replace.sh` has `check`, `install`, `undo`, `confirm`, `status` and `where`,
with per-OS logic (Linux, FreeBSD, NextBSD, OpenBSD; other systems stop with a message). It
replaces both the library and `dbus-daemon`: the original daemon cannot run on
libminibus, so a reboot with only the library swapped would have no system bus.
Build `minibus` first (`gmake -C ../minibus`). `DRYRUN=1` prints the changing commands,
`LIBDBUS_DIR` names the library directory when it cannot be found by itself. Run
`install`, `undo` and `confirm` as root yourself.

`dbus-daemon` becomes `dbus-daemon-wrapper.sh`. It starts minibus, and starts the
original daemon (with the original libdbus, kept in `minibus-swap/orig-lib`) whenever
minibus is missing, does not start, or is disabled (`STATE/disabled`, or the word
`nominibus` on the kernel command line, which also rolls everything back).

Install is a trial: reboot, log in, check, then `confirm`. Without `confirm` the
second start of the system bus rolls the library and the daemon back by itself, so a
machine that does not come up usable is fixed by one more reboot. Before anything is
switched, the wrapper is tested on private buses (minibus and the fallback), and the
same test runs again afterwards; a failure rolls back. `Tests/swap-test.sh` runs the
whole install, trial, rollback and undo cycle in a private root without touching the
system. Linux and NextBSD (Raspberry Pi 500, boot tested) have run on real systems; the
FreeBSD and OpenBSD paths were dry-run only.

The committed `libdbus.map` and `src/dbus_stubs.c` come from Debian's libdbus 1.16.2. A
program records the version node it needs (`LIBDBUS_PRIVATE_1.16.x` differs per release),
so on another system rebuild from that system's own library first:
`tools/gen-stubs.sh <original libdbus file> && gmake`. `system-replace.sh check` compares
the version nodes and says so when they differ.

What minibus does not have: policy files, bus activation of services, `--user` is the
only privilege handling (`messagebus`). A program that relies on those fails where
the original daemon would have worked.
