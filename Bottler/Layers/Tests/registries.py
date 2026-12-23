#!/usr/bin/env python3
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
"""registries.py TOOL WORK-FOLDER BASE FULL...

Takes the registries in the Windows folders FULL apart against the one in BASE,
puts them together again, and compares with a reader of its own: same keys and
values, times aside. Each FULL is also taken as the application of the next one,
so that three layers are put together. Prints the slowest run each way.
"""

import os
import subprocess
import sys
import time

NAMES = ("system.reg", "user.reg", "userdef.reg")


def read(path):
    """every key that exists, with its values"""
    keys = {}
    values = None
    with open(path, encoding="utf-8", errors="surrogateescape", newline="\n") as f:
        text = f.read().replace("\\\n", "\0")
    for line in text.split("\n"):
        if line.startswith("["):
            parts = line[1:line.rindex("]")].lower().split("\\\\")
            for n in range(1, len(parts)):
                keys.setdefault("\\\\".join(parts[:n]), {})
            values = keys.setdefault("\\\\".join(parts), {})
        elif line.startswith(("#class", "#link")):
            values[line.split("=")[0]] = line
        elif line.startswith(("@", '"')) and values is not None:
            end = 1
            if line[0] == '"':
                while line[end] != '"':
                    end += 2 if line[end] == "\\" else 1
                end += 1
            assert line[end] == "=", line
            assert line[:end].lower() not in values, line
            values[line[:end].lower()] = line[end + 1:]
    return keys


def main():
    tool, work, base = sys.argv[1:4]
    slowest = {"difference": 0, "together": 0}
    checked = failed = largest = 0
    before = None

    def run(kind, *arguments):
        start = time.monotonic()
        subprocess.run([tool, kind, *arguments], check=True, stdout=subprocess.DEVNULL)
        slowest[kind] = max(slowest[kind], time.monotonic() - start)

    def compare(result, wanted):
        nonlocal failed, checked
        checked += 1
        if read(result) != read(wanted):
            failed += 1
            print("DIFFERENT", wanted)

    for folder in sys.argv[4:]:
        for name in NAMES:
            full = os.path.join(folder, name)
            lower = os.path.join(base, name)
            d, result = os.path.join(work, "d"), os.path.join(work, "result")
            run("difference", lower, full, d)
            largest = max(largest, os.path.getsize(d))
            run("together", result, lower, d)
            compare(result, full)
            if before:
                application = os.path.join(work, "application")
                personal = os.path.join(work, "personal")
                run("difference", lower, os.path.join(before, name), application)
                run("difference", os.path.join(before, name), full, personal)
                run("together", result, lower, application, personal)
                compare(result, full)
        before = folder
    print("%d registries put together, %d different; slowest: apart %.3f s, together %.3f s; largest difference %d bytes"
          % (checked, failed, slowest["difference"], slowest["together"], largest))
    return failed != 0


sys.exit(main())
