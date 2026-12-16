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
Edit. Switches are user defaults, given as `-name VALUE`:

| Switch | What it does | What Menu shows (inspector) |
| --- | --- | --- |
| (none) | menu as above, one window "Stand-in one" | `windowMenus`, window = the program's window; menus gs-client (About, Quit gs-client), File, Edit |
| `-windowless YES` | closes its only window one second after start, keeps running | `applicationMenus`, window 0, same menus |
| `-infoSubmenu YES` | About lives in an Info submenu (Info Panel..., Preferences...) | Info is flattened: "About gs-client", separator, "Preferences..." in the gs-client menu |
| `-noQuit YES` | no Quit item | no Quit item at all: Menu adds none for a GNUstep program |
| `-fileFirst YES` | first menu is File and holds "Quit gs-client" (GIMP style), no About/Quit on top | Quit stays inside File; Menu adds an empty, disabled "gs-client" menu in front (it does not move Quit) |
| `-changeMenuAfter S` | after S seconds renames Save to "Save As Changed" and disables Revert | both changes show a few seconds later |
| `-twoWindows YES` | windows "Stand-in one" and "Stand-in two" | `window` follows the activated window, same menus |
| `-slowMenuMs N` | blocks its main loop N ms once per menu validation, which is when Menu asks for the menu | menu shows N ms later (2.4 s for 2500); the bar keeps answering |
| `-crashAfterMs N` | exits abruptly N ms after start (no unregister) | menus of the dead program stay about 13 s (name "Unknown"), then the system menu |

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
(decimal), `service NAME`, `ready`, `exported`, `about-to-show ID`,
`activated ID` (an Event "clicked": a click reached the program),
`event ID TYPE`, `layout-updated`, `active ID` and `juggle begin`/`juggle end`
(only with `--focus-juggle`). Runs until the window is closed or SIGTERM.

| Switch | What it does | What Menu shows (inspector) |
| --- | --- | --- |
| (none) | properties and `RegisterWindow` at once, interface answering | `windowMenus`, window = the program's window, application name "dbusmenu-client"; menus: Dbusmenu Client (Quit Dbusmenu Client), File (New, Open), Edit, View. Menu moves the program's Quit into the application menu and drops the separator; a click on it sends Event for item 13 |
| `--no-quit` | no Quit and no separator in File | same tree: Menu adds its own "Quit Dbusmenu Client", which ends the program without any Event |
| `--props-only` | only the X properties, no `RegisterWindow` | same as the default: Menu finds the menu when the window is activated |
| `--late-export MS` | sets the properties and registers at once, answers every call with an "unknown object" error until MS ms have passed, then prints `exported` | with 600 and the window activated after that: full menu if Menu has not asked before the export (a race: Menu asks 150 ms after `RegisterWindow`), otherwise only the Quit Menu adds (`addedMenu`). With 3000 the full menu never comes, see below |
| `--children-on-about-to-show` | submenus have `children-display=submenu` and no children until AboutToShow for that item; answers AboutToShow with "no update needed" as Electron does | full tree: Menu calls AboutToShow and GetLayout for items 1, 2 and 3 itself while loading |
| `--layout-update-after S` | after S seconds renames Open to "Open Changed", disables Copy, bumps the revision and emits `LayoutUpdated` | both changes show about half a second later, without a window switch |
| `--focus-juggle` | when its window becomes the active one, maps a helper window ("DBusMenu Client Helper", own class), makes it the active window 100 ms later, 40 ms after that the program's window again, then unmaps it | the final state is `windowMenus` again; in about half of the runs the bar goes through `nothing`, `systemMenuOnly` and `addedMenu` in between |
| `--juggle-delay MS` | MS ms between the window becoming active and the juggling (default 150) | 150 is while Menu still loads the menu; 1500 is after it shows |
| `--title TEXT`, `--class NAME` | window title and WM_CLASS | - |

`check-dbusmenu-client.sh` (display `$CHECK_DISPLAY`, default 242; it starts
a fresh Menu for every case, because Menu remembers per window id that a
program had no menu and X reuses ids) clicks File > New and the Quit of the
application menu through `xdotool` (bar positions of the Gershwin fonts).
Besides `ok` and `FAIL` it prints `XFAIL` for what a user needs and the old
Menu does not do (the rewrite must), and `XPASS` for a known race that did
not show this time. XFAIL lines: `late-export 3000` (Menu gives up on the
first failed GetLayout and keeps the program in its "no menu" list for 30 s,
so the retries with growing delays in `DBusMenuImporter.m` never get a
result), `late-export 600` (the same, when Menu asks before the export) and
the flicker of `focus-juggle`.

QUIRKS: DBusMenu importer (registrar, X properties, late export, lazy
children, layout updates), Quit policy, focus changes through other
windows of one program.

## Notes for the other cards

`GNUmakefile` builds every stand-in; add a program to `APP_NAME` or
`TOOL_NAME`. `check-common.sh` holds the helpers the `check-*.sh` share.
