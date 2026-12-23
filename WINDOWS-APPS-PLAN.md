# Bottler: Windows programs as ordinary applications

Plan, second version, 2026-12-22. "(unverified)" marks what was read but not run; the spikes in section 9 settle it, and section 13 has their results.

## 1. Goal

Pick a Windows program from a list, or open a `setup.exe`, and get an ordinary application with its own name and icon. It opens documents, has its own Dock icon, and goes away in the Trash.

Decided:

- The application is called **Bottler** and is modeled on **Build**: same windows, same command line, started by AppGarden the same way.
- The program list is Microsoft's **winget** database, read live. We maintain no program database.
- What a program needs is found out from the **names of the DLLs** it uses, and installed with **winetricks**.
- What DLL names cannot show is covered by **general rules and settings from our own tests** (phase 1b). Bottler downloads no compatibility database.
- Linux x86_64 first, then FreeBSD and NextBSD x86_64 through their Linux layer with the same Linux Wine build. No other BSDs for now.

## 2. Build is the model

| Build | Bottler |
| --- | --- |
| List of applications with filter, Open..., Build | List of Windows programs with filter, Open..., Install |
| Opens a `GNUmakefile` | Opens `.exe`, `.msi`, `.zip` or a program folder |
| Catalog fetched with `curl` and ETag, cached | winget index, the same way |
| Clones the repository | Downloads the installer, checks its SHA-256 |
| Preflight: missing headers, looked up in a database, packages offered | Missing DLLs, looked up in winetricks, parts offered |
| Runs `gmake`, shows progress row and log | Runs the installer in Wine, same progress row and log |
| "Install and Launch" / "Install" | "Open" / "Done" when it is ready |
| `-catalogBuildName <name> -autoInstallLaunch` from AppGarden | `-catalogBottleName <id> -autoInstallLaunch` from AppGarden |

**Command line**

```
Bottler [-openPath <file or folder>] [-catalogBottleName <winget id>] [-program <exe inside>]
        [-noGui] [-autoInstallLaunch] [-installMissing] [-keepBottleDir] [-h]
```

- The winget id (`Notepad++.Notepad++`) is used because names are not unique.
- `-noGui` prints progress, asks on the terminal like Build, and uses the silent switches from winget. Many installers need a display even then, so without `DISPLAY` it stops with an error saying so.
- Exit status: 0 done, 1 failed, 2 canceled.

**Shared code.** `BWProgressRow`, `BWProgressEstimate`, the log window (inside `BuildController.m`), the list cell and the ETag download (inside `CatalogController.m`) are needed twice. They move into a small library, `Libraries/CatalogTaskUI`, that both applications link; Build's tests must pass unchanged. `Build` is manual retain/release, so the library stays so too.

## 3. What the person sees

1. **List.** Name, and below it the description. Typing filters. Return or Install starts.
2. **First time only:** "Install the software needed for Windows programs?" with the download size. Install / Cancel.
3. **Progress row**: icon, "Installing Notepad++", bar, Stop. Stop leaves nothing behind. The installer's own windows appear as on Windows, so its license page is seen.
4. **Missing parts**, only when something is missing: "Install required parts?" with plain names such as "Visual Basic 6 runtime". Install / Skip / Cancel, as in Build.
5. **Which program**, only when the installer left several plausible ones: a pop-up menu, likely answer chosen.
6. **Done.** "Notepad++ is ready." Open / Done. The application is in `~/Applications`.

Opening a `setup.exe` starts at step 2 or 3; a portable program goes from its files straight to step 4. A file marked as downloaded gets one warning first, Cancel is the default.

**When a program does not work:** Bottler opens an application it made in a small window, "Compatibility": behave like Windows 11, 10, 7, XP or 98; larger text; install a part; run another installer in this application; restore defaults; show log.

**Wording rules:** no "Wine", "prefix", "bottle", versions or paths outside the log. One bold sentence, one helpful sentence, verbs on buttons. A native application is offered before the Windows one.

## 4. Finding out what a program needs

winget says where the installer is and how to run it. It rarely says what else is needed: of 14 well-known programs sampled, one (HandBrake) names a runtime. The rest comes from the program's own files.

Order:

1. **winget** `Dependencies`, when present, and Bottler's own **tested settings** for this winget id (below), when present.
2. **After installing, read every `.exe` and `.dll`** in the program's folder: normal and delayed imports, 32 or 64 bit, .NET header.
3. **Drop** what the program brings along, `api-ms-*`/`ext-ms-*` names, and what this Wine has for that architecture.
4. **Match** the remaining names against winetricks' own data (below).
5. **First launch:** Wine reports a DLL it could not load. The same matching runs on that name and offers the part. This catches what only shows at run time, in part (unverified, spike S5).

**Matching, measured** with Wine 11.0 and winetricks 20260125, counting only entries that work in a Windows folder for 32 and 64-bit programs:

| DLL and OCX names | 32 bit | 64 bit |
| --- | --- | --- |
| winetricks can supply, Wine has none | 96 | 51 |
| - exactly one entry, for example `msvbvm60.dll` -> `vb6run` | 74 | 35 |
| - several entries, for example `mfc140.dll` | 22 | 16 |
| winetricks can supply, Wine has its own, for example `gdiplus` | 214 | 153 |

With the 24 rules below no name stays undecided. 15 entries cannot be used in such a folder.

