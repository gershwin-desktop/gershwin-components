#!/usr/bin/env python3
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
"""Writes Libraries.plist: which files of which Debian packages Wine needs.

make-library-list.py --date DATE --packages FILE --left-out FILE --wine DIR
                     --cache DIR --output TREE --list PLIST

DATE is a state of the archive at snapshot.debian.org, such as
20261201T000000Z, whose addresses stay. FILE names the packages, one per line.
TREE is made from them with collect-libraries.py, to be tested and to make the
table of system calls with; Bottler makes the same one from the list.

Links are never unpacked. The list says which ordinary file of a package has
the contents, also for a name that is a link there.
"""

import argparse
import concurrent.futures
import hashlib
import importlib.util
import io
import lzma
import os
import posixpath
import subprocess
import sys
import tarfile

ARCHIVE = 'https://snapshot.debian.org/archive/debian/'
LOCALES = 'usr/lib/locale/'


def collector_module():
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'collect-libraries.py')
    spec = importlib.util.spec_from_file_location('collect_libraries', path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def fetch(url, path, digest):
    if not os.path.exists(path):
        partial = path + '.part'
        subprocess.run(['curl', '--silent', '--show-error', '--fail', '--location', '--retry', '3',
                        '--user-agent', 'curl', '--output', partial, url], check=True)
        os.rename(partial, path)
    with open(path, 'rb') as handle:
        found = hashlib.sha256(handle.read()).hexdigest()
    if found != digest:
        sys.exit('%s is not what the archive says: %s' % (path, found))


def read_release(base, cache):
    path = os.path.join(cache, 'Release')
    if not os.path.exists(path):
        subprocess.run(['curl', '--silent', '--show-error', '--fail', '--location', '--user-agent', 'curl',
                        '--output', path, base + 'Release'], check=True)
    with open(path) as handle:
        lines = handle.read().split('SHA256:\n', 1)[1].splitlines()
    return {line.split()[2]: line.split()[0] for line in lines if line.startswith(' ')}


def read_packages(date, cache):
    base = ARCHIVE + date + '/dists/trixie/'
    name = 'main/binary-amd64/Packages.xz'
    path = os.path.join(cache, 'Packages.xz')
    fetch(base + name, path, read_release(base, cache)[name])
    packages, current = {}, {}
    with lzma.open(path, 'rt') as handle:
        for line in handle:
            line = line.rstrip('\n')
            if not line:
                packages[current['Package']] = current
                current = {}
            elif line[0] != ' ':
                key, _, value = line.partition(': ')
                current[key] = value
    return packages


def data_of(package):
    """The tar file with the contents, out of the ar archive a package is."""
    with open(package, 'rb') as handle:
        data = handle.read()
    position = 8
    while position < len(data):
        header = data[position:position + 60]
        name, size = header[:16].decode().strip().rstrip('/'), int(header[48:58])
        position += 60
        if name == 'data.tar.xz':
            return lzma.decompress(data[position:position + size])
        position += size + size % 2
    sys.exit(package + ' has no data.tar.xz')


class Contents:
    """Every file of the packages, without their links."""

    def __init__(self, root):
        self.root, self.files, self.links = root, {}, {}

    def merged(self, name):
        name = posixpath.normpath(name).lstrip('/')
        return 'usr/' + name if name.split('/')[0] in ('lib', 'lib64', 'bin', 'sbin') else name

    def add(self, package, path):
        with tarfile.open(fileobj=io.BytesIO(data_of(path))) as archive:
            for member in archive:
                name = self.merged(member.name)
                if member.isfile():
                    self.files[name] = (package, posixpath.normpath(member.name))
                    self.write(name, archive.extractfile(member).read())
                elif member.islnk():
                    self.links[name] = '/' + member.linkname
                elif member.issym():
                    self.links[name] = posixpath.join('/' + posixpath.dirname(name), member.linkname)

    def write(self, name, data):
        target = os.path.join(self.root, name)
        if not os.path.realpath(os.path.dirname(target)).startswith(os.path.realpath(self.root)):
            sys.exit('outside of the folder: ' + name)
        os.makedirs(os.path.dirname(target), exist_ok=True)
        with open(target, 'wb') as handle:
            handle.write(data)

    def resolve(self, name):
        """The ordinary file a name leads to, also through folders that are links."""
        for _ in range(40):
            if name in self.files:
                return name
            parts = name.split('/')
            for count in range(len(parts), 0, -1):
                link = self.links.get('/'.join(parts[:count]))
                if link is not None:
                    name = self.merged(posixpath.join(link, *parts[count:]))
                    break
            else:
                return None
        return None

    def follow_links(self):
        for name in sorted(self.links):
            file = self.resolve(name)
            if file is not None and not os.path.exists(os.path.join(self.root, name)):
                with open(os.path.join(self.root, file), 'rb') as handle:
                    self.write(name, handle.read())
        # What the alternatives system of Debian would link.
        for library in ('blas', 'lapack'):
            name = 'usr/lib/x86_64-linux-gnu/lib%s.so.3' % library
            file = self.resolve('usr/lib/x86_64-linux-gnu/%s/lib%s.so.3' % (library, library))
            self.links[name] = '/' + file
            with open(os.path.join(self.root, file), 'rb') as handle:
                self.write(name, handle.read())


def quoted(text):
    return '"%s"' % text.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n')


def write_list(path, date, entries, settings):
    with open(path, 'w') as handle:
        handle.write('{\n    Version = %s;\n    Settings = {\n' % quoted(date))
        for name in sorted(settings):
            handle.write('        %s = %s;\n' % (quoted(name), quoted(settings[name])))
        handle.write('    };\n    Packages = (\n')
        for index, entry in enumerate(entries):
            handle.write('        {\n            URL = %s;\n            SHA256 = "%s";\n            Size = %s;\n'
                         % (quoted(entry['URL']), entry['SHA256'], entry['Size']))
            same = sorted(name for name, member in entry['Files'].items() if name == member)
            others = sorted((name, member) for name, member in entry['Files'].items() if name != member)
            handle.write('            Files = (\n%s\n            );\n'
                         % ',\n'.join('                ' + quoted(name) for name in same))
            handle.write('            Links = {\n')
            for name, member in others:
                handle.write('                %s = %s;\n' % (quoted(name), quoted(member)))
            handle.write('            };\n        }%s\n' % (',' if index + 1 < len(entries) else ''))
        handle.write('    );\n}\n')


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    for name in ('date', 'packages', 'left-out', 'wine', 'cache', 'output', 'list'):
        parser.add_argument('--' + name, required=True)
    options = parser.parse_args()
    root = os.path.join(options.cache, 'root')
    for path in (root, options.output):
        if os.path.exists(path):
            sys.exit(path + ' exists already')
    os.makedirs(os.path.join(options.cache, 'packages'), exist_ok=True)
    index = read_packages(options.date, options.cache)
    with open(options.packages) as handle:
        names = handle.read().split()
    addresses = {name: ARCHIVE + options.date + '/' + index[name]['Filename'] for name in names}
    paths = {name: os.path.join(options.cache, 'packages', name + '_' + index[name]['SHA256'][:16]) for name in names}
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        list(pool.map(lambda name: fetch(addresses[name], paths[name], index[name]['SHA256']), names))
    contents = Contents(root)
    for name in names:
        contents.add(name, paths[name])
    contents.follow_links()

    module = collector_module()
    # The ones without UTF-8 are of no use, see -[BTPrefix environmentWithBase:].
    module.DATA += sorted({os.path.dirname(name) for name in list(contents.files) + list(contents.links)
                           if name.startswith(LOCALES) and '.utf8' in name.split('/')[3]})
    with open(os.path.join(root, contents.resolve('usr/' + module.LOADER)), 'rb') as handle:
        contents.write(module.LOADER, handle.read())
    collector = module.Collector(argparse.Namespace(root=[root], output=options.output, left_out=options.left_out))
    collector.collect(options.wine)
    os.symlink('usr/lib', os.path.join(options.output, 'lib'))
    if collector.missing:
        sys.exit('\n'.join('missing: %s, needed by %s' % (name, ', '.join(sorted(users)[:4]))
                           for name, users in sorted(collector.missing.items())))

    files, settings, kept = {name: {} for name in names}, {}, {}
    for folder, _, found in os.walk(options.output):
        for name in found:
            relative = os.path.relpath(os.path.join(folder, name), options.output)
            file = contents.resolve(contents.merged(relative))
            if file is None:
                with open(os.path.join(folder, name)) as handle:
                    settings[relative] = handle.read()
            else:
                package, member = contents.files[file]
                files[package][relative] = member
                # The languages have the same contents under many names.
                first = kept.setdefault(file, os.path.join(folder, name))
                if first != os.path.join(folder, name):
                    os.remove(os.path.join(folder, name))
                    os.link(first, os.path.join(folder, name))
    unused = [name for name in names if not files[name]]
    if unused:
        sys.exit('not needed: ' + ' '.join(unused))
    write_list(options.list, options.date[:8], [{
        'URL': addresses[name], 'SHA256': index[name]['SHA256'], 'Size': index[name]['Size'], 'Files': files[name],
    } for name in names], settings)
    print('%d packages, %d files, settings: %s' % (len(names), sum(len(f) for f in files.values()), ' '.join(sorted(settings))))
    return 0


if __name__ == '__main__':
    sys.exit(main())
