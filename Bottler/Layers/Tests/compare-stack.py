# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# compare-stack.py LOADER WORK-FOLDER [SEED [COUNT]]
#
# Does the same random file operations in a stack of three layers and in an
# ordinary folder with the same contents. Every result, and in the end every
# file, must be the same, and the lower layers must not have changed.
#
# Lists the loader has to refuse are tried after that.

import os
import random
import shutil
import stat
import subprocess
import sys

NAMES = ["a", "b", "C", "d.txt", "long name"]
KINDS = 26


def show(path):
    """All below path: names, kinds, permissions, contents, times of files."""
    found = {}
    for folder, folders, files in os.walk(path):
        for name in folders + files:
            full = os.path.join(folder, name)
            info = os.lstat(full)
            entry = [stat.S_IFMT(info.st_mode)]
            if stat.S_ISLNK(info.st_mode):
                entry.append(os.readlink(full))
            else:
                entry.append(stat.S_IMODE(info.st_mode))
            if stat.S_ISREG(info.st_mode):
                with open(full, "rb") as f:
                    entry.append(f.read())
                entry.append(info.st_mtime_ns if info.st_mtime_ns < 10**18 else "new")
            found[os.path.relpath(full, path)] = entry
    return found


def raw(path):
    """A layer with everything the checks of the kernel would show."""
    found = []
    for folder, folders, files in os.walk(path):
        for name in ["."] + folders + files:
            full = os.path.join(folder, name)
            info = os.lstat(full)
            data = b""
            if stat.S_ISREG(info.st_mode):
                with open(full, "rb") as f:
                    data = f.read()
            found.append((full, info.st_mode, info.st_mtime_ns, info.st_ino, data))
    return sorted(found)


def random_path(rng):
    return "/".join(rng.choice(NAMES) for _ in range(rng.randint(1, 3)))


def fill(rng, path):
    for _ in range(25):
        full = os.path.join(path, random_path(rng))
        try:
            os.makedirs(os.path.dirname(full), exist_ok=True)
            kind = rng.random()
            if kind < 0.6:
                with open(full, "x") as f:
                    f.write(str(rng.random()))
                os.chmod(full, rng.choice([0o644, 0o600, 0o755, 0o444]))
                os.utime(full, (10**8, 10**8 + rng.randint(0, 9)))
            elif kind < 0.8:
                os.mkdir(full)
            else:
                os.symlink(rng.choice(["../", ""]) + rng.choice(NAMES), full)
        except OSError:
            pass


def merge(layers, target):
    """What the stack has to look like, made without the loader."""
    os.mkdir(target)
    for layer in reversed(layers):
        for folder, folders, files in os.walk(layer):
            rel = os.path.relpath(folder, layer)
            for name in folders + files:
                source = os.path.join(folder, name)
                goal = os.path.normpath(os.path.join(target, rel, name))
                is_folder = os.path.isdir(source) and not os.path.islink(source)
                if os.path.lexists(goal):
                    if is_folder and os.path.isdir(goal) and not os.path.islink(goal):
                        continue
                    if os.path.isdir(goal) and not os.path.islink(goal):
                        shutil.rmtree(goal)
                    else:
                        os.remove(goal)
                if is_folder:
                    os.mkdir(goal)
                elif os.path.islink(source):
                    os.symlink(os.readlink(source), goal)
                else:
                    shutil.copy2(source, goal)


def operate(rng, root):
    p, q = random_path(rng), random_path(rng)
    a, b = os.path.join(root, p), os.path.join(root, q)
    kind = rng.randrange(KINDS)
    text = str(rng.random())
    try:
        if kind < 3:
            with open(a, "w") as f:
                f.write(text)
        elif kind == 3:
            with open(a, "a") as f:
                f.write(text)
        elif kind == 4:
            with open(a, "x") as f:
                f.write(text)
        elif kind == 5:
            with open(a, "r+") as f:
                f.write("x")
                f.seek(0)
                return f.read()
        elif kind == 6:
            os.mkdir(a)
        elif kind == 7:
            os.rmdir(a)
        elif kind in (8, 9):
            os.unlink(a)
        elif kind in (10, 11, 12):
            os.rename(a, b)
        elif kind == 13:
            os.symlink(rng.choice(NAMES), a)
        elif kind == 14:
            os.link(a, b)
        elif kind == 15:
            os.chmod(a, rng.choice([0o744, 0o700, 0o755]))
        elif kind == 16:
            fd = os.open(a, os.O_RDONLY)
            try:
                os.fchmod(fd, rng.choice([0o744, 0o700, 0o755]))
                os.utime(fd, (5 * 10**8, 5 * 10**8))
            finally:
                os.close(fd)
        elif kind == 17:
            os.truncate(a, rng.randint(0, 5))
        elif kind == 18:
            os.utime(a, (3 * 10**8, 3 * 10**8), follow_symlinks=rng.random() < 0.5)
        elif kind == 19:
            return sorted(os.listdir(a))
        elif kind == 20:
            here = os.getcwd()
            os.chdir(a)
            try:
                return [os.path.relpath(os.getcwd(), root), sorted(os.listdir("..")), os.path.exists(q)]
            finally:
                os.chdir(here)
        elif kind == 21:
            # up again from a folder, by several steps at once
            up = p + "/.." * rng.randint(1, p.count("/") + 1)
            winding = os.path.join(root, up, q)
            return [os.path.exists(a + "/"), os.path.exists(a + "/."), os.path.exists(winding),
                    sorted(os.listdir(os.path.join(root, up)))]
        elif kind == 22:
            # a folder cannot be cut short, the stack itself neither
            os.truncate(rng.choice([a, root, root + "/."]), rng.randint(0, 5))
        elif kind in (23, 24):
            # ways to the stack that are not written like its name
            around, stack = os.path.split(root)
            way = rng.choice([around + "/./" + stack, around + "//" + stack, around + "/../"
                              + os.path.basename(around) + "/" + stack, "../" + os.path.basename(around) + "/" + stack,
                              "./" + stack + "/../" + stack])
            name = way + "/" + p + rng.choice(["/..", "/.", "/../" + q, "/./" + q, ""])
            here = os.getcwd()
            os.chdir(around)
            try:
                found = []
                for look in (os.lstat, os.stat, os.listdir, os.readlink):
                    try:
                        answer = look(name)
                        found.append(sorted(answer) if isinstance(answer, list) else
                                     answer if isinstance(answer, str) else stat.S_IFMT(answer.st_mode))
                    except OSError as error:
                        found.append("error %d" % error.errno)
                return found
            finally:
                os.chdir(here)
        else:
            fd = os.open(os.path.dirname(a), os.O_RDONLY | os.O_DIRECTORY)
            try:
                with open(os.open(p.split("/")[-1], os.O_RDONLY, dir_fd=fd)) as f:
                    return f.read()
            finally:
                os.close(fd)
    except OSError as error:
        return "error %d" % error.errno
    return "ok"


