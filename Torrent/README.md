# Torrent

A BitTorrent client with the windows, menus and dialogs of Transmission's Qt
client, on libtransmission from [Retransmission](https://retransmission.org/),
a fork of Transmission. It can also steer a Retransmission or Transmission
daemon (Edit > Change Session).

The blocklist is on by default, from
https://github.com/colindean/transmission-blocklist, fetched at the first
start and then weekly.

## Build

Needs git, cmake 3.20, a C++23 compiler, the development files of curl,
libarchive, libevent, OpenSSL, zlib, libpsl and libdeflate, and libStatusBar from this
repository. The icons and their license are listed in `Icons/SOURCES.md`.

```bash
./build-libtransmission.sh
gmake
sudo gmake install
```

The top-level build skips this folder (`.DISABLED`).

## Tests

`gmake` in `Tests/Unit`, then run each `./obj/t_*` with `DISPLAY` set to a
private Xvfb (several tools build windows and menus).

## License

Torrent links libtransmission, so the built application is distributed under
the GNU General Public License, version 2 (or 3, which libtransmission
offers too). Torrent's own source files may also be used under BSD-2-Clause;
each names `BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only`. The icons are MIT
(`Icons/SOURCES.md`). Who passes on a built application has to offer the
matching source: this folder and libtransmission at the version
`build-libtransmission.sh` pins (a commit, as Retransmission has no release yet).