- **Several entries:** a short rule file decides, by family rather than by program ("Visual C++ 2015 and later: the newest"). 24 rules.
- **Wine has its own:** use Wine's. The original is offered only in Compatibility, because replacing it by default breaks as much as it fixes.
- **No match:** say which file is missing, install anyway, and link to a web search.
- The table is read from the winetricks script in use, never copied into our source, so it stays current.

A trial of steps 2 and 3 on 15 Windows files (plug-ins, installers, tools) reported nothing missing. That shows no false alarms; it does not yet show a hit.

**What DLL names cannot find out:** which Windows version to imitate, registry changes, DLL overrides. For that there are a few general rules and tested settings, from the tests below, and the Compatibility window for everything else. We cannot say beforehand what works, so the list says "Not tested" once, at the bottom.

**Rules and tested settings (phase 1b, done; results in section 13).** Known facts are hints for our own tests, not a table to convert.

1. **Look for patterns across programs**, and write them as general rules in our own words. Examples of questions: Which kinds of programs need the original `riched20` or `gdiplus` although Wine has its own? When does an older Windows version help? Which runtimes are regularly needed that DLL names do not show?
2. **For about 50 well-known winget programs**, chosen by us: compare the hints with what DLL matching finds. Where they differ, install the program both ways and see which works.
3. **Only what our own test confirms goes in**, as the smallest setting that was needed: a rule in the rule file, or an entry in `TestedPrograms.plist` with winget id, program version, Wine version and date of our test.

The general rules may be worth more than the entries. DLL matching remains the main way, and Bottler works without either file.

**.NET:** programs for the classic .NET Framework use Wine Mono. Programs with a `runtimeconfig.json` need the modern runtime from winget (`Microsoft.DotNet.DesktopRuntime.10` and the like), found by the version in that file. winget also has the Visual C++ runtimes 2005 to 2015+ with SHA-256; prefer them to winetricks where both exist. WPF does not work with Wine Mono; say so.

## 5. The list

| Source | Gives | Checked 2026-12-22 |
| --- | --- | --- |
| `cdn.winget.microsoft.com/cache/source2.msix` | names, ids, versions, tags | 4.3 MB, ETag, SQLite inside a zip, 17,530 programs |
| `cdn.winget.microsoft.com/cache/packages/...` | per program: address, SHA-256, installer type, silent switches, description, license | two small files, fetched when a row is shown or chosen; list, manifest and installer are chained by checksums. The same as in `microsoft/winget-pkgs` (MIT) |
| UniGetUI `screenshot-database-v2.json` (MIT repository, third-party images) | icons, screenshots | by our matching 2,455 programs with icon |

- winget also lists drivers, command line tools, Store applications and components. Leave out what has only `msix`, `appx` or `msstore` installers, and drivers and runtimes by tag. Programs without an icon sort last; there is no popularity number in the data.
- Installer types: `inno`, `nullsoft`, `wix`, `msi`, `burn`, `exe`, `zip`, `portable`. Choose x64, else x86, else neutral.
- YAML: only the flat subset the manifests use is read, by a small parser with tests on real manifests. No new dependency.
- Needs SQLite, zlib, `curl`, which the desktop already uses.
- Downloads come from the address winget names. A wrong SHA-256 ends the installation.

## 6. AppGarden

AppGarden shows the programs, Bottler installs them, exactly as with Build.

