# Stand-in programs for the Menu A/B suite

Small programs that behave like the programs in `../../QUIRKS.md`, each
quirk behind a switch, so a scenario can reproduce a case without the real
program. Build here with `gmake` (and in `../AB` for `menu-inspect`).
`check-<name>.sh` starts a private session (`../AB/session.sh`, display
`$CHECK_DISPLAY`, default 241), runs every switch against the installed Menu
(or `MENU_BINARY`) and prints one line per check; exit 0 when all hold.
The values below are what the installed Menu does today; a check that starts
to fail after a change of Menu is a difference to look at.

Run a stand-in in a session: `. /tmp/ab-session/N/env.sh`, start it, find
its window, `xdotool windowactivate WINDOW`, then
`../AB/obj/menu-inspect snapshot`.

## gs-client (GNUstep program, `gs-client.app/gs-client`)

Exports its main menu through the desktop's behaviors bundle, like every
GNUstep program. Menus: the top-level items About and Quit (gathered by Menu
in a menu named after the program), File (New, Open..., Save, Revert) and
Edit. An item chosen (from the bar, by its key equivalent or by Menu's key
grab) prints `chosen TITLE` on stdout, so a test sees what reached the
program. Switches are user defaults, given as `-name VALUE`:

| Switch | What it does | What Menu shows (inspector) |
| --- | --- | --- |
| (none) | menu as above, one window "Stand-in one" | `windowMenus`, window = the program's window; menus gs-client (About, Quit gs-client), File, Edit |
| `-windowless YES` | closes its only window one second after start, keeps running | `applicationMenus`, window 0, same menus |
| `-infoSubmenu YES` | About lives in an Info submenu (Info Panel..., Preferences...) | Info is flattened: "About gs-client", separator, "Preferences..." in the gs-client menu |
| `-noQuit YES` | no Quit item | no Quit item at all: Menu adds none for a GNUstep program, on purpose (the Workspace has none) |
| `-fileFirst YES` | first menu is File and holds "Quit gs-client" (GIMP style), no About/Quit on top | Quit moves from File into the "gs-client" application menu, as for other programs (QUIRKS S05) |
| `-changeMenuAfter S` | after S seconds renames Save to "Save As Changed" and disables Revert | both changes show a few seconds later |
| `-twoWindows YES` | windows "Stand-in one" and "Stand-in two" | `window` follows the activated window, same menus |
| `-slowMenuMs N` | blocks its main loop N ms once per menu validation, which is when Menu asks for the menu | menu shows N ms later (2.4 s for 2500); the bar keeps answering |
| `-crashAfterMs N` | exits abruptly N ms after start (no unregister) | the system menu within 3 s; the dead program's menus are not shown again (they stayed about 13 s before QUIRKS S04 was fixed) |

`check-gs-client.sh` stops each program with SIGTERM and, if it still runs
5 s later, with SIGKILL, and prints a `note` line with the kept log: the
toolkit's SIGTERM handler sometimes returns without quitting (QUIRKS S08).

`check-crash-stress.sh` starts a gs-client that crashes 1.2 s after its
start, 100 times in a row (`RUNS`, `CRASH_MS`), and checks that the Menu
the session started still runs: a GNUstep program starts a new Menu when
it finds none, so only the pid tells (QUIRKS S07).

QUIRKS: GNUstep client, windowless application menus, Info flattening, Quit
policy, pushed changes, slow client, program that dies.

## nomenu-client (plain X11 program in C, `obj/nomenu-client`)

One window, no menu. Prints `window ID` (hex), `dialog ID`, `helper ID ...`
and `ready` on stdout. It runs until the window is closed, it gets SIGTERM
or `--exit-after S` passes.

