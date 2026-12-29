# Which source of Menu serves each real program

Measured by `Tests/AB/real/protocols.sh` (`sh real/protocols.sh [BINARY
[OUT.md]]` in `Tests/AB` writes this file again), 2 runs, on 2026-12-16,
with the Menu built before the sources of `Menu/Sources`; the measurement
has not been repeated with the current Menu yet. Every program was started
in a private session of its own (dummy X server, window manager, D-Bus,
one Menu), once with the toolkit module environment of a desktop session
(`GTK_MODULES=gtk-appmenu-do`, `QT_QPA_PLATFORMTHEME=gad` and the
paths) and once without, and its window was brought forward.

- Source: what the inspector names for the program's menus on the bar:
  `gnustep` (a GNUstep program over Distributed Objects, through
  GershwinBehaviors), `toolkitModule` (a GTK or Qt program through the
  toolkit modules, over the same protocol),
  `dbusmenu` (com.canonical.dbusmenu), `gtkMenus` (org.gtk.Menus);
  `none` when only Menu's own menus are shown (its added application
  menu).
- Bar: the state of the bar for the window at the end.
- Focus to menu: from the inspector's first focus event for the window to
  the first state event showing what the bar ends with (Menu's own clock).
  Start to menu: from the program's start to the same event.
- org.gtk.Menus only: whether org.gtk.Menus served this program in a run
  where the toolkit modules did not serve it.
- Values of the runs are separated by ` / ` where they differ.

| Program | Toolkit | Environment | Source | Bar | Focus to menu (ms) | Start to menu (ms) | org.gtk.Menus only |
|---------|---------|-------------|--------|-----|--------------------|--------------------|--------------------|
| gimp | GTK 3 | toolkit modules | toolkitModule | windowMenus | 55 / 56 | 6837 / 7005 | no |
| gimp | GTK 3 | without | none | addedMenu | 54 / 50 | 6731 / 6412 | no |
| gedit | GTK 3 | toolkit modules | none | addedMenu | 40 / 49 | 524 / 523 | no |
| gedit | GTK 3 | without | none | addedMenu | 42 / 72 | 511 / 534 | no |
| featherpad | Qt 6 | toolkit modules | toolkitModule | windowMenus | 469 / 471 | 579 / 581 | no |
| featherpad | Qt 6 | without | dbusmenu | windowMenus | 96 / 73 | 291 / 250 | no |
| qterminal | Qt 6 | toolkit modules | toolkitModule | windowMenus | 371 / 356 | 612 / 550 | no |
| qterminal | Qt 6 | without | dbusmenu | windowMenus | 49 / 46 | 239 / 248 | no |
| chromium | Chromium (menus over D-Bus) | toolkit modules | dbusmenu | windowMenus | 142 / 160 | 596 / 441 | no |
| chromium | Chromium (menus over D-Bus) | without | dbusmenu | windowMenus | 67 / 66 | 403 / 451 | no |
| xterm | Xt (Athena) | toolkit modules | none | addedMenu | 33 | 192 / 184 | no |
| xterm | Xt (Athena) | without | none | addedMenu | 37 / 35 | 191 / 174 | no |
| Terminal | GNUstep | toolkit modules | gnustep | windowMenus | 131 / 136 | 281 / 273 | no |
| Terminal | GNUstep | without | gnustep | windowMenus | 130 / 140 | 291 / 290 | no |
| TextEdit | GNUstep | toolkit modules | gnustep | windowMenus | 135 / 139 | 264 / 298 | no |
| TextEdit | GNUstep | without | gnustep | windowMenus | 136 / 131 | 307 / 306 | no |
| Workspace | GNUstep (the desktop window) | toolkit modules | gnustep | windowMenus | 449 / 516 | 887 / 976 | no |
| Workspace | GNUstep (the desktop window) | without | gnustep | windowMenus | 486 / 472 | 1020 / 922 | no |

## The menus each run showed (run 1)

Top-level menus after the system menu, each with its source.

- gimp, toolkit modules: GIMP (menu), File (toolkitModule), Edit (toolkitModule), Select (toolkitModule), View (toolkitModule), Image (toolkitModule), Layer (toolkitModule), Colors (toolkitModule), Tools (toolkitModule), Filters (toolkitModule), Windows (toolkitModule), Help (toolkitModule)
- gimp, without: GIMP (menu)
- gedit, toolkit modules: gedit (menu)
- gedit, without: gedit (menu)
- featherpad, toolkit modules: FeatherPad (menu), File (toolkitModule), Edit (toolkitModule), Options (toolkitModule), Search (toolkitModule), Help (toolkitModule)
- featherpad, without: FeatherPad (menu), File (dbusmenu), Edit (dbusmenu), Options (dbusmenu), Search (dbusmenu), Help (dbusmenu)
- qterminal, toolkit modules: File (toolkitModule), Actions (toolkitModule), Edit (toolkitModule), View (toolkitModule), Help (toolkitModule)
- qterminal, without: File (dbusmenu), Actions (dbusmenu), Edit (dbusmenu), View (dbusmenu), Help (dbusmenu)
- chromium, toolkit modules: Chromium (menu), File (dbusmenu), Edit (dbusmenu), View (dbusmenu), History (dbusmenu), Tools (dbusmenu), Profiles (dbusmenu), Help (dbusmenu)
- chromium, without: Chromium (menu), File (dbusmenu), Edit (dbusmenu), View (dbusmenu), History (dbusmenu), Tools (dbusmenu), Profiles (dbusmenu), Help (dbusmenu)
- xterm, toolkit modules: XTerm (menu)
- xterm, without: XTerm (menu)
- Terminal, toolkit modules: Terminal (gnustep), Shell (gnustep), Edit (gnustep), Font (gnustep), Windows (gnustep)
- Terminal, without: Terminal (gnustep), Shell (gnustep), Edit (gnustep), Font (gnustep), Windows (gnustep)
- TextEdit, toolkit modules: TextEdit (gnustep), Document (gnustep), Edit (gnustep), Format (gnustep), Windows (gnustep)
- TextEdit, without: TextEdit (gnustep), Document (gnustep), Edit (gnustep), Format (gnustep), Windows (gnustep)
- Workspace, toolkit modules: Workspace (gnustep), File (gnustep), Edit (gnustep), View (gnustep), Go (gnustep), Tools (gnustep), Window (gnustep), Help (gnustep)
- Workspace, without: Workspace (gnustep), File (gnustep), Edit (gnustep), View (gnustep), Go (gnustep), Tools (gnustep), Window (gnustep), Help (gnustep)

## Findings

- org.gtk.Menus served no program in any run, with or without the
  toolkit modules.  Programs that use it were found later: LibreOffice
  exports its menus only this way, and so do GTK programs with a menu bar
  in a sandbox (Flatpak), where no toolkit module reaches; Menu's GMenu
  source serves them (ARCHITECTURE.md section 4).
- The 2 runs agree on the source and the bar state of every row.
