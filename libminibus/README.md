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

## Replacing the system libdbus (temporary, undoable)

`system-replace.sh` has `check`, `install`, `undo` and `where`, with per-OS logic
(Linux, FreeBSD, OpenBSD; other systems stop with a message). The original library is
never deleted. `DRYRUN=1` prints the changing commands without running them,
`LIBDBUS_DIR` names the directory when it cannot be found by itself. Run `install` and
`undo` as root yourself. Only the Linux path has been run on a real system; the
BSD paths were exercised in a dry run only.
