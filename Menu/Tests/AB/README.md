# The scenario suite

Runs scenarios against a Menu binary and checks what each one expects.
Every scenario gets a private desktop session of its own (`session.sh`:
dummy Xorg on display :243, D-Bus, window manager, one Menu with its
inspector), so no scenario sees what the one before left (QUIRKS S02 shows
why that matters). The stand-in programs come from `../Clients` (`gmake`
there, and `gmake` here for `menu-inspect`).

Needs only what the system has: a POSIX shell, `xdotool`, `xprop`, libX11
and the GNUstep tools. No Python, jq, ffmpeg or ImageMagick.

## Running

    sh ab.sh list [--real]
    sh ab.sh run [--real] BINARY OUTDIR [scenario...]

Menu starts without status items (`-GSMenuExtraEnabled '()'`: Menu reads
a list in the argument domain as the items of this run only, so the saved
visibility and order are not touched). Which items show and what they say
depends on the machine (battery, brightness and Bluetooth only where there
is hardware; the clock and the load change by themselves), so without
them the grab of a step and the titles found in it are the same on every
machine. `AB_EXTRAS=1` keeps them (`session.sh` reads it); `status-items`
turns them on itself after its first step.

With no scenario names, all of `scenarios/` run (the stand-in tier, what CI
runs); with `--real`, all of `real/` (the real-program tier, see below).
`AB_DISPLAY` (default 243), `AB_ROOT` (default /tmp/ab-session),
`AB_TIMEOUT` (seconds per scenario, default 180) and `AB_EXTRAS=1` (status
items on) are the only settings. The display must be free: the script
refuses to start on one in use.

`run` writes `OUTDIR/SCENARIO/` with `STEP.tree`, `STEP.ppm`, `STEP.time`,
`steps`, `notes`, `expects`, `verdicts`, `status` and the logs (`scenario.log`,
`menu.log`, `session.log`, `client-N.log`), and prints, per scenario,

    SCENARIO: ok NAME                  an expect that holds
    SCENARIO: FAIL NAME                an expect that does not
    SCENARIO: FAIL scenario did not complete (exit 1)
    SCENARIO: note: TEXT

then `run: N failed`. The exit status is nonzero for any FAIL. The records
of a step are there to look at when an expect fails: the tree is the bar's
state and menus (keys sorted, no times, pids, window ids or status items),
the PPM the bar's own part of the screen (from the left edge to the status
items) at device scale 1, the time the milliseconds since the scenario
began. Times are reported, never checked.

