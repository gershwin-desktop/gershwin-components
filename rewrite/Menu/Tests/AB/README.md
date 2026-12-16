# The A/B suite (R0.5)

Runs scenarios against a Menu binary and compares two binaries. Every
scenario gets a private desktop session of its own (`session.sh`: dummy Xorg
on display :243, D-Bus, window manager, one Menu with its inspector), so no
scenario sees what the one before left (QUIRKS S02 shows why that matters).
The stand-in programs come from `../Clients` (`gmake` there, and `gmake` here
for `menu-inspect`).

Needs only what the system has: a POSIX shell, `xdotool`, `xprop`, libX11
and the GNUstep tools. No Python, jq, ffmpeg or ImageMagick.

## Running

    sh ab.sh list
    sh ab.sh run [--old|--new] BINARY OUTDIR [scenario...]
    sh ab.sh compare OLD_BINARY NEW_BINARY [scenario...]

With no scenario names, all of `scenarios/` run. `AB_DISPLAY` (default 243),
`AB_ROOT` (default /tmp/ab-session), `AB_TIMEOUT` (seconds per scenario,
default 180) and `AB_KEEP=1` (keep the result directory of `compare`) are
the only settings. The display must be free: the script refuses to start on
one in use.

`run` writes `OUTDIR/SCENARIO/` with `STEP.tree`, `STEP.ppm`, `STEP.time`,
`steps`, `notes`, `expects`, `verdicts`, `status` and the logs (`scenario.log`,
`menu.log`, `session.log`, `client-N.log`), and prints the outcome of each
`expect`.

`compare` runs both binaries (old first) into a scratch directory and prints,
per scenario and step, one of

    SCENARIO STEP: same (old 1234 ms, new 1250 ms)
    SCENARIO STEP: tree differs: line 12: "A" against "B" (old ..., new ...)
    SCENARIO STEP: pixels differ: 236 pixels differ, the first at x=.. (old ..., new ...)
    SCENARIO STEP: differs (known bug S03): tree differs: ... (old ..., new ...)

then the outcome of every `expect` on both sides, and a summary line. Times
are reported, never compared. The tree is exact (keys sorted, no times,
pids, window ids or status items); the pixels are the bar's own part of the
screen (from the left edge to the status items) at device scale 1, exact.

## Expects and known bugs

The rewrite must not reproduce bugs of the old Menu. Besides comparing, a
scenario states what the user needs with `expect NAME COMMAND...`. A scenario
that covers a known bug of the old Menu says `bug ID` (a QUIRKS id such as
S03). The outcome depends on the side:

| `expect` | old Menu | new Menu |
| --- | --- | --- |
| holds, no bug mark | ok | ok |
| fails, no bug mark | FAIL | FAIL |
| fails, scenario marked `bug ID` | XFAIL | FAIL |
| holds, scenario marked `bug ID` | XPASS (the bug may be gone: drop the mark) | ok |

A step of a marked scenario that differs between old and new is reported as
`differs (known bug ID)`, as long as the new side passes its expects.
Exit status: nonzero for any FAIL, a scenario that did not complete, or a
difference no known bug explains. XFAIL and XPASS never change it.

With the installed Menu on both sides every expect holds (a failing one is a
FAIL on both sides).

## Writing a scenario

A scenario is `scenarios/NAME.sh`, a few lines. It starts with a comment
naming the QUIRKS rows it covers, then:

    . "$(dirname "$0")/../lib.sh"
    bug S99                                  # only for a known bug (an example id)
    record start
    client gs-client                          # sets CLIENT_PID, CLIENT_WIN
    activate_until "$CLIENT_PID" windowMenus
    wait_title File
    record shown
    expect "the bar offers a Quit" has_title "Quit gs-client"

No scenario carries a bug mark today: S02 to S05 are fixed in the old Menu
(S03 was the stand-in's fault), so their expects are plain and must hold on
both sides. The mark and its XFAIL/XPASS handling stay for the next bug a
stand-in shows.

`lib.sh` provides:

- `client NAME ARGS...` starts a stand-in (`gs-client`, `nomenu-client`,
  `dbusmenu-client`), waits for its window, and stops it when the scenario
  ends. (TERM, then KILL after 5 s: a GNUstep program now and then ignores
  TERM, QUIRKS S08). `stop_client PID` ends one earlier. `client_line KEY` reads a value
  the last client printed (`dialog`).
- `activate PID`, `activate_window WINDOW`, `focus_until WINDOW STATE`,
  `activate_until PID STATE`: bring a window forward; the `_until` forms
  repeat until the bar shows STATE for it.
- `settle`: waits until the inspector's event index has not moved for 300 ms
  (at most 10 s).
- `record STEP`: settles, then writes `STEP.tree`, `STEP.ppm` and the time
  since the scenario began. Name the first step `start` (the bar with no
  program).
- `note TEXT`: a line in the result (waits that time out add one).
- `expect NAME COMMAND...` and `bug ID`, see above.
- Waiting and asking: `wait_for SECONDS COMMAND...`, `wait_shows STATE`,
  `wait_title TITLE`, `is_shows`, `has_title`, `in_menu MENU ITEM`,
  `is_disabled`, `bar_window_is`, `alive PID`, `states_after_first STATE`.

Make a record wait for the condition that tells the state is final (a title
appeared, the bar reached a state), never a longer `sleep`. Scenarios touch
the display only through `menu-inspect` and `xdotool`, and never move the
pointer, so the bar's pixels stay the same.

`menu-inspect` has three commands for this (besides `snapshot`, `events` and
`now`): `tree` (the comparable state and menu tree), `grab FILE` (the bar as
a binary PPM) and `same A B` (exit 0 when two tree files or two PPM files are
equal, else the first difference). `outline` prints the menu titles one per
line, indented by level, for `grep` and `awk`.

## Stability

No scenario is known to be unstable with the current stand-ins and Menu
(three runs of `compare` with one Menu on both sides: every step `same`).
What was found while making it so, and is handled in `lib.sh`:

- `gs-slow-menu`: activating the stalled program's window every 100 ms made
  Menu give up on it (the window stayed without menus until a later
  focus). `focus_until` therefore asks once and again only after 2 s.
- `gs-windowless`: Menu shows the application menus before the window
  exists and after it closed; the scenario waits for the window to go.
- `gs-crash`: how long the dead program's menus stay depends on the Menu
  build (27 s with an older installed Menu, about 1.2 s now); the expect
  is the 2 s bound.
- The pointer is never moved and polling is 5 times a second at most; a
  poll is a Distributed Objects lookup in a lock directory shared with the
  programs under test.

A scenario whose outcome depends on a race says so in its first comment.
