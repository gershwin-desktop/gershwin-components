#!/usr/bin/env python3
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
"""Puts every Linux library that Wine needs into one folder tree.

collect-libraries.py --wine DIR --root DIR [--root DIR ...] --left-out FILE --output DIR

A library is needed when a program or library of Wine links to it or names it
to open it while running, or when a library already taken needs it. It is
looked for in the given system roots, in their order, never on the computer
this runs on. One that is in none of them ends the run, unless the file of
left out libraries gives a reason for it ("name<space>reason", one per line).
"""

import argparse
import os
import re
import shutil
import struct
import sys

LIBRARY_FOLDER = 'usr/lib/x86_64-linux-gnu'
LOADER = 'lib64/ld-linux-x86-64.so.2'
SEARCH = [LIBRARY_FOLDER, 'lib/x86_64-linux-gnu', 'usr/lib', 'lib']
NAME = re.compile(rb'(?<![\w.+-])(lib[\w.+-]*?\.so(?:\.\d+)*)\0')

# Folders of plug-ins, which libraries look into without naming the files.
PLUGINS = ['gconv', 'dri', 'gbm', 'alsa-lib', 'gstreamer-1.0', 'gio/modules']
# The graphics drivers are those for cards a computer with an x86 processor can have.
MODULES = ['libnss_files.so.2', 'libnss_dns.so.2', 'libnss_mdns4_minimal.so.2', 'libnss_myhostname.so.2',
           'libgallium-', 'libEGL_mesa.so.0', 'libGLX_mesa.so.0', 'libvulkan_intel', 'libvulkan_radeon.',
           'libvulkan_nouveau.', 'libvulkan_lvp.', 'libvulkan_virtio.']
DATA = ['usr/share/X11/locale', 'usr/share/X11/xkb', 'usr/share/alsa', 'usr/share/drirc.d',
        'usr/share/libdrm', 'usr/share/glvnd/egl_vendor.d', 'usr/share/vulkan/icd.d',
        'usr/share/fontconfig', 'etc/fonts', 'usr/lib/locale/C.utf8',
        LIBRARY_FOLDER + '/gstreamer1.0']


class Elf:
    """What the dynamic section of a 64-bit little-endian ELF file says."""

    def __init__(self, path):
        self.needed, self.runpath, self.interpreter = [], [], None
        with open(path, 'rb') as handle:
            self.data = data = handle.read()
        self.valid = data[:6] == b'\x7fELF\x02\x01' and data[18:20] == b'\x3e\x00'
        if not self.valid:
            return
        offset, = struct.unpack_from('<Q', data, 32)
        size, count = struct.unpack_from('<HH', data, 54)
        loads, dynamic = [], None
        for index in range(count):
            kind, _, start, address, _, length, _, _ = struct.unpack_from('<IIQQQQQQ', data, offset + index * size)
            if kind == 1:
                loads.append((address, start, length))
            elif kind == 2:
                dynamic = (start, length)
            elif kind == 3:
                self.interpreter = data[start:start + length].rstrip(b'\0').decode()
        if dynamic is None:
            return
        entries = []
        for position in range(dynamic[0], dynamic[0] + dynamic[1], 16):
            tag, value = struct.unpack_from('<qQ', data, position)
            if tag == 0:
                break
            entries.append((tag, value))
        table = [value for tag, value in entries if tag == 5]
        if not table:
            return
        strings = next(start + table[0] - address for address, start, length in loads
                       if address <= table[0] < address + length)

        def text(value):
            return data[strings + value:data.index(b'\0', strings + value)].decode()
        self.needed = [text(value) for tag, value in entries if tag == 1]
        for tag, value in entries:
            if tag in (15, 29):
                self.runpath += text(value).split(':')