The late export scenarios note how many milliseconds after the program's
export the bar showed its menus, on the inspector's clock
(`menus_after_export`, from dbusmenu-client's `exported-at` line): the step
times are rounded to the 0.2 s polling.

## Expects

A scenario states what the user needs with `expect NAME COMMAND...`; the
command's exit status decides. Its first comment names the QUIRKS rows it
covers, the S rows among them the bugs it keeps from coming back (S04 in
`gs-crash`, S05 in `gs-file-first`, S25 in `gs-search-action`, S45 in
`gs-change-menu`).

## Writing a scenario

A scenario is `scenarios/NAME.sh`, a few lines. It starts with a comment
naming the QUIRKS rows it covers, then:

    . "$(dirname "$0")/../lib.sh"
    record start
    client gs-client                          # sets CLIENT_PID, CLIENT_WIN
    activate_until "$CLIENT_PID" windowMenus
    wait_title File
    record shown
    expect "the bar offers a Quit" has_title "Quit gs-client"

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
- `record STEP`: settles, waits until no other program's window lies over
  the bar, then writes `STEP.tree`, `STEP.ppm` and the time
  since the scenario began. Name the first step `start` (the bar with no
  program).
- `note TEXT`: a line in the result (waits that time out add one).
- `expect NAME COMMAND...`, see above.
- `menus_after_export` notes the time from the last dbusmenu-client's export
  to the bar's first `windowMenus` state for its window.
- Waiting and asking: `wait_for SECONDS COMMAND...`, `wait_shows STATE`,
  `wait_title TITLE`, `is_shows`, `has_title`, `in_menu MENU ITEM`,
  `is_disabled`, `bar_window_is`, `alive PID`, `states_after_first STATE`.

Make a record wait for the condition that tells the state is final (a title
appeared, the bar reached a state), never a longer `sleep`. Scenarios touch
the display only through `menu-inspect` and `xdotool`, and never move the
pointer, so the bar's pixels stay the same.

`menu-inspect` has two commands for this (besides `snapshot`, `events` and
`now`): `tree` (the state and menu tree as recorded) and `grab FILE` (the
bar as a binary PPM). `outline` prints the menu titles one per line,
indented by level, for `grep` and `awk`.

## The real-program tier (`real/`, `--real`)

14 scenes run against the real programs installed on this machine, each
in a session of its own like a stand-in scenario. A scene whose program is
missing records the note `skipped: PROGRAM not installed` and passes (no
step is recorded). Not run in CI: the programs are not promised there.

| Scene | Programs | What it records |
| --- | --- | --- |
| `gimp` | gimp | GIMP's menus (toolkit module), Quit moved into the menu named after it |
| `terminal` | Terminal | Terminal's menus; its application menu opened (`appmenu`) |
| `gedit` | gedit, xterm | the bar 0.3 s after switching to gedit (`early`, no settling) and settled (`shown`) |
| `xterm` | xterm | the added application menu with Quit; that menu opened |
| `featherpad` | featherpad | FeatherPad's menus (Qt module) |
| `chromium` | chromium | Chromium's D-Bus menus and the added Quit; its first menu (File) opened |
| `gimp-dialog` | gimp, xterm | GIMP's welcome dialog focused after xterm keeps GIMP's menus |
| `switch-storm` | gimp, Terminal, gedit, chromium, xterm, featherpad | eight rounds over six programs 70 ms apart; the bar ends on FeatherPad |
| `menu-restart` | gimp, Terminal | Menu stopped and started again (`session.sh menu`); after Terminal and back GIMP's menus are there (whether they came back by themselves is a note) |
| `quit-menuless` | xlogo | Command-Q from the added menu quits xlogo |
| `desktop` | Workspace, Terminal | a click on the empty desktop shows the Workspace's menus |
| `terminal-windowless` | Terminal, gedit | Terminal's last window closed, Terminal chosen in Command-Space search: its menus without a window |
| `terminal-new-window` | Terminal | Command-N; the new window has Terminal's menus |
| `chromium-again` | chromium, xterm | Chromium, xterm, Chromium again: its menus come back |

GNUstep programs come from `/System/Applications`, the others from
`PATH`. Every scene starts from a new home, so GIMP shows its
welcome dialog and Chromium starts with a new profile (in the result
directory, without first-run pages and network services).

`lib.sh` adds for these scenes:

- `needs PROGRAM...`: skips the scene unless every program is installed
  (call it first). `skip TEXT` ends a scene as passed with a note.
- `program NAME ARGS...`: starts a real program with the toolkit module
  environment of a desktop session (`GTK_PATH`, `GTK_MODULES`,
  `GIO_EXTRA_MODULES`, `QT_PLUGIN_PATH`, `QT_QPA_PLATFORMTHEME`; not with
  `AB_NO_TOOLKIT_MODULES=1`), and stops it and every process it started
  (they carry a mark in their environment) when the scene ends, TERM then
  KILL after 5 s. `chromium_program` starts Chromium that way.
  `adopt NAME` adds a program Menu started (search) to what is stopped.
- `window_by_class CLASS [TITLE]` prints the program's normal window on
  screen (not a dialog) whose WM_CLASS names CLASS exactly; `wait_window
  CLASS [TITLE] [SECONDS]` waits for it and sets `WINDOW`.
  `window_named PATTERN` finds a window by title (a dialog).
- `open_menu INDEX STEP` clicks the INDEX-th title of the bar (0 is the
  system menu), found by `menu-inspect titles` from the bar's pixels (the
  inspector gives no positions), waits for the menu, presses Escape and
  records the tree as STEP with `record_tree` (opened menus are recorded as
  trees, not pixels), then puts the pointer back. The tree is read right
  after the menu closed: it holds what the program filled in when the menu
  opened, without the state of a menu in tracking. `menu_opened STEP`
  tells whether the menu was seen open.
