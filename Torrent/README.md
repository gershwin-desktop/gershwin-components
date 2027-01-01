# Torrent

A BitTorrent client with the windows, menus and dialogs of Transmission's Qt
client, on the core of Transmission (libtransmission). It can also steer a
Transmission daemon (Edit > Change Session).

## Build

Needs git, cmake, a C++20 compiler, the development files of curl, libevent,
OpenSSL, libpsl and libdeflate, and libStatusBar from `Libraries/StatusBar`.

```bash
./build-libtransmission.sh
gmake
sudo gmake install
```

The top-level build skips this folder (`.DISABLED`).

## Tests

`gmake` in `Tests/Unit`, then run each `./obj/t_*`. `t_TorrentCell` needs
`DISPLAY` set to a private Xvfb.
