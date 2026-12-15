#!/usr/bin/env python3
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# Finds the application icon and a screenshot of each Build catalog entry in
# its repository and prints Name -> {"IconURL": ..., "ScreenshotURL": ...}
# as JSON (raw URLs), for those keys of Catalog.plist.
# The icon is the one the app's Info.plist names (ApplicationIcon,
# CFBundleIconFile, NSIcon), else its makefile (*_APPLICATION_ICON), else an
# image named after the app. Only PNG and TIFF count: AppGarden decodes those.
# Repositories are cloned without file contents (--filter=blob:none), and
# only the files read are fetched.
#
# A screenshot is a PNG or JPEG in a screenshot(s) folder or named
# screenshot, else the first such image the README shows from the repository.
#
# Usage: catalog-assets.py Catalog.plist WORKDIR [--write] [--refresh] [--only NAME...]
#   Without --write it prints what it found as JSON. With --write it adds
#   IconURL and ScreenshotURL to the entries that lack them (all entries
#   with --refresh), keeps every other key and the file's layout, and lists
#   the entries that still have no Category. --only limits it to the named
#   entries. WORKDIR keeps the clones, so a second run fetches little.

import json, os, plistlib, re, subprocess, sys
from urllib.parse import quote
from concurrent.futures import ThreadPoolExecutor

IMAGE_EXTS = ('.png', '.tiff', '.tif')

def git(repo_dir, *args):
    return subprocess.run(['git', '-C', repo_dir] + list(args), capture_output=True,
                          text=True, timeout=120).stdout

def show(repo_dir, path):
    r = subprocess.run(['git', '-C', repo_dir, 'show', 'HEAD:' + path], capture_output=True,
                       timeout=120)
    return r.stdout.decode('utf-8', 'replace') if r.returncode == 0 else ''

def plain(text):
    return re.sub(r'[^a-z0-9]', '', text.lower())

def icon_names(repo_dir, files, makefile_dir, app_key):
    """The icon names the program declares: its Info.plist first, which is
    what the desktop itself shows, then its makefile. In a repository of
    several programs the files named after this one come first."""
    names = []
    plists = [f for f in files if re.search(r'Info(-gnustep)?\.plist$', f)]
    plists.sort(key=lambda f: (not plain(os.path.basename(f)).startswith(app_key),
                               not f.startswith(makefile_dir), f.count('/'), f))
    for pl in plists[:4]:
        text = show(repo_dir, pl)
        # Commented lines and the document types' icons are not the
        # program's icon.
        text = '\n'.join(l for l in text.splitlines() if not l.strip().startswith('//'))
        text = re.sub(r'NSTypes\s*=\s*\((.|\n)*?\)\s*;', '', text)
        text = re.sub(r'<key>(NSTypes|CFBundleDocumentTypes)</key>\s*<array>(.|\n)*?</array>', '', text)
        for key in ('ApplicationIcon', 'CFBundleIconFile', 'NSIcon'):
            for m in re.finditer(key + r'\s*=\s*"?([^";\s]+)"?\s*;', text):
                names.append((os.path.dirname(pl), m.group(1)))
            for m in re.finditer(r'<key>' + key + r'</key>\s*<string>([^<]+)</string>', text):
                names.append((os.path.dirname(pl), m.group(1)))
    makefiles = [f for f in files if os.path.basename(f) in ('GNUmakefile', 'GNUmakefile.in', 'Makefile')]
    makefiles.sort(key=lambda f: (not plain(os.path.dirname(f)).endswith(app_key),
                                  not f.startswith(makefile_dir), f.count('/'), f))
    for mf in makefiles[:6]:
        for m in re.finditer(r'_APPLICATION_ICON\s*[+:]?=\s*(\S+)', show(repo_dir, mf)):
            names.append((os.path.dirname(mf), m.group(1)))
    return [(d, n) for d, n in names if '$' not in n and '(' not in n]

def find_icon(entry, workdir):
    name, url = entry['Name'], entry['GitURL']
    parts = url.rstrip('/').removesuffix('.git').split('/')
    owner, repo = parts[3], parts[4]
    repo_dir = os.path.join(workdir, owner + '__' + repo)
    if not os.path.isdir(repo_dir):
        args = ['git', 'clone', '-q', '--depth', '1', '--filter=blob:none', '--no-checkout']
        if entry.get('Branch'):
            args += ['--branch', entry['Branch']]
        subprocess.run(args + [url, repo_dir], capture_output=True, timeout=300)
    if not os.path.isdir(repo_dir):
        return name, {}
    branch = git(repo_dir, 'rev-parse', '--abbrev-ref', 'HEAD').strip()
    files = git(repo_dir, 'ls-tree', '-r', '--name-only', 'HEAD').splitlines()
    makefile_dir = os.path.dirname(entry.get('MakefilePath', '') or '')
    # In a repository of several programs only the program's own folder
    # counts, so an app never gets a neighbour's icon.
    # Screenshots, documentation and plug-ins hold pictures, not the icon.
    images = [f for f in files if f.lower().endswith(IMAGE_EXTS) and f.startswith(makefile_dir)
              and not re.search(r'(^|/)(screenshots?|docs?|figures|plug-?ins|tests?|help)/', f, re.I)
              and not re.search(r'help/', f, re.I)
              and not re.search(r'\.(gorm|nib)/', f, re.I)]
    files = [f for f in files if f.startswith(makefile_dir)]

    def best(candidates):
        candidates.sort(key=lambda f: (not f.startswith(makefile_dir), not f.lower().endswith('.png'), f.count('/'), f))
        return candidates[0] if candidates else None

    def stem(path):
        base = os.path.basename(path).lower()
        for ext in IMAGE_EXTS + ('.app',):
            if base.endswith(ext):
                base = base[:-len(ext)]
        return re.sub(r'[^a-z0-9]', '', base)

    app_key = plain(name.split(' (')[0])
    chosen = None
    for where, icon in icon_names(repo_dir, files, makefile_dir, app_key):
        # The file exactly as declared, relative to the file declaring it,
        # else the same name anywhere, the declared kind of image first.
        exact = [os.path.normpath(os.path.join(where, icon + ext)) for ext in ('',) + IMAGE_EXTS]
        exact = [f for f in exact if f in images]
        if exact:
            chosen = exact[0]
            break
        same = [f for f in images if stem(f) == stem(icon)]
        if same:
            declared = [f for f in same if os.path.splitext(icon)[1]
                        and f.lower().endswith(os.path.splitext(icon)[1].lower())]
            chosen = best(declared or same)
            break
    if not chosen:
        # Nothing declared: an image named after the program.
        wanted = {app_key, plain(repo)}
        for w in list(wanted):
            wanted.add(w + 'icon')
            wanted.add(w + 'app')
        chosen = best([f for f in images if stem(f) in wanted])
    raw = 'https://raw.githubusercontent.com/%s/%s/%s/' % (owner, repo, quote(branch, safe=''))
    result = {}
    # Paths are percent-encoded, so a file name with spaces or other
    # characters still makes a URL every client accepts.
    if chosen:
        result['IconURL'] = raw + quote(chosen, safe='/')
    shot = find_screenshot(repo_dir, files, name, chosen)
    if shot:
        result['ScreenshotURL'] = raw + quote(shot, safe='/')
    return name, result