- **Built in or left out:** everything for Windows programs is in `AppGarden/Windows`; `gmake windows_programs=no` builds AppGarden without it (`gmake clean` when changing it). On by default, off on OpenBSD, which has no Bottler. The rest of AppGarden knows only the protocol `AGAppSource` and what a subclass of `AGApp` overrides.
- `AGWindowsCatalog` reads the list **Bottler cached**; one download, one parser. The parser is in Bottler's sources and compiled into both. A stored list is shown at once; one older than six hours is replaced for the next start, or with Reload Catalog.
- Get runs `Bottler -catalogBottleName <id> -autoInstallLaunch` and waits, as with Build (`AGInstaller -runApplicationForTask:app:`). The option only replaces the message that the program is ready; Bottler's questions, the download size and the warning about a failed test stay (checked).
- Shown only when Bottler is installed, with four slanted panes in four colors as a badge on their icons (our own drawing: shape, shades and order of the colors differ from the logo of Windows), in a category of their own and in search after all native programs, never among the featured applications. Descriptions and the license are fetched for the cards one looks at, never for the whole list.
- **Not shown:** programs that failed our test, and those AppGarden has natively. That is certain only with the same GitHub repository, which the list does not tell. So the maker in the identifier has to be the owner of the repository, and the program has to be called like the repository or like the application; repositories of descriptions fetched before count too. 728 programs only share their name with an application of another maker; they stay.
- **Tested programs come first**, so that one sees programs that work: those with `Works` in `TestedPrograms.plist` (30 now) and those that work with a setting. A program gets `Works` only after it was installed from the list and its window was seen.
- **Proprietary programs first:** the list has no license, only tags. The 558 programs tagged as open source come last. Most open programs have no such tag, so they stand among the others.
- **Measured** with 17,029 programs besides the 5,302 of AppGarden: about 1 s to read and 1 s to prepare the search, both in the background; 1 to 18 ms for a search; 40 MB more memory (168 instead of 127); scrolling costs no more than in other categories, since only the visible cards exist.
- **Icons** come from two existing sources, for the cards one looks at. First the icon named in winget's manifest: it arrives with the description, has a checksum and needs no matching. Then UniGetUI's list (MIT, one file of 1.6 MB with an ETag, asked for once a day): the exact identifier, or its short name when only one program of the list has it. Shown on 33 of 50 well-known programs (14 from winget) and 19 of 100 random ones (16). The others keep the letter, because a wrong icon is worse than none.
- **UniGetUI's list is aging:** 513 of the 1,778 addresses that fit our programs no longer work, 463 of them at Chocolatey.
- **Rejected icons** are in `AppGarden/Windows/Resources/WindowsIcons.plist`, after looking at 1,000 matched pictures and 158 of winget: placeholders of Chocolatey, Imgur and Tauri, Edge's icon on Teams, OneDrive's on JASP and LanguageTool, five white ones nobody would see, and nine names that mean another program (Internxt Drive had Google Drive's icon).
- **Measured:** the icons of a first page of 12 to 15 programs are there within 5 to 6 s, descriptions included, since the manifests are fetched one after another; at once when they are cached. 186 MB of memory with a page of them, 197 MB after scrolling on (32 MB is the limit for pictures).
- **Categories:** winget has none. Open sources that can be joined safely (Flathub, the AppImage feed AppGarden uses, winutil) cover 5.7 % of the list, and about half of the best-known programs, and were right 65 times in 71. The rest is in "Windows" and in search.
- winstall.app has icons for 51 % and categories for 49 % by winget identifier, but gives no license for them, and a quarter of the categories in a sample were wrong. Using it needs its owner's permission.
- About a quarter of the list does not belong into a store: runtimes, SDKs, plug-ins, tools for a terminal. Tags and words such as "SDK" find about 4 of 10 of these.

## 7. The application bundle

```
~/Applications/Notepad++.app/
  Notepad++                      launcher
  Resources/
    Info.plist                   name, version, icon, document types, GSX11WindowClass, program path, Wine version
    Notepad++.png                icon taken from the program
    Windows/                     this program's own Windows side (Wine prefix)
```

- **One program, one bundle, everything inside.** Trash removes all of it. The bundle must be writable, therefore `~/Applications`, never `/Local` or `/System`.
- **Wine is shared**, in `~/Library/Application Support/Bottler/Wine/<version>`, read-only. The bundle names its version; an update of Wine never changes an existing application by itself.
- **Size.** 536 of 549 MB of a new prefix are copies of Wine's DLLs. After installing they are replaced by links, which leaves about 10 MB plus the program. Installers always run on real copies: one that runs on links writes into the shared Wine even when that is read-only (measured, S1).
- **Built in a temporary folder** next to the destination and moved when complete.
- **Main program:** from the shortcuts the installer made and its entry in the list of installed programs (S2). Wine's menu builder is not used: the Wine build we take has none, and it would miss most document types.
- **Nothing on the person's desktop:** the Windows folder is prepared with an empty home folder. Wine otherwise leads its Desktop to the real one, and installers put their shortcuts there. Documents, Downloads and the like are led to the person's own only after the installation.
- **Drives:** Wine wants files named `c:` and `z:`. They are made in a private temporary folder before each start, and the application holds a link to it. Foundation takes such a name for a drive and drops it; removing the folder, also by emptying the Trash, then recursed until the program crashed (measured).
- **Document types** go into the application's `Info.plist` as `NSTypes`, with `NSRole`, which is the only role key the desktop reads. They come from the registry of the new Windows folder: what the program opens itself or offers to open, with its own names and icons. A program that registers nothing when it is installed (7-Zip, Notepad++, portable ones) declares none; when the person turns its associations on inside the program, Bottler has to read the registry again (phase 4, Compatibility). A type without an icon of its own gets the document the desktop draws, with the application's icon on it. The role is always Viewer, so a Windows program is offered but takes no type away from the desktop's own applications.
- **Dock:** `GSX11WindowClass` is the exe name in lower case. The launcher stays the ancestor of the program's processes, because Workspace finds the owner of a window by process first. Wine detaches second processes, so the launcher asks the system to hand them back to it (`PR_SET_CHILD_SUBREAPER`; `PROC_REAP_ACQUIRE` on FreeBSD, unverified) (S3).
- **Documents:** the launcher turns the path of the file it is asked to open into a Windows one (`Z:\...`). Tested with Notepad++ and a name with a space.
- **Scaling** follows `GSScaleFactor` through `LogPixels`. The locale is UTF-8.

## 8. Wine

| System | Build | State |
| --- | --- | --- |
| Linux x86_64 | Kron4ek 11.0 amd64-wow64, 73,144,724 bytes, SHA-256 `39574efa1132c3ca0d5c77dd2eddbe4a49cca0d6cc2c290ff4924493a1c40314` | 32 and 64-bit programs, no 32-bit Linux libraries, glibc 2.27 |
| FreeBSD, NextBSD x86_64 | the same, in the Linux layer | 64-bit should run; 32-bit needs a patch of three Wine files (unverified) |
| aarch64 | Hangover 11.16 | later |

- Many installers are 32-bit even for 64-bit programs, so the FreeBSD version needs that patch from the start. It matches the exact bytes of this Wine version and fails otherwise.
- The Linux root on NextBSD comes from the existing `nextbsd-linux-bootstrap` / InstallDevuanRuntime. It needs root once; Wine itself does not.
- Always part of the shared Wine: Wine Mono 10.4.1 and Gecko 2.47.4 (85 MB to download, once). Without Gecko programs that show a page ask for it at every start. Only when needed: DXVK 2.7.1 (only with a real Vulkan driver).
- `winetricks` (LGPL-2.1) is run as a separate program, pinned by checksum. It needs `cabextract` and `unzip`, declared in a `Dependencies.plist` so the desktop can offer the packages.
- Measured with small programs that lack one library each: six parts installed, 17 to 23 s for a whole program. From winget: Visual C++ 2005 and 2015+ (32-bit) and 2010 (64-bit). From `winetricks`: Visual Basic 4, Visual C++ 6 and 2003 (32-bit). That the files are there was checked, not that real programs run with them. Visual Basic 5 is refused by the pinned `winetricks` as broken with Wine 11.0. Visual Basic 6 comes from `web.archive.org`, which reset every connection from the test computer, so it is untested.
- Wine is not a sandbox. The first-open warning says that the program can read and change the person's files.

## 9. Spikes, before feature code

| | Question | Pass |
| --- | --- | --- |
| S1 | Prefix linked into a read-only Wine | starts, runs a runtime installer, survives moving and copying the bundle; the shared Wine is byte-identical afterwards |
| S2 | Menu builder into a private folder (replaced, see section 13) | main program, icon and types of 10 installers found; nothing added to the desktop |
| S3 | Dock icon, name, Quit | right for 10 programs, some with a second process |
| S4 | When is an installer finished | 10 installers, some leaving a tray program running; otherwise a visible "The installer is finished" button |
| S5 | DLL matching | 30 winget programs, among them VB6, MFC, Delphi, .NET, Qt: how many start without help, with matching, only after Compatibility |
| S6 | FreeBSD x86_64 | 64-bit; 32-bit before and after the patch, 30 minutes of use |

S5 decides whether the approach is good enough as it is. Report its numbers before phase 2.

## 10. Phases

| Phase | Result |
| --- | --- |
| 0 | S1 to S5, results written into this file |
| 1 | Shared library out of Build. Bottler command line: `-openPath`, then `-catalogBottleName`, with `-noGui` |
| 1b | Rules and settings from our own tests: general rules, `TestedPrograms.plist`; S5 repeated with them to show the gain |
| 2 | Bottler's windows: list, progress, parts, done, log |
| 3 | AppGarden |
| 4 | Compatibility window, part offered after a failed launch |
| 5 | FreeBSD and NextBSD x86_64 (S6) |
| 6 | aarch64; export of an application that needs nothing installed |
| 1 | Menus of Windows programs with classic menus in the global menu bar (section 13); a switch per program |
| Later | Programs that exist only as an MSIX package, unpacked and started directly (section 13) |
| Later | Tray icons of Windows programs go into MenuNext.app, on the `rewrite` branch of `gershwin-developer` |

**Done for phase 2:** on a clean Linux system, without knowing Wine, somebody turns these into applications: Notepad++, 7-Zip, IrfanView, SumatraPDF (portable), KeePass (.NET), and a VB6 program that lacks its runtime. Each opens a document by double-click, has its own Dock icon, quits from the menu, survives a move, and leaves nothing behind.

**Classes** in `Bottler/`: `BTCatalog`, `BTManifest` (winget), `BTProgramFile` (PE reader), `BTPartMatcher` (DLL to part), `BTTestedPrograms`, `BTWineInstaller`, `BTPrefix`, `BTInstallObserver`, `BTBundleWriter`, `BTController`, `BTCompatibilityController`, and the launcher tool.

**Tests**, written first with ObjectTesting, headless: program file reader with small made-up and damaged files, matching, manifest and index parsing, main program choice, bundle writer, linking and repair. The network and Wine are not needed for them. New suites go into `Tests/run-unit.sh`. One `.uitest` per flow.

## 11. Repositories

| Repository | Branch | Access | Role |
| --- | --- | --- | --- |
| `gershwin-desktop/gershwin-components` | `dev` | public | **All work happens here**: `Bottler/` (new), `Libraries/CatalogTaskUI` (new), `Build/`, `AppGarden/`; read `appwrap/`, `PackageManager/`, `Assistants/InstallDevuanRuntime/` |
| `gershwin-desktop/gershwin-developer` | `dev` | public | `Library/Scripts/cloud-setup.sh` prepares a cloud computer; checkout script, DriveUI |
| `gershwin-desktop/gershwin-workspace` | `dev` | public | Read: `Workspace/GWWindowOwnership.h`. A change only if S3 fails |
| `gershwin-desktop/gershwin-eau-theme` | `dev` | public | Read: `AppearanceMetrics.h` |
| `microsoft/winget-pkgs` | `master` | public, MIT | Data only, single files. Never clone it |
| `Devolutions/UniGetUI` | default | public, MIT | Data only: the icon list `WebBasedData/screenshot-database-v2.json` |
| `Winetricks/winetricks` | pinned release | public, LGPL-2.1 | Run, not copied |
| `Kron4ek/Wine-Builds` | release 11.0 | public | Download |

**A cloud session** can do phases 0 to 4: it has Linux x86_64, about 16 GB of memory and 30 GB of disk, and tests on a private display inside the Gershwin system that `cloud-setup.sh` unpacks. It needs full network access, because installers come from the makers' own servers.

It cannot test FreeBSD or NextBSD (phase 5), graphics acceleration, sound, or the feel on a real desktop.

**Rules for the session:** commit to a feature branch from `dev`, never to `main`; push only when told to; install only to SYSTEM; no warnings; BSD-2-Clause header; plain hyphens and US English; braces around every body. No GPL code from other tools (Lutris, Bottles).

## 12. Risks

| Risk | Answer |
| --- | --- |
| DLL names are not enough for many programs | S5 measures it before any window is built |
| An installer never ends | S4 and the button |
| winget changes its format | clear error, the cached list stays, installed applications keep working |
| Wine update breaks a program | version pinned per application |
| Window gets the wrong Dock icon | S3 |
| A rule or tested setting is wrong | both files can be corrected or removed, nothing depends on them |
| A program changes the shared Wine while it runs (stores that install runtimes themselves do) | open: then no application starts until Bottler has repaired it. Copies in place of the links cost 565 MB per application, so perhaps only for stores |
| Disk use | links; the size is shown before installing |

## 13. Spike results

### S5: DLL matching - exact, but not enough as the main way

30 winget programs, the list fixed before any was started. Wine 11.0 with Wine Mono 10.4.1, no graphics card. "Starts" means the first window and mostly one menu or file.

| Outcome | Programs |
| --- | --- |
| Start without help | 20 |
| Need the part DLL matching names | 1 (Karen's Replicator, VB6) |
| Need a runtime that winget names as a dependency; matching reports nothing | 2 (HandBrake, Subtitle Edit) |
| Need the part named by the first launch | 0 |
| Need Compatibility | 3 (PhotoDemon, WebCopy, Obsidian) |
| Do not start | 4 (TagScanner, Circuit Diagram, Paint.NET, Kodu Game Lab) |

- As planned, 23 of 30; two of them only when the installer is shown.
- What matching reports is right: 2 libraries, both real, no false alarm for a main program. Wine has its own Visual C++ runtimes, so little is missing.
- 5 of 30 silent installations failed or hung. That cost more programs than missing DLLs.
- What would help, by gain: winget dependencies before the installer (without the Visual C++ runtimes Wine has), an own way out when an installer fails, `runtimeconfig.json` also inside the program file, the original DLL after a crash inside Wine's, .NET Framework 4.8 when Wine Mono fails. With all of it 26 of 30, but most of these ideas come from the same 30 programs.
- Large parts need their size shown first: `gdiplus` 1.4 GB, .NET Framework 4.8 adds 889 MB. VB6 was 317 MB with a newer winetricks; ours loads a small file from `web.archive.org`, which this test computer cannot reach.
- **Built since then:**
  - Installers no longer see Wine's `powershell.exe`, which does nothing and reports success. Installers of Electron programs took that for "the program is running". draw.io, Joplin, MarkText and Bitwarden failed for this reason (exit 2), as Obsidian did; all five install now. The first four were started and work, Obsidian not started again.
  - A silent installation that fails is started again with its windows (Bulk Rename Utility: "Ignore", then it works). One that shows no window, writes nothing and needs little of the processor for 60 s counts as hanging and gets the same; this case is only tested with a script.
  - Karen's Replicator did not hang: it asks in a small window, which S5 had missed. Bottler now says that a window waits for an answer. Its VB6 runtime could not be loaded here, see above.
  - The .NET runtime is found by `runtimeconfig.json`, beside the program or inside of it: HandBrake from a plain file gets .NET 10 without the list.
  - The size of a part is shown from 10 MB on.
  - Seven programs that installed before still do.
- Only two VB6 programs could be tested, and none that needs MFC, OCX or DirectX parts.

Measured 2026-12-22 with Wine 11.0 in the Gershwin system on a private display.

### Phase 1b: rules and settings from our own tests

**52 well-known programs**, chosen by us, installed without windows and watched for 30 s on a private display without a graphics card. With Wine 11.0:

| Outcome | Programs |
| --- | --- |
| Start and look right | 24 |
| Start with a shipped setting (Geany) | 1 |
| Start only with Wine 12.0-rc2 | 11 |
| Fail with both: crash or empty window (Krita, Signal, Blender, Spotify, Zotero, Epic Games, GOG Galaxy) | 7 |
| Fail with both: the installer does not finish (Discord, Chrome, calibre, TeamViewer, Acrobat Reader) | 5 |
| Bottler has to ask which program is meant, not tried further (Git, DB Browser) | 2 |
| Download gone (AIMP, Kindle) | 2 |

- **Popular proprietary programs** (2026-12-23), 25 without a Linux version, chosen by downloads and by good reports of others. These install and show their window: WinRAR, Total Commander, PDF-XChange Editor, Winamp, Amazon Music, reMarkable, WizTree, PotPlayer, PDFgear, CPU-Z, FastStone Image Viewer, EditPlus, EmEditor, UltraEdit, mIRC, WPS Office. PDF24 Creator installs and asks which of its two programs to use. Marked as failing: paint.net, Revo Uninstaller. MediaMonkey shows no window, which may be due to the missing graphics card. HxD and Algodoo could not be downloaded here (their servers refuse), and Internet Download Manager and Directory Opus have other files at their address than the list describes. Which menus reach the menu bar is in `Menu/TESTED-PROGRAMS.md`.
- **28 more** the same day. These open: Everything, Mp3tag, Exact Audio Copy, UltraISO, XnView Classic, iTunes, Kobo, Scrivener, MobaXterm, TeraCopy, Figma, Notion, Stickies, foobar2000. GoldWave, Bulk Rename Utility and BaseCamp ask something in their own installer and were not followed further; ACDSee and BrickLink Studio did not finish installing in 4 and 18 minutes. Marked as failing: PSPad, TreeSize Free, XYplorer. Undecided: ImgBurn stays at "Loading", UltraViewer ends at once, Ubisoft Connect shows an empty window. The servers of AIMP, Kindle, GPU-Z and Guitar Pro refused the download here.
- **Wine matters more than settings.** Wine 12.0-rc2 starts 11 more of them: Telegram, qBittorrent, Transmission, Anki, KeePassXC, Zoom, OBS Studio, Foxit Reader, Wireshark, MKVToolNix, Stellarium. Most are made with Qt 6 and miss `icuuc.dll`, which Wine has since 11.5 and `winetricks` cannot supply. None that ran before stopped running. Once 12.0 is released it should replace 11.0.
- **Known needs are mostly out of date.** 30 more programs that are said to need extra parts, and to run well with them, were installed without any. 17 start as they are, 3 need a setting that is now shipped, 3 are not helped by the parts either (eDrawings, WinAuth, osu!), 7 could not be tested (downloads gone or changed, Visual Basic 6, installers that did not finish here). So the file stays small: it holds only what our test confirmed with and without the setting.

| Setting in `TestedPrograms.plist` | Without it | Costs |
| --- | --- | --- |
| Geany: `PANGOCAIRO_BACKEND=fc` | texts unreadable | nothing |
| Scrivener: Wine's `sapi` hidden | stays at "Loading fonts" | nothing |
| WebCopy, Kinovea, HEC-RAS, Adventure Game Studio, ChanSort: .NET Framework 4.8 | quits, quits, error message, empty boxes, error message | 889 MB |

- The file also names 18 programs that did not work, and Bottler warns before it downloads one: the 11 that need Wine 12, PCSX2 (`icuuc.dll`), Spotify and the 5 whose installer does not finish. The other failures were seen only without a graphics card, so they get no warning until they are tested with one. After every change of Wine these entries have to be tested again.
- The same variable that helps Geany stops Inkscape, so it is no general rule.
- **17 further programs** with less usual needs, as they are: 8 start (Foxmail, GRLevel3, PL/SQL Developer, Google Earth Pro, RootsMagic, NewsLeecher, QQMusic, Jw_cad; the last two needed the font rule below). WinMerge starts without the texts of its menu bar, a bug of Wine 11 and 12. Kinovea and HEC-RAS need .NET Framework 4.8. PCSX2 misses `icuuc.dll`. OpenOffice asks which of its programs is meant. Cube 2 starts through a `.bat` file, which Bottler does not take yet. Rockstar Launcher reports an error, the Battle.net installer crashes, TIM's download is refused.

**What Compatibility (phase 4) should offer**, since nearly all known needs are one of these: fonts, a part (DirectX, MSXML, .NET, Visual C++), an older Windows version, a desktop of its own in a fixed size (old games), windows without a frame, a library of Wine hidden, drawing without graphics acceleration (DirectDraw, WPF) and a Chinese or Japanese system language.

**General rules that came out of it**, all built:

- Installers see neither Wine's `powershell.exe` nor its `winedbg.exe`: a helper that crashes no longer stops the installer with a window (Zoom, Foxit Reader).
- With several programs in one installer the one named like the product is taken without a question (LibreOffice, Firefox, PeaZip, Inkscape). Git and DB Browser still ask, rightly.
- Shortcuts written by Windows Installer hold short names (`PXCE~QZ3.EXE`), which are matched the way Wine makes them (PDF-XChange Editor).
- Classic Windows fonts get the matching font of the desktop (`Fonts.plist`). Before, one font stood in for all of them, so Courier New and Consolas had letters of different widths. Now Arial, Times New Roman and Courier New are as wide as the originals, and Chinese, Japanese and Korean texts appear when the desktop has its font for them.
- A part can leave an older Windows version behind (.NET sets Windows 7), and programs then refuse to start. It is set back to 10 after each part.
- A classic .NET program that fails in Wine Mono often runs with .NET Framework 4.8. At 889 MB it is not installed on suspicion; Bottler should offer it after a failed start (phase 4).

**Left for later:** Bottler says nothing while it waits for another Bottler to finish installing a part; it notices only after the download that an application of this name already exists.

**S5 repeated.** The ten programs that did not simply start were tried again, the other twenty not:

| Program | Before | Now |
| --- | --- | --- |
| HandBrake, Subtitle Edit | with a runtime | without help |
| Obsidian | only after Compatibility | without help |
| WebCopy | only after Compatibility | with the shipped setting |
| Bulk Rename Utility | installer shown, "Ignore" | the same |
| TagScanner | does not start | the same; runs with Wine 12.0-rc2 |
| PhotoDemon | after Compatibility | not testable: Visual Basic 6 comes from `web.archive.org`, not reachable here |
| Circuit Diagram | does not start | the same, also with .NET Framework 4.8 |
| Paint.NET | does not start | its installer does not finish |
| Kodu Game Lab | does not start | the same, XNA 4.0 cannot be installed (its `ngen.exe` is missing) |

Without a visit to Compatibility 25 of 30 now start (before 23), with Wine 12.0-rc2 26. The Visual Basic 6 program counted in both was tested only before.

### Phase 2: Bottler's windows in a real session

A new user account, the whole desktop on a private display, installers opened by double-click:

| Program | Installed | Dock icon and name | Document by double-click | Quit from the menu |
| --- | --- | --- | --- | --- |
| 7-Zip | yes | yes | no, it registers types only after they are ticked in its options | yes, also Command-Q |
| IrfanView | yes | yes | yes | yes, also Command-Q |
| KeePass | yes | yes | type registered, not opened | yes |
| SumatraPDF (portable) | yes | yes | no, a portable program registers nothing | yes |
| Notepad++ (from the list) | yes, without a desktop session | not tried here | not tried here | not tried here |

- The 199 MB of shared software took about 10 s here; the Dock icon shows the progress. Two installers ran side by side.
- IrfanView and 7-Zip still started after they were moved. No process was left after quitting. Outside the application only a log in `~/Library/Logs`, the document icons and the shared software remain.
- **Not done:** a Visual Basic 6 program that lacks its runtime. The runtime comes from `web.archive.org`, which this computer cannot reach.
- **Open:** types a program registers later need a second look at its registry (7-Zip). An application outside the Applications folders is called by its class in the menu bar ("7zfm"). WindowManager gives a title bar to small helper windows that ask for none (SumatraPDF, tray icons).
- `Bottler/Tests/bottler.uitest` runs the list, a file that is no program, and a program without an installer.

### Every program test also checks the menu bar

Results and what to check are in `Menu/TESTED-PROGRAMS.md`, one row for each program.

### S1: linked prefix - passes with one change

Tried with Notepad++ 8.9.9.1 and the Visual C++ runtime 14.52 (x64 and x86).

| | |
| --- | --- |
| New prefix | 549 MB, made in 7 s |
| Files identical to Wine's | 1745 files, 536 MB |
| Left after linking | 112 files, 3 MB, about 10 MB on disk |
| Whole bundle with Notepad++ | 33 MB |
| Start | 1.4 to 1.7 s |
| After moving to a path with spaces, and after copying | starts and draws correctly |

- **Failed as planned:** a read-only shared Wine is not protected. The runtime installer, run on a linked prefix, changed 19 shared DLLs: Wine clears the read-only flag through the link, which it may do because the files belong to the same person.
- **What works:** turn the links back into copies before every installer or part (0.9 s), run it, link again. The shared Wine was byte-identical afterwards.
- A program that replaces a system DLL while it runs could still write through a link (not tried). The launcher therefore checks the sizes and times of the shared Wine before it starts, and Bottler repairs it.
- The links are absolute; a Wine folder that moves needs new links.

### S2: main program and documents - passes with another source

Ten installers, three more for comparison, then four with the rule frozen beforehand.

- The Wine build we take has no menu builder. The shortcuts and the entry in the list of installed programs name the right main program for 10 of 10, 3 of 3 and 4 of 4. No single source does: one installer writes no shortcut, one names no icon, three write several shortcuts.
- The person has to be asked for two of the 17: PuTTY (four programs) and AutoHotkey. The likely answer is preselected.
- An icon was found for all ten. Types: a program can register itself as the one that opens a type, or only offer to; both count.

### S3: Dock icon, name, Quit - passes with a launcher that keeps its processes

Tried with Notepad++, 7-Zip, SumatraPDF, PuTTY, KeePass, HeidiSQL, VLC, WinMerge, Firefox and VSCodium, started through Workspace. The bundles have 16 to 669 MB.

- **Dock icon and name:** right for all 10. The icon has to be the largest picture of the first icon group; the window class is the exe name in lower case.
- **Second processes:** with a plain launcher a detached one ends up without an owner. With the subreaper it stays with its application.
- **Quit from the menu bar:** 7-Zip, Notepad++, VSCodium and Firefox close their windows in 0.3 to 0.4 s. The Dock's dot stays another 3.5 to 5 s, until Wine's own services end. WinMerge hangs when quitting, also in Wine without Gershwin. Not measured for the other five.
- **Needs a change in `gershwin-windowmanager`:** when a Windows program loses the focus, Wine asks the window manager to activate the root window. It obeys, no window is active, and the menu bar shows the wrong program. Ignoring such requests made 9 of 9 activations right.
- **Documents** open in the running program too: the launcher answers Workspace's requests itself (0.3 to 0.45 s with SumatraPDF and Notepad++). "Quit" in the menu bar and a click in the Dock work.
- **Document icons and types** measured: SumatraPDF 30 types with 3 icons of its own, VLC 121, 7-Zip 40 with 27 icons once its associations are turned on, Notepad++ none. The desktop's own applications stay the default for their types.
- **Open arguments:** what a program registers for opening a document goes into the Info.plist, by extension. VLC (`--started-from-file`) opens a second file in the window it has.
- **Programs without windows** (PSFTP) run in Wine's console window, which belongs to the application (`conhost.exe`).
- Left to do: several files opened at once lose all but the first while the program is starting, because Workspace asks only once (`openFile:withApplication:andDeactivate:` in `gershwin-workspace`; somebody else fixes it). Types that a program registers later (7-Zip) need a second look at the registry when it ends.
- **Exit status:** Workspace shows every status but 0 as an "Application Error". Windows programs end with any number, so the launcher reports only a Wine that did not start.
- **Open:** a tray icon (KeePass) appears as a small stray window until there is a tray. Windows programs believe that they run as administrator; some put that into their title or warn about it.

### S4: when an installer is finished - passes

13 silent runs, 10 with windows, 2 uninstallers.

- **Rule:** finished when its first process has ended and for 2 s no process of an installer is left. Wine's own processes and programs that were just installed do not count. Right in all 25; costs 2 to 3 s.
- The first process alone was wrong for both uninstallers. Waiting for all of Wine never returned in 11 runs, because the new program or its tray icon was running.
- The button is still needed for an installer that waits in a window nobody sees.
- Exit codes arrive with their low 8 bits only (3010 as 194), and zero does not prove success, so Bottler also checks that the program is there.
- Without a display Inno Setup and burn installers fail even when silent.

### Menus in the global menu bar - possible for classic Windows menus

Tried with a prototype and 18 programs. Notepad++'s menus appeared in the menu bar, a click there made a new document, a shortcut worked, and dimmed items were right when a menu opened.

| Result | Programs |
| --- | --- |
| Menu read completely, the bar in the window hidden (9) | Notepad++, 7-Zip, IrfanView, AkelPad, Double Commander, MPC-HC, WinDirStat, Code::Blocks, HeidiSQL |
| Partly readable, bar cannot be hidden (3) | VLC, KeePass, WinSCP |
| Nothing usable (6) | SumatraPDF, foobar2000, Audacity 4, GIMP, Firefox, VSCodium |

- Wine lets no other process read the contents of a menu, so a small DLL has to run inside the program, in a 32 and a 64-bit version. Reading a menu takes 4 to 75 ms.
- Design: a helper for each kind of program reads menus and starts commands; the launcher passes them to Menu through its Distributed Objects interface, for which Menu needs no change and no D-Bus is needed. A program without a readable menu keeps its own bar.
- To solve: a menu announced late showed only after the window got the focus again; new states have to be sent on every press of the menu bar; commands have to be held back while a dialog is open; the hidden menu still opens with Alt; a helper that ends has to take its hooks along. Stability over hours was not tested, and every program needs a switch to turn it off.
- **Built** (`Bottler/Launcher/BTMenu*`, `Bottler/WindowsMenus`), on unless `BottlerGlobalMenu` is NO in the application's Info.plist. Every application Bottler makes carries the helpers (33 KB). They are kept built in the repository, because the build machines have no compiler for Windows; `gmake windows-helpers` makes the same bytes again.
- Checked with applications made by Bottler: the menus of 8 programs are in the menu bar and gone from the window; Code::Blocks was seen only with the version before, because its first-start questions were not passed this time. HeidiSQL showed no menu anywhere in 1 of 8 starts; the cause is not known.
- Menu needed one fix: a menu that came late was not shown while Menu showed only the one it adds itself.
- **Qt programs** draw their own bar, but Qt 6 makes a menu of Windows when started with `-platform windows:menus=native`. The launcher adds that when the program file names Qt's menu bar class, which finds Qt built in and Qt in libraries beside it. LeoCAD and Mumble have their menus in the menu bar that way. With Wine 12.0-rc2 qBittorrent and MKVToolNix make the menu of Windows too. VLC does not: its Qt 5.6 is older than the option. The variable `QT_QPA_PLATFORM` did nothing for VLC and LeoCAD.
- Programs with the newer XAML menus: Wine 11.0 has almost nothing of `windows.ui.xaml`, so the older kind does not run at all. The newer kind (WinUI 3) was not tested.

### Programs from the Store - partly possible, small gain

- 240 of the 17,530 listed programs (1.4 %) exist only as MSIX or APPX. 166 of these are real programs (0.95 %), the rest are components, extensions and Linux systems. How many exist only in the Store itself is unknown, because the list does not contain it.
- Bottler does not download from the Store: the official way needs a Microsoft work account, and the standard license covers use on Windows devices and consoles only.
- MSIX packages whose address winget gives were unpacked and started, 8 programs: ImageMagick and Charles work; MyMoney.Net, ImageGlass and Firefox fail on gaps in Wine that have nothing to do with the packaging; Windows Terminal, WinGet Studio and Screenbox need parts of Windows that Wine does not have (XAML, `icu.dll`).
- WinUI 3 and UWP programs do not run, also not on the development version of Wine (12.0-rc3).
- Bottles and winetricks closed such requests as not planned. Nothing was found in the descriptions of Lutris, Heroic, PlayOnLinux, Proton and umu-launcher. Two young projects that change Wine claim support for UWP; neither was tried.

Steps: first say why a program is not offered, and look for the maker's classic installer (about a day). Later ordinary programs without XAML, up to about 80, of which perhaps half would work (one to two weeks). WinUI 3 is tried again with each Wine version. UWP is not planned. Effort and gain are guesses.

Text for a program that cannot run: "Windows Terminal cannot be used here. It needs parts of Windows that are not available yet."