| Switch | What it does | What Menu shows |
| --- | --- | --- |
| `--class NAME` | WM_CLASS class (default Nomenu); instance is NAME in lower case | `addedMenu`, a menu named from the class ("Foo-bar" gives "Foo Bar") with "Quit Foo Bar" |
| `--instance NAME` | WM_CLASS instance | - |
| `--title TEXT` | window title and `_NET_WM_NAME` | not used while the class names a program |
| `--desktop-entry` | writes `$XDG_DATA_HOME` (else `$HOME/.local/share`)`/applications/CLASS.desktop` with Name=, StartupWMClass=; removed on exit | the entry's Name= names the menu and Quit item |
| `--desktop-name TEXT` | the Name= of that entry (default "Entry Name") | - |
| `--no-desktop-entry` | writes none (default) | the class (or the executable name when the class is generic, such as `java`: "Nomenu Client") names it |
| `--dialog` | second window, transient for the first, dialog type | bar for the dialog has the same added menu; focus back gives the main window |
| `--helper-windows N` | N never-mapped and N override-redirect windows of the same program | no effect: the bar stays for the main window |
| `--exit-after S` | ends after S seconds | - |
| `--ignore-close` | a program that does not answer: a close request prints `close ignored` and changes nothing | Quit asks again each time and kills nothing; the program stays until Force Quit |

QUIRKS: program without menu (name from desktop entry, window properties or
executable), Quit added by Menu, dialogs, helper windows.

## dbusmenu-client (C with libdbus and Xlib, `obj/dbusmenu-client`)

One window ("DBusMenu Client", class `dbusmenu-client`) and a menu exported
over D-Bus like Chromium, Firefox and Electron programs do: the
`com.canonical.dbusmenu` interface on `/com/canonical/menu/PID` of a bus
name of its own per process (`org.gershwin.test.DBusMenuClient.pPID`), the
X properties `_KDE_NET_WM_APPMENU_SERVICE_NAME` and `_KDE_NET_WM_APPMENU_OBJECT_PATH`
on the window, and `RegisterWindow` on the registrar Menu owns. It answers
GetLayout, GetGroupProperties, Event and AboutToShow (and Get/GetAll of the
standard properties and Introspect). Menus: File (New, Open, a separator,
Quit), Edit (Cut, Copy, Paste), View (Zoom In, Zoom Out); New, Open, Quit
and the Edit items carry a Control shortcut. Uses the session bus of
`DBUS_SESSION_BUS_ADDRESS`. Prints, one line each and flushed: `window ID`
(decimal), `service NAME`, `ready`, `exported` and `exported-at MS` (the
export's CLOCK_MONOTONIC milliseconds, the inspector's clock), `about-to-show ID`,
`activated ID` (an Event "clicked": a click reached the program),
`event ID TYPE`, `layout-updated`, `active ID` and `juggle begin`/`juggle end`
(only with `--focus-juggle`). Runs until the window is closed or SIGTERM.

| Switch | What it does | What Menu shows (inspector) |
| --- | --- | --- |
| (none) | properties and `RegisterWindow` at once, interface answering | `windowMenus`, window = the program's window, application name "dbusmenu-client"; menus: Dbusmenu Client (Quit Dbusmenu Client), File (New, Open), Edit, View. Menu moves the program's Quit into the application menu and drops the separator; a click on it sends Event for item 13 |
| `--no-quit` | no Quit and no separator in File | same tree: Menu adds its own "Quit Dbusmenu Client", which ends the program without any Event |
| `--props-only` | only the X properties, no `RegisterWindow` | same as the default: Menu finds the menu when the window is activated |
| `--late-export MS` | sets the properties and registers at once, answers every call with an "unknown object" error until MS ms have passed, then prints `exported` | the full menu once the program has exported (MenuNext asks every 0.05 s while the window is in front, for up to 10 s each time it comes forward, else with growing delays, 0.2 s to 3.2 s; the old Menu every 0.1 s for 1.5 s after each focus event) |
| `--children-on-about-to-show` | submenus have `children-display=submenu` and no children until AboutToShow for that item; answers AboutToShow with "no update needed" as Electron does | full tree: Menu calls AboutToShow and GetLayout for items 1, 2 and 3 itself while loading |
| `--layout-update-after S` | after S seconds renames Open to "Open Changed", disables Copy, bumps the revision and emits `LayoutUpdated` | both changes show about half a second later, without a window switch |
| `--churn MS` | every MS milliseconds numbers all items anew (ids up by 1000) and emits `LayoutUpdated`, as Chromium does on each rebuild; prints `churned N` every 100th time | the bar shows the same menu throughout, and Menu's memory stays flat |
| `--fill-on-opened` | 30 ms after the event "opened" of a submenu adds an item "Page" to it, numbers all items anew and emits `LayoutUpdated`, as Firefox does with its History menu | the submenu that opens shows the new item at once |
| `--focus-juggle` | when its window becomes the active one, maps a helper window ("DBusMenu Client Helper", own class), makes it the active window 100 ms later, 40 ms after that the program's window again, then unmaps it | the bar keeps `windowMenus` throughout: the helper names the same program (`_NET_WM_PID`), as every toolkit does on all its windows (QUIRKS S03) |
| `--juggle-delay MS` | MS ms between the window becoming active and the juggling (default 150) | 150 is while Menu still loads the menu; 1500 is after it shows |
| `--title TEXT`, `--class NAME` | window title and WM_CLASS | - |

