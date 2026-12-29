# Programs tested with the global menu bar

One list for all sessions and all kinds of programs. Every program we test, for whatever
reason, gets a row: do its menus show in Menu, and if not, why.

With Menu running, check:

- The menus are in the menu bar, and the bar is gone from the window.
- A command chosen in the menu bar works, and so does a shortcut.
- Disabled items and check marks are right.
- After the program was killed, its menus are gone.

Result is one of:

- **Yes**: the menus are in the menu bar and gone from the window.
- **Yes, bar stays**: they are in the menu bar and in the window too.
- **Partly**: something is missing, see Notes.
- **No**: Notes says what draws the menus and what is known about a way to get them.
- **Open**: tried without Menu running, or only read, so the menu bar itself was not seen.

"-" means not recorded. How it works, and the limits of each toolkit, are in
`ToolkitModules/README.md`; for Windows programs in `../WINDOWS-APPS-PLAN.md`, section 13.
Do not repeat them here. Keep the rows sorted by name; a new test of a program replaces its row.

## Programs for Linux and the BSDs

| Program | Version | Toolkit | Result | Notes | Date |
| --- | --- | --- | --- | --- | --- |
| Chrome (Flatpak) | - | Chromium | No | the package may not talk to the menu registrar; the user can grant it | 2026-12-23 |
| DesignCraft | 0.23.0 | egui | No | left out on purpose: its control server asks for no token | 2026-12-23 |
| Emacs | 30.1 | GTK 3 | Yes | menus seen; items not checked | 2026-12-23 |
| FigCraft | 0.21.0 | egui | No | left out on purpose: opens an empty file when its control server is on | 2026-12-23 |
| Firefox | 153.9.0 ESR | own, D-Bus menus | Partly | needs libdbusmenu; disabled items are missing, check marks can be late | 2026-12-23 |
| Firefox (Flatpak) | - | own, D-Bus menus | No | no permission for the registrar and no libdbusmenu in the sandbox | 2026-12-23 |
| git gui | - | Tk | Yes | one pixel of the bar stays | 2026-12-23 |
| gitk | 2.47.3 | Tk | Yes | one pixel of the bar stays | 2026-12-23 |
| GNOME Text Editor | 48.3 | GTK 4, header bar | Yes, bar stays | its menu buttons become File and Help and stay in the window | 2026-12-23 |
| GridCraft | 0.20.0 | egui | Yes, bar stays | ribbon as menus; some check marks missing | 2026-12-23 |
| IDLE | 3.13.5 | Tk | Yes | one pixel of the bar stays; shortcuts are shown, the program handles them | 2026-12-23 |
| jEdit | 5.5.0 | Java Swing | - | the menus are in the menu bar; whether the bar stays is not recorded | 2026-12-23 |
| Kate (Flatpak) | - | Qt | - | hands its menus over by D-Bus; whether the bar stays is not recorded | 2026-12-23 |
| KCalc (Flatpak) | - | Qt | - | as Kate | 2026-12-23 |
| LibreOffice Writer | 26.8.3 | own, GTK 3 | Yes | check marks are right; they could be late with the Menu built before the current sources | 2026-12-23 |
| NEdit | 5.7 | Motif | No | draws its own menu bar; no module for Motif | 2026-12-22 |
| OBS Studio (Flatpak) | - | Qt | No | the package may not talk to the menu registrar; the user can grant it | 2026-12-23 |
| Obsidian (Flatpak) | - | Electron | No | as OBS Studio | 2026-12-23 |
| PhotoCraft | 0.24.6 | egui | Yes | the window manager hides the row; Place Embedded opens the menu in the window | 2026-12-23 |
| qBittorrent (Flatpak) | - | Qt | - | as Kate | 2026-12-23 |
| Signal (Flatpak) | - | Electron | - | as Kate | 2026-12-23 |
| VectorCraft | 0.27.0 | egui | Yes, bar stays | no separators; some check marks missing | 2026-12-23 |
| WordCraft | 0.21.0 | egui | Yes, bar stays | ribbon as menus; some check marks missing | 2026-12-23 |

## Windows programs (made into applications by Bottler)

