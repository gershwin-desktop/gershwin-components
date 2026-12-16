# Brief for agents working on the Menu rewrite

Read `PLAN.md` in this directory first. You get one task card from
`TASKS.md`; do exactly that card. The old Menu in `Menu/` is the reference:
change it only when your card says so, and then only test code or a fix
that comes with its own test.

## Rules (from AGENTS.md and the project owner, all binding)

- Objective-C with ARC (`-fobjc-arc`, `-fobjc-runtime=gnustep-2.0`) built
  with GNUstep makefiles. Braces on every `if`/`for`/`while` body. Comments
  say why, not what. US English. No em dashes, plain `-` only. ASCII only in
  code, comments and commit messages.
- Never write the names of other vendors' operating systems or their
  products in code, comments, commit messages or UI text. Describe the
  behavior instead ("the classic desktop", "global menu bar").
- Never use or install DejaVu fonts; tests use the fonts of a Gershwin
  session (`/System/Library/Fonts`, `FONTCONFIG_FILE=/System/Library/Preferences/fonts.conf`).
- No new dependencies beyond what the system already has.
- New files start with:
  ```
  /*
   * Copyright (c) 2026 Simon Peter
   *
   * SPDX-License-Identifier: BSD-2-Clause
   */
  ```
- Zero compiler warnings.
- Builds: `-j4` at most, and at most two builds running at the same time
  across all agents. Never install to the LOCAL domain; installs go to
  SYSTEM (`GNUSTEP_INSTALLATION_DOMAIN=SYSTEM`).
- Unit tests use ObjectTesting (`#import "Testing.h"`, `START_SET`, `PASS`,
  `END_SET`). A test file needs at least one string literal `@"..."` longer
  than eight characters. In `Menu/Tests/Unit` never run `gnustep-tests`: it
  overwrites the hand-written GNUmakefile. Use `gmake`, then `./obj/t_*`.
- Never put a person's name, email address or domain into code, tests or
  commit messages, apart from the file header above.
- Do not commit. Do not push. Leave your changes in the working tree and
  report what you changed; the lead reviews, reruns your commands and
  commits.
- Stop only processes you started, by their pid.
- Licenses: never copy code from GPL projects (GNUMail, rtpmidid,
  gershwin-systempreferences) or from libs-base/libs-gui/libs-back (LGPL,
  read only). Never touch the gershwin-workspace repository.

## Where things run

The development machine is a Debian chroot at `/gershwin` with the whole
Gershwin stack in `/System`. Run commands in it with
`gershwin "command"`; the chroot's `/tmp` is `/gershwin/tmp` outside.

- Build tree: copy changed files into `/gershwin/tmp/wa/gc/<same path>`
  (a copy of the repository) and build there:
  `gershwin "cd /tmp/wa/gc/Menu && gmake -j4 2>&1 | grep -E 'warning|error'"`.
- Unit tests of Menu: `gershwin "cd /tmp/wa/gc/Menu/Tests/Unit && gmake -j4 && ./obj/t_Name"`;
  GUI tests need `DISPLAY` set to a private X server (`Tests/run-unit.sh`
  starts one: `gershwin "cd /tmp/wa/gc && sh Tests/run-unit.sh Menu/Tests/Unit"`).
- A display for live checks: `:274`, started by `bash /tmp/wa/start.sh`
  (Xorg, D-Bus, WindowManager) inside the chroot; environment in
  `/tmp/wa/env.sh`. `xdotool`, `xprop` and `ffmpeg -f x11grab` work only
  inside the chroot.
- Do not stop or restart the Menu running on `:274` unless the card says
  so; another agent may be using the display.

## How to report

End with: what you changed (paths), the exact commands you ran and their
results (pass/fail counts, warnings), anything you could not do and why,
and open questions. Do not claim a test passes unless you ran it.

## Task card template (TASKS.md)

```
### Rx.y Title
Goal:      one sentence.
Read:      files and QUIRKS rows.
Produce:   files to create or change.
Done when: commands that prove it, with expected results.
Do not:    what to leave alone.
```
