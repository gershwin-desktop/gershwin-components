# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# barriers.py LOADER-FOLDER
#
# What the loader keeps is written under a turn that is made odd first. On
# aarch64 the processor may let the stores that follow become visible before
# that one, unless a full barrier stands between them. No run on one computer
# shows whether it does, so this reads the code the compiler makes for aarch64:
# in keep nothing may be stored after the turn was taken before a barrier.

import re
import subprocess
import sys

FUNCTIONS = ["keep"]
STORES = re.compile(r"^(str|strb|strh|stur|sturb|sturh|stp|stlr)\b")


def main():
    folder = sys.argv[1]
    result = subprocess.run(
        ["clang", "--target=aarch64-linux-gnu", "-march=armv8-a", "-std=gnu99", "-O1", "-ffreestanding",
         "-fno-builtin", "-S", "-o", "-", folder + "/layers.c"], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if result.returncode != 0:
        print("FAILED clang cannot make aarch64 code: %s" % result.stderr.decode()[-300:])
        return 1
    lines = [line.split("//")[0].strip() for line in result.stdout.decode().split("\n")]
    failed = 0
    for name in FUNCTIONS:
        if name + ":" not in lines:
            print("FAILED %s is not a function of its own" % name)
            failed = 1
            continue
        body = lines[lines.index(name + ":") + 1:]
        body = body[:next(i for i, line in enumerate(body) if line.startswith(".size"))]
        taken = [i for i, line in enumerate(body) if re.match(r"^st(l)?xr\b", line)]
        if not taken:
            print("FAILED %s takes no turn" % name)
            failed = 1
            continue
        after = [line for line in body[taken[-1] + 1:] if line.startswith("dmb") or STORES.match(line)]
        if after and after[0].startswith("dmb"):
            print("ok     %s: a barrier follows the taking of the turn" % name)
        else:
            print("FAILED %s: %s follows the taking of the turn without a barrier" % (name, after[:1]))
            failed = 1
    return failed


sys.exit(main())