def find_screenshot(repo_dir, files, name, icon):
    # Never the icon, nor anything named like one.
    pictures = [f for f in files if f.lower().endswith(('.png', '.jpg', '.jpeg'))
                and f != icon and 'icon' not in os.path.basename(f).lower()
                and (icon is None or os.path.dirname(f) != os.path.dirname(icon)
                     or not plain(os.path.basename(f)).startswith(plain(name.split(' (')[0])))]
    named = [f for f in pictures if re.search(r'(^|/)screen-?shots?|screen-?shots?[^/]*$', f, re.I)
             and not re.search(r'screenshot', name, re.I) or re.search(r'(^|/)screen-?shots?/', f, re.I)]
    if named:
        # The one named after the program first, then the shallowest.
        key = re.sub(r'[^a-z0-9]', '', name.split(' (')[0].lower())
        named.sort(key=lambda f: (key not in re.sub(r'[^a-z0-9]', '', f.lower()), f.count('/'), f))
        return named[0]
    readmes = [f for f in files if re.match(r'readme(\.md|\.markdown)?$', os.path.basename(f), re.I)]
    readmes.sort(key=lambda f: f.count('/'))
    for readme in readmes[:1]:
        text = show(repo_dir, readme)
        base = os.path.dirname(readme)
        for m in re.finditer(r'!\[[^\]]*\]\(([^)\s]+)|<img[^>]+src="([^"]+)"', text):
            ref = (m.group(1) or m.group(2)).split('?')[0]
            if ref.startswith('http'):
                mm = re.search(r'github\.com/[^/]+/[^/]+/(?:raw|blob)/[^/]+/(.+)$', ref)
                ref = mm.group(1) if mm else None
            if not ref:
                continue
            path = os.path.normpath(os.path.join(base, ref.lstrip('./'))) if not ref.startswith('/') else ref.lstrip('/')
            if path in pictures:
                return path
    return None

def main():
    import argparse
    parser = argparse.ArgumentParser()
    parser.add_argument('catalog')
    parser.add_argument('workdir')
    parser.add_argument('--write', action='store_true')
    parser.add_argument('--refresh', action='store_true')
    parser.add_argument('--only', nargs='*')
    args = parser.parse_args()

    entries = plistlib.load(open(args.catalog, 'rb'))
    os.makedirs(args.workdir, exist_ok=True)
    todo = [e for e in entries
            if (not args.only or e['Name'] in args.only)
            and (args.refresh or not args.write or 'IconURL' not in e or 'ScreenshotURL' not in e)]
    with ThreadPoolExecutor(max_workers=6) as pool:
        found = dict(pool.map(lambda e: find_icon(e, args.workdir), todo))
    if not args.write:
        json.dump(found, sys.stdout, indent=1, sort_keys=True)
        print()
        return

    updated = []
    for e in entries:
        assets = found.get(e['Name'])
        if assets is None:
            updated.append(e)
            continue
        if args.refresh:
            e.pop('IconURL', None)
            e.pop('ScreenshotURL', None)
        # Keys in one order: the found ones right after Description (and
        # Category), so every entry reads the same.
        out = {}
        for k, v in e.items():
            if k in ('IconURL', 'ScreenshotURL'):
                continue
            out[k] = v
        merged = dict(assets)
        merged.update({k: e[k] for k in ('IconURL', 'ScreenshotURL') if k in e})
        ordered = {}
        anchor = 'Category' if 'Category' in out else 'Description'
        for k, v in out.items():
            ordered[k] = v
            if k == anchor:
                for key in ('IconURL', 'ScreenshotURL'):
                    if key in merged:
                        ordered[key] = merged[key]
        updated.append(ordered)
    with open(args.catalog, 'wb') as f:
        plistlib.dump(updated, f, sort_keys=False)
    missing = [e['Name'] for e in updated if 'Category' not in e]
    print('icons: %d, screenshots: %d, entries: %d' % (
        sum('IconURL' in e for e in updated), sum('ScreenshotURL' in e for e in updated), len(updated)))
    if missing:
        print('no Category yet: ' + ', '.join(missing))

if __name__ == '__main__':
    main()
