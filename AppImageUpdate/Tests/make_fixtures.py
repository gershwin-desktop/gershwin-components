#!/usr/bin/env python3
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# Writes the AppImages of Tests/Fixtures: small ELF files with update
# information. Their .zsync files were made once with zsyncmake2 (or
# "zsyncmake -u App-2.AppImage App-2.AppImage"); the sizes are multiples of
# the block size.
import os, struct

PORT = 47123
SIZE = 40960
HERE = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'Fixtures')

def noise(seed, length):
    out, x = bytearray(), seed
    while len(out) < length:
        x = (x * 1103515245 + 12345) & 0x7fffffff
        out.append((x >> 16) & 0xff)
    return bytes(out)

def appimage(info, payload):
    names = b'\0.upd_info\0.shstrtab\0'
    info = info.encode() + b'\0' * (512 - len(info))
    info_at, names_at = 64, 64 + len(info)
    table_at = names_at + len(names)
    header = b'\x7fELF\x02\x01\x01\0AI\x02' + b'\0' * 5
    header += struct.pack('<HHIQQQIHHHHHH', 2, 62, 1, 0, 0, table_at, 0, 64, 0, 0, 64, 3, 2)
    def section(name, offset, size):
        return struct.pack('<IIQQQQIIQQ', name, 1, 0, 0, offset, size, 0, 0, 1, 0)
    table = section(0, 0, 0) + section(1, info_at, len(info)) + section(11, names_at, len(names))
    data = header + info + names + table
    return data + payload[:SIZE - len(data)]

info = 'zsync|http://127.0.0.1:%d/App-2.AppImage.zsync' % PORT
payload = noise(1, SIZE)
changed = payload[:8192] + noise(2, 4096) + payload[12288:]
os.makedirs(HERE, exist_ok=True)
open(os.path.join(HERE, 'App.AppImage'), 'wb').write(appimage(info, payload))
open(os.path.join(HERE, 'App-2.AppImage'), 'wb').write(appimage(info, changed))