| Program | Version | Toolkit | Result | Notes | Date |
| --- | --- | --- | --- | --- | --- |
| 7-Zip | - | Windows menus | Yes | | 2026-12-22 |
| AkelPad | - | Windows menus | Yes | | 2026-12-22 |
| Amazon Music | 9.4.0.2386 | web pages | No | draws its window itself, has no menu bar | 2026-12-23 |
| Audacity | 4 | - | No | no Windows menu to read | 2026-12-22 |
| Code::Blocks | - | Windows menus | Yes | seen with the version of the helper before the present one | 2026-12-22 |
| CPU-Z | 3.02.1 | MFC | No | has no menu bar | 2026-12-23 |
| Double Commander | - | Windows menus | Yes | | 2026-12-22 |
| EditPlus | 6.1.780.0 | MFC | Yes | dimmed behind a dialog, submenus, shortcuts and disabled items checked | 2026-12-23 |
| EmEditor | 26.5.1 | own | No | draws its menu bar itself (EmEditorMenuBar), no Windows menu | 2026-12-23 |
| Everything | 1.4.1.1032 | Windows menus | Yes | | 2026-12-23 |
| Exact Audio Copy | 1.8 | Windows menus | Yes | | 2026-12-23 |
| FastStone Image Viewer | 8.5 | Delphi | No | draws its menu bar with a tool bar library, no Windows menu | 2026-12-23 |
| Figma | 126.13.7 | Electron | No | no Windows menu to read | 2026-12-23 |
| Firefox | - | own | No | no Windows menu to read | 2026-12-22 |
| foobar2000 | - | - | No | no Windows menu to read | 2026-12-22 |
| GIMP | - | GTK | No | no Windows menu to read | 2026-12-22 |
| HeidiSQL | - | Windows menus | Yes | no menu anywhere in 1 of 8 starts; probably the cause found with UltraISO | 2026-12-22 |
| IrfanView | - | Windows menus | Yes | | 2026-12-22 |
| iTunes | 12.13.12.3 | own | No | keeps its menu bar in the window | 2026-12-23 |
| KeePass | - | .NET | Partly | prototype: menu partly readable, the bar cannot be hidden | 2026-12-22 |
| Kobo | 4.38.23483 | Qt | No | has no menu bar | 2026-12-23 |
| LeoCAD | 26.09 | Qt 6 | Yes | command, shortcut, disabled items, a check mark and a killed program checked | 2026-12-23 |
| mIRC | 7.83 | Windows menus | Yes | dimmed behind a dialog, submenus checked | 2026-12-23 |
| MKVToolNix | 103.0 | Qt 6 | Open | as qBittorrent | 2026-12-23 |
| MobaXterm | 26.7.0.5580 | own | No | has a tool bar only | 2026-12-23 |
| Mp3tag | 3.37.2 | MFC | Yes | | 2026-12-23 |
| MPC-HC | - | Windows menus | Yes | | 2026-12-22 |
| Mumble | - | Qt 6 | Yes | disabled items checked | 2026-12-23 |
| Notepad++ | - | Windows menus | Yes | command, shortcut and disabled items checked | 2026-12-22 |
| Notion | 7.48.0 | Electron | No | no Windows menu to read | 2026-12-23 |
| PDF-XChange Editor | 11.1.2.0 | own | No | has a ribbon | 2026-12-23 |
| PDFgear | 3.0.2 | .NET | No | has no menu bar | 2026-12-23 |
| PotPlayer | 26.10.21.0 | own | No | one button opens its menu | 2026-12-23 |
| qBittorrent | 5.3.1 | Qt 6 | Open | needs a newer Wine (12.0-rc2 starts it); makes Windows menus there | 2026-12-23 |
| reMarkable | 3.29.0 | Qt Quick 6.10 | No | draws its menus itself, also with the option for Windows menus | 2026-12-23 |
| SumatraPDF | - | - | No | no Windows menu to read | 2026-12-22 |
| TeraCopy | 4.0.5 | own | No | has no menu bar | 2026-12-23 |
| TinyCAD | 3.00.04 | MFC | Yes | reported by the user; details not checked | 2026-12-23 |
| Total Commander | 11.58.1 | Lazarus | Yes | command, dimmed behind a dialog and a killed program checked | 2026-12-23 |
| UltraEdit | 33.1.0.27 | own | No | has a ribbon | 2026-12-23 |
| UltraISO | 9.76 | Delphi | Yes | opens with a dialog that has no menus | 2026-12-23 |
| VLC | - | Qt 5.6 | No | its Qt is older than the option that makes Windows menus | 2026-12-23 |
| VSCodium | - | Electron | No | no Windows menu to read | 2026-12-22 |
| Winamp | 5.92.0.10042 | own | Partly | only the menu of its first run window; the player draws its own | 2026-12-23 |
| WinDirStat | - | Windows menus | Yes | | 2026-12-22 |
| WinRAR | 7.30.0 | Windows menus | Yes | submenus, shortcuts and disabled items checked | 2026-12-23 |
| WinSCP | - | - | Partly | prototype: menu partly readable, the bar cannot be hidden | 2026-12-22 |
| WizTree | 4.35 | Delphi | No | draws its menu bar itself, no Windows menu | 2026-12-23 |
| WPS Office | 12.2.0.23196 | Qt | No | draws its window itself, has no menu bar in it | 2026-12-23 |
| XnView Classic | 2.52.7 | Windows menus | Yes | submenus, shortcuts and disabled items checked | 2026-12-23 |