`check-dbusmenu-client.sh` (display `$CHECK_DISPLAY`, default 242; it starts
a fresh Menu for every case, because Menu remembers per window id that a
program had no menu and X reuses ids) clicks File > New and the Quit of the
application menu through `xdotool` (bar positions of the Gershwin fonts).
Besides `ok` and `FAIL` it prints `XFAIL` for what a user needs and the old
Menu does not do (the rewrite must), and `XPASS` for a known race that did
not show this time. None is left: the late-export cases were XFAIL until
Menu stopped dropping a window whose retry was still on the way (QUIRKS
S02), and the `focus-juggle` flicker came from the helper window not
naming its program (QUIRKS S03); both are required now.

QUIRKS: DBusMenu importer (registrar, X properties, late export, lazy
children, layout updates), Quit policy, focus changes through other
windows of one program.

## mpris-client (C with libdbus, `obj/mpris-client`)

A media player on the session bus as VLC, mpv or a browser show one: it
owns `org.mpris.MediaPlayer2.NAME`, answers Get and GetAll of the root and
Player interfaces, takes the six transport methods and sends
PropertiesChanged on every change. It makes no sound. stdout: `service
NAME`, `ready`, `command METHOD`; stdin: `status S`, `title T`, `quit`.

| Switch | What it does | What MenuNext's hub shows |
| --- | --- | --- |
| `--name NAME` | the end of its bus name (default `mprisclient`) | one player, identifier `org.mpris.MediaPlayer2.NAME` |
| `--identity TEXT`, `--status S`, `--title T`, `--artist A` | what it answers (`--artist` again for more artists) | the same; artists joined with ", " |
| `--odd` | answers with wrong types (a number as Identity, a struct as PlaybackStatus, numbers as artists) | named after its bus name, Stopped, no artist (QUIRKS Q353) |
| `--invalidate` | names changed properties without their values | the new state, read again (the old Menu waits for its 5 s poll) |

## native-player (GNUstep tool, `obj/native-player`)

A native player as Player is one: GSMediaPlayer2 over Distributed Objects
under a name, the transport commands, and a push to the watcher a hub
subscribed by name. It makes no sound. Switches are user defaults
(`-serviceName NAME`, default Player's; `-identity TEXT`; `-status S`;
`-old YES`, a player without `subscribeWatcher:`; `-announce YES`, asks the
media control service for a refresh once it serves, as Player does).
stdout: `ready`, `command METHOD`, `subscribed NAME`, `told NAME`; stdin:
`status S`, `quit`.

`../Unit/t_MediaHub` runs both against MenuNext's hub on a private bus;
in a session, `xdotool key XF86AudioPlay` with either running prints
`command PlayPause` (`command playPause` for the native one).

## pane-client (GNUstep tool, `obj/pane-client`)