def inside(seed, count, work):
    one, two = random.Random(seed), random.Random(seed)
    for number in range(count):
        state = one.getstate()
        r = operate(one, work + "/one/stack")
        s = operate(two, work + "/two/stack")
        two.setstate(one.getstate())
        if r != s:
            again = random.Random()
            again.setstate(state)
            p, q = random_path(again), random_path(again)
            print("seed %d, operation %d, kind %d, %s, %s: stack %r, folder %r"
                  % (seed, number, again.randrange(KINDS), p, q, r, s))
            return 1
        if number % 20 == 0 or number == count - 1:
            r, s = show(work + "/one/stack"), show(work + "/two/stack")
            for name in sorted(set(r) | set(s)):
                if r.get(name) != s.get(name):
                    again = random.Random()
                    again.setstate(state)
                    print("seed %d, after operation %d, %s: stack %r, folder %r"
                          % (seed, number, name, r.get(name), s.get(name)))
                    return 1
    return 0


def refuses(loader, work, text):
    """Whether the loader ends with a message instead of using such a list."""
    with open(work + "/refused.conf", "w") as f:
        f.write(text)
    result = subprocess.run([loader, "/bin/true"], env={"LAYERED_FOLDERS": work + "/refused.conf"},
                            stderr=subprocess.PIPE)
    return result.returncode == 127 and b"loader: " in result.stderr


def main():
    if sys.argv[1] == "inside":
        return inside(int(sys.argv[2]), int(sys.argv[3]), sys.argv[4])
    loader, work = sys.argv[1], os.path.abspath(sys.argv[2])
    seed = int(sys.argv[3]) if len(sys.argv) > 3 else 1
    count = int(sys.argv[4]) if len(sys.argv) > 4 else 400
    os.mkdir(work)
    # Links may lead out of the folder: each has a surrounding of its own.
    os.mkdir(work + "/one")
    os.mkdir(work + "/two")
    rng = random.Random(seed)
    layers = [work + "/changes", work + "/upper", work + "/lower"]
    for layer in layers + [work + "/one/stack"]:
        os.mkdir(layer)
    for layer in layers[1:]:
        fill(rng, layer)
    merge(layers, work + "/two/stack")
    with open(work + "/layers.conf", "w") as f:
        f.write("root /\nprograms /usr\nfolder %s/one/stack\n" % work)
        f.write("".join("layer %s\n" % layer for layer in layers))
    before = [raw(layer) for layer in layers[1:]]
    result = subprocess.run(
        [loader, sys.executable, "-I", os.path.abspath(__file__), "inside", str(seed), str(count), work],
        env={"LAYERED_FOLDERS": work + "/layers.conf", "PATH": "/usr/bin", "LC_ALL": "C.UTF-8"})
    if before != [raw(layer) for layer in layers[1:]]:
        print("seed %d: a lower layer has changed" % seed)
        return 1
    if result.returncode != 0:
        return result.returncode
    # What one folder never changes, another must not change: what the layers
    # below the first one said is kept.
    start = "root /\nprograms /usr\nfolder %s/one/stack\n" % work
    for text in ("layer %s\nlayer %s\nfolder %s/one/other\nlayer %s\n" % (layers[0], layers[1], work, layers[1]),
                 "layer %s\nlayer %s\nfolder %s/one/other\nlayer %s/a\n" % (layers[0], layers[1], work, layers[1])):
        if not refuses(loader, work, start + text):
            print("seed %d: a layer that one folder changes and another only reads was not refused" % seed)
            return 1
    return 0


sys.exit(main())