- `record_now STEP` records without settling (the `early` step of gedit);
  `record_top STEP` records the bar's top level only (`menu-inspect
  toptree`), for a step whose submenu contents race (menu-restart).
- `restart_menu` starts the scene's Menu binary again in the session.

`menu-inspect` has, for these, `toptree`, `covered` (a window of another
program stacked over the bar), `titles` (where the bar's titles are),
`sources` (each top-level menu and the source that gave it, when the Menu's
inspector names one) and `lines` (the events one per line, for `awk`). Each
call gives up after 10 s instead of waiting for a Menu that does not answer.

`real/protocols.sh` is not a scene: it measures which source serves each
real program, with and without the toolkit modules, and writes
`Menu/PROTOCOLS.md`. Run it by itself:
`sh real/protocols.sh [BINARY [OUT.md]]`.

## Stability

No scenario is known to be unstable with the current stand-ins and Menu.
What was found while making it so, and is handled in `lib.sh`:

- `gs-slow-menu`: activating the stalled program's window every 100 ms made
  Menu give up on it (the window stayed without menus until a later
  focus). `focus_until` therefore asks once and again only after 2 s.
- `gs-windowless`: Menu shows the application menus before the window
  exists and after it closed; the scenario waits for the window to go.
- `gs-crash`: how long the dead program's menus stay varies from run to
  run (about 1.2 s); the expect is the 2 s bound.
- The pointer is never moved and polling is 5 times a second at most; a
  poll is a Distributed Objects lookup in a lock directory shared with the
  programs under test.

- `nomenu-dialog`: the dialog step waits for the window manager to make the
  dialog active and for the bar to offer the program's Quit, not for the
  inspector to name the dialog: Menu keeps the main window's added menu
  when its dialog takes focus (Q026).
- Real tier, `terminal-windowless` (one run in six before the fix): gedit,
  started after Terminal, was focused by the window manager only after the
  scene had brought Terminal forward, so Command-W went to gedit and the
  rest of the scene ran against the wrong window. A scene now brings the
  program it started last forward (and waits for the bar) before it brings
  an earlier one forward (`terminal-windowless`, `menu-restart`,
  `switch-storm`).

- Real tier, GIMP scenes: about one grab in six had part of a GIMP window
  over the bar (GIMP maps a window at the top of the screen for a moment
  while it starts; it was gone a moment later). Every scene with GIMP
  waits for GIMP's welcome dialog, which GIMP opens last, and `record`
  waits (at most 5 s, then a note) until no window of another program is
  stacked over the bar (`menu-inspect covered`).
- Real tier, `menu-restart`: whether the restarted Menu gets GIMP's menus
  without a focus change is a race (in about one run of five they did not
  come within 25 s; in the others within about 4 s). The scene notes it
  instead of recording it, and records after Terminal and back. In about
  one run of three a check mark of GIMP's (View > Color Management > Black
  Point Compensation) stays missing after the restart (QUIRKS S18, cause
  not found). The scene waits up to 10 s for GIMP's menus to be what they
  were before the restart, notes the difference when they are not, and
  records the `after` step with `record_top` (the bar's top level only).
  Once S18 is fixed it should become an expect.
- The daemons programs start for themselves (gdnc, gpbs, gmds) outlived a
  session; `session.sh stop` now also stops every process that carries the
  session's HOME (never the shell that runs it).

A scenario whose outcome depends on a race says so in its first comment.