The Menu preference pane ticking items, without its window: `pane-client
ID...` writes the old menu extras' identifiers given as Menu's
`GSMenuExtraEnabled` (and `GSMenuExtraOrder`, as the pane does) and posts
the pane's distributed notification `io.github.gershwin-desktop.Menu.ExtrasChanged`.
Both Menus show the ticked items and hide the others (QUIRKS Q377); the
`status-items` scenario uses it.

## tray-client (C with libdbus, `obj/tray-client`)

A tray item as GTK, Qt and Electron programs make one (freedesktop
StatusNotifierItem): it owns `org.kde.StatusNotifierItem-PID-1`, serves the
item at `/StatusNotifierItem` (properties, red pixmaps of 16, 22 and 32
pixels) and a DBusMenu at `/MenuBar` (Open Tray Client, a separator, More >
Inner), and registers with the watcher once one is on the bus. stdout:
`service NAME`, `registered`, `activate X Y`, `context-menu X Y`,
`secondary-activate X Y`, `scroll DELTA ORIENTATION`, `about-to-show ID`,
`clicked ID`, `changed`.

| Switch | What it does | What MenuNext shows |
| --- | --- | --- |
| `--id ID`, `--title TEXT` | the item's Id and Title | an item saved as `Tray ID`, tooltip TEXT |
| `--icon-name NAME` | an icon name besides the pixmaps | the pixmaps (they win) |
| `--status S` | Active, Passive or NeedsAttention | Passive hides the item |
| `--no-menu` | no Menu property | clicks send Activate, ContextMenu, SecondaryActivate |
| `--item-is-menu` | ItemIsMenu true | the left button opens the menu |
| `--register-path` | registers its object path instead of its bus name | the same item (the sender is the service) |
| `--change-after MS` | green pixmaps and NewIcon after MS | the new icon |
| `--exit-after MS` | ends after MS | the item leaves |

`check-tray-client.sh` (display `$CHECK_DISPLAY`, default 241;
`MENU_BINARY` defaults to the installed MenuNext) starts MenuNext with only
the two tray items listed, runs one client with a menu and one without, and
clicks them with `xdotool`: the item shows, the left and right buttons open
its menu (AboutToShow reaches the program, a chosen item sends Event
clicked), the middle button sends SecondaryActivate; the item without a
menu gets Activate, ContextMenu, SecondaryActivate and Scroll; both leave
when their program ends. `../Unit/t_Tray` runs it against MBTrayHost on a
private bus.

## wine-tray (Windows program, run with Wine)

Wine offers its notification area icons only through the X system tray
(XEmbed), never over D-Bus. `wine-tray.c` puts an icon there; a left click
on it prints `left click`, a right click opens a menu (Hello, Quit) and
prints `menu N` for the item chosen, and Quit ends the program.
`check-wine-tray.sh` builds it with `winegcc`, runs it in a Wine prefix of
its own with MenuNext showing only `Tray explorer.exe` (Wine's icons
belong to its explorer.exe), and checks that the icon shows, that both
buttons reach the program, and that the icon leaves the bar with it. It
skips without `wine` and `winegcc` (Debian: `wine`, `wine64`,
`wine64-tools`). `../Unit/t_XEmbedTray` checks MBXEmbedTray with a client
of its own on a private Xvfb, without Wine.

## Notes for the other cards

`GNUmakefile` builds every stand-in; add a program to `APP_NAME` or
`TOOL_NAME`. `check-common.sh` holds the helpers the `check-*.sh` share.

## status-client (a program with status items, `obj/status-client`)

`status-client stand` makes an item with a menu (First, a separator,
More > Deep), `status-client plain` one with an action only; both print
what reaches them (`chosen First`, `chosen Deep`, `menu-opened`,
`clicked`). The items reach Menu only through StatusItems.bundle, so
`check-status-client.sh` gives the default `-GSAppKitUserBundles` on the
program's command line (nothing is saved anywhere; STATUS_BUNDLE names the
bundle, default the installed one). It checks the item at the bar's right
end, the menu, a chosen entry of the menu and of the submenu, a click,
Menu restarting with the program running, and the item leaving when the
program is killed. Needs libStatusBar, the bundle and MenuNext installed
(SYSTEM).