class Collector:
    def __init__(self, options):
        self.roots, self.output = options.root, options.output
        self.left_out = {}
        with open(options.left_out) as handle:
            for line in handle:
                name, _, reason = line.strip().partition(' ')
                if name and not reason:
                    sys.exit('No reason is given for leaving out ' + name)
                self.left_out[name] = reason
        self.done, self.missing, self.unused = {}, {}, set(self.left_out) - {''}

    def real(self, relative):
        """The file behind a name, links followed inside the root it is in."""
        for root in self.roots:
            path, seen = relative, 0
            while seen < 40:
                parts, current = path.split('/'), ''
                for index, part in enumerate(parts):
                    current = os.path.join(current, part)
                    full = os.path.join(root, current)
                    if os.path.islink(full):
                        target = os.readlink(full)
                        base = '' if target.startswith('/') else os.path.dirname(current)
                        path = os.path.normpath(os.path.join(base, target.lstrip('/'), *parts[index + 1:]))
                        seen += 1
                        break
                else:
                    if os.path.exists(os.path.join(root, path)):
                        return os.path.join(root, path), path
                    break
        return None

    def find(self, name, folder, runpath):
        folders = [os.path.normpath(entry.replace('$ORIGIN', '/' + folder).replace('${ORIGIN}', '/' + folder)).lstrip('/')
                   for entry in runpath if entry]
        for candidate in folders + SEARCH:
            found = self.real(os.path.join(candidate, name))
            if found:
                return os.path.join(candidate, name), found[0]
        return None

    def take(self, relative, source, wanted_by):
        """Copies a library under the name it is asked for, then what it needs."""
        waiting = [(relative, source, wanted_by)]
        while waiting:
            relative, source, wanted_by = waiting.pop()
            if relative.startswith('lib/'):
                relative = 'usr/' + relative
            if relative in self.done:
                continue
            self.done[relative] = wanted_by
            target = os.path.join(self.output, relative)
            os.makedirs(os.path.dirname(target), exist_ok=True)
            shutil.copy2(source, target)
            elf = Elf(source)
            for name in elf.needed:
                waiting += self.wanted(name, os.path.dirname(relative), elf.runpath, os.path.basename(relative))

    def wanted(self, name, folder, runpath, wanted_by):
        if name.startswith('ld-linux'):
            return []
        if name in self.left_out:
            self.unused.discard(name)
            return []
        found = self.find(name, folder, runpath)
        if found is None:
            self.missing.setdefault(name, set()).add(wanted_by)
            return []
        return [(found[0], found[1], wanted_by)]

    def take_all(self, items):
        for item in items:
            self.take(*item)

    def collect(self, wine):
        own = {name for _, _, names in os.walk(wine) for name in names}
        for folder, _, names in os.walk(wine):
            for name in names:
                path = os.path.join(folder, name)
                if os.path.islink(path):
                    continue
                elf = Elf(path)
                if not elf.valid:
                    continue
                opened = {match.decode() for match in NAME.findall(elf.data)}
                for library in sorted(set(elf.needed) | opened):
                    if library not in own:
                        self.take_all(self.wanted(library, '', elf.runpath, name))
        loader = self.real(LOADER)
        os.makedirs(os.path.join(self.output, 'lib64'), exist_ok=True)
        shutil.copy2(loader[0], os.path.join(self.output, LOADER))
        self.collect_modules()
        self.write_settings()

    def write_settings(self):
        # Without these files the C library reads those of the computer, which
        # name libraries and modules that are not in this tree.
        for name, content in (('etc/ld.so.cache', ''), ('etc/ld.so.preload', ''),
                              ('etc/nsswitch.conf', 'passwd: files\ngroup: files\n'
                               'hosts: files mdns4_minimal [NOTFOUND=return] dns myhostname\n')):
            with open(os.path.join(self.output, name), 'w') as handle:
                handle.write(content)

    def collect_modules(self):
        for root in self.roots:
            base = os.path.join(root, LIBRARY_FOLDER)
            for name in sorted(os.listdir(base)) if os.path.isdir(base) else []:
                if name.startswith(tuple(MODULES)):
                    self.take_all(self.wanted(name, '', [], 'modules'))
            for plugins in PLUGINS:
                for folder, _, names in os.walk(os.path.join(base, plugins)):
                    relative = os.path.relpath(folder, root)
                    for name in names:
                        found = self.real(os.path.join(relative, name))
                        if name.endswith('_drv_video.so'):
                            continue
                        if found and name.endswith('.so'):
                            self.take(os.path.join(relative, name), found[0], plugins)
                        elif found:
                            self.copy_data(os.path.join(relative, name), found[0])
            for data in DATA:
                for folder, _, names in os.walk(os.path.join(root, data)):
                    for name in names:
                        relative = os.path.join(os.path.relpath(folder, root), name)
                        found = self.real(relative)
                        if found:
                            self.copy_data(relative, found[0])

    def copy_data(self, relative, source):
        target = os.path.join(self.output, relative)
        if not os.path.exists(target) and os.path.isfile(source):
            os.makedirs(os.path.dirname(target), exist_ok=True)
            shutil.copy2(source, target)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--wine', required=True)
    parser.add_argument('--root', required=True, action='append')
    parser.add_argument('--left-out', required=True)
    parser.add_argument('--output', required=True)
    options = parser.parse_args()
    if os.path.exists(options.output):
        sys.exit(options.output + ' exists already')
    collector = Collector(options)
    collector.collect(options.wine)
    for name, users in sorted(collector.missing.items()):
        print('missing: %s, needed by %s' % (name, ', '.join(sorted(users)[:4])), file=sys.stderr)
    for name in sorted(collector.unused):
        print('left out, but nothing needs it: ' + name, file=sys.stderr)
    print('%d libraries' % len(collector.done))
    return 1 if collector.missing or collector.unused else 0


if __name__ == '__main__':
    sys.exit(main())
