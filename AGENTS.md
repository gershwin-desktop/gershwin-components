# AGENTS.md

GNUstep/Objective-C desktop components (Menu, pref panes, apps) for the Gershwin
desktop. Built with GNUstep Makefiles and ARC (`-fobjc-arc`,
`-fobjc-runtime=gnustep-2.0`). The whole stack ships in `/System`; installs go
to the SYSTEM domain unless noted.

## Build / install

- Depends on the full Gershwin/GNUstep stack in `/System`. The top-level
  `GNUmakefile` only dispatches to subdirs; it does not build the GNUstep libs.
- Build all (except library consumers): `gmake`
- Build one component: `cd <dir> && gmake`
- Install all: `sudo gmake install` — installs `Libraries` and the
  `PackageManager` framework first, then builds the **library consumers**
  (`LIBRARY_CONSUMERS` in the top-level `GNUmakefile`, among them `AppGarden
  Bluetooth Bottler Build Display Keyboard Menu MIDI Network Sound Whisper`) and
  `PackageManager/OnDemand`, which `gmake` alone skips because they link
  the shared libs. So a changed
  component only compiles during `install` if it links a backend from
  `Libraries/` or the `PackageManager` framework.
- Install one component: `cd <dir> && sudo gmake install
  GNUSTEP_INSTALLATION_DOMAIN=SYSTEM`
- Clean: `gmake clean`. Root-owned build artifacts (`obj/`, `.app`, `Build`)
  must be `sudo rm -rf` before a clean rebuild.
- Never install to LOCAL; after installing verify nothing of ours landed in
  `/Local`. Menu must go to SYSTEM (`Menu/GNUmakefile` hardcodes
  `Menu_INSTALL_DIR=/System/Library/CoreServices/Applications`).
  The apps and libraries Build compiles from its catalog are the exception:
  Build installs them system-wide into LOCAL (`/Local`), passing
  `GNUSTEP_INSTALLATION_DOMAIN=LOCAL` to every install.

## Repository layout

- Flat: each top-level dir is a component (app, pref pane, bundle, or tool).
- `Menu/` is Menu.app, the desktop's menu bar: `ARCHITECTURE.md` describes
  its parts, `PROTOCOLS.md` the ways programs hand it their menus,
  `STATUS-ITEMS.md` the status items and `QUIRKS.md` the special cases the
  source comments cite by id (Q001...). `Sources/` holds the application,
  `Sources/Common` the files other components compile or link too
  (`GNUStepMenuIPC.h` for Bottler and the toolkit modules, the backlight
  backends for `Libraries/BacklightBackend`, `PrimaryMonitor` kept the same
  as the rule of Filer's `Platform/GWMonitors`), `StatusItems/` the status item bundles,
  `ToolkitModules/` the modules below, `Resources/Icons` the status item
  icons and `Tools/tiffpages` the helper that renders them.
- `AppImageUpdate/` is Update.app (in Applications/Utilities): it updates
  AppImages in place with zsync: AppImages,
  ISO images that name their updates in the place of a type 1 AppImage,
  `.zsync` files and files with one beside them are dropped on it; it uses
  Build's progress window (`Libraries/CatalogTaskUI`) and shows the icons
  Filer keeps (GWCore framework, gershwin-filer). `ThirdParty/zsync2` is linked into the
  helper `Helper/zsync2-update` (a process of its own: zsync2 calls `exit()`
  and can only be canceled by killing it), which needs libcurl and OpenSSL;
  the same program, started through `sudo -A`, makes the new file in a folder
  the user cannot change, hands it over open (`SCM_RIGHTS`) to be filled by
  the download, and renames it at the end (`AUInstaller`): nothing else runs
  as root and nothing is copied. Progress reaches 100% only once the file and
  its folder are synced;
  `Helper/compat` stands in for cpr and libgcrypt. `Tests`: `gmake -C
  ../Helper`, then `gmake` and run `./obj/t_*`, headless.
- `SystemPreferences/` is the preferences application and the
  PreferencePanes framework the panes link (`SystemPreferences/SPEC.md`).
  The install puts the framework in place before the other components.
- `Libraries/` holds shared backends (`SoundBackend`, `NetworkBackend`) that
  `Menu`, `Network`, `Sound`, `Whisper` link against.
- `MediaRemote/` is how the menu bar and programs steer media players over
  Distributed Objects (`PROTOCOL.md`). A program that plays media serves
  `GSMediaPlayer2` with `GSMediaPlayer2Server` (Player and SoundLibrary
  do), which registers a name of its own and tells Menu (`GSMediaControl`,
  `-addPlayer:`); Menu keeps no list of programs, so never add one there.
- `Libraries/BluetoothBackend/` packages the Bluetooth pane's backends
  (sources stay in `Bluetooth/`) as libBluetoothBackend, linked by the pane
  and by Menu's Bluetooth status item.
  On NetBSD the backend drives `Bluetooth/netbsd-bluetooth.c`, a tool with the
  command line of NextBSD's `bluetooth(8)`; keep its output formats the same.
- `Libraries/CatalogTaskUI/` holds what an application that installs programs
  from a list needs, linked by `Build`: the list cell (`BWListCell`, for
  entries that adopt `BWListEntry`, with their icon when they answer `-icon`),
  the loader of those icons (`BWIconLoader`), the filter field whose arrow keys lead
  into the list (`BWFilterField`), the download that keeps a cached copy by
  ETag (`BWCachedDownload`, Foundation only), the progress window with its
  row and time
  estimate, and the log window. Manual retain/release. Its texts are looked
  up in the main bundle, so an application that links it carries the keys
  its `NSLocalizedString` calls name in its own `Localizable.strings`.
  `Tests/` compiles the sources in and answers downloads from a web server
  on the loopback address.
- `Bottler/` turns Windows programs into ordinary applications in
  `~/Applications`, each with its own Windows folder, on one shared Wine
  below Application Support (`Resources/Wine.plist` says which version, from
  where and with which SHA-256). Manual retain/release, Foundation only so
  far: `BTCommandLine` is the terminal interface (`Bottler -h`),
  `BTInstallation` does the steps, `Launcher/` is the program copied into
  every application (it ends Wine with the program and answers the
  desktop). `WINDOWS-APPS-PLAN.md` holds the plan and what was measured.
  `Resources/TestedPrograms.plist` holds settings single programs need, only
  what our own test with and without them confirmed (`BTTestedPrograms`),
  and which programs opened their window without any (`Works`): AppGarden
  lists these first.
  `Resources/Fonts.plist` says which font of the desktop stands in for
  which font of Windows, in every new application (`BTFontRules`).
  Every installation writes `~/Library/Logs/Bottler/<date> <name>.log`
  (`BTLog`): start Wine and other programs through `+[BTLog
  launch:collectingOutput:]`, not `-launch`, so their output gets there.
  Never put a file named like `c:` into an application: Foundation drops
  the name as a drive, and removing the folder then never ends
  (`-[BTPrefix prepareDrivesWithError:]`). Not built on OpenBSD.
  Its Wine is a Linux build: FreeBSD and NextBSD on amd64 run it through
  the Linuxulator, always in layers (below), which bring every library from
  Debian packages: never require anything to be installed below
  `compat.linux.emul_path`. The system has to have Linux's `/proc` mounted
  there; `BTLinuxLayer` only checks it and Bottler says so in an alert,
  it never mounts anything or loads the module. On NextBSD a task first asks
  to raise `kern.elf64.pie_base` (`sudo -A`, nextbsd-kernel#535). 32-bit
  programs are refused there (#534), and `FlushFileBuffers` fails in Windows
  programs (#533).
  On Linux, unless switched off in the preferences (`BTSettings`), applications
  are made in layers (`BTLayeredStore`, `BTLayeredPrefix`): files of a program
  are then in several folders, so ask `BTPrefix` for `writableDirectory`,
  `driveFolders` and `userName`, never build paths from `directory`.
  `Layers/README.md` says how to try it.
- `AppGarden/Windows/` is all of AppGarden that deals with Windows programs
  (Bottler's list, which Bottler installs). `gmake windows_programs=no`
  builds AppGarden without it (default yes, no on OpenBSD; `gmake clean`
  when changing it). Keep it that way: only `Windows/windows.make` and one
  `#ifdef AG_WINDOWS_PROGRAMS` in `AGAppDelegate.m` connect the two, the
  rest goes through `AGAppSource` and what `AGWindowsApp` overrides of
  `AGApp`; texts go into the folder's own `Windows.strings`. It compiles
  Bottler's parser sources (`Windows/bottler.make`), so a new source file
  these need is added there. `Windows/Resources/WindowsIcons.plist` names
  icons not to be shown: `RejectedMatches` by identifier (UniGetUI's short
  name means another program), `RejectedPictures` by the SHA-256 of the file
  (placeholders, or right only for the identifiers beginning with
  `RightFor`). Look at the picture before adding one.
- `Libraries/PaneTabs/` (libPaneTabs) is `TabbedPane`, the superclass of the
  panes made of tabs (Display, Keyboard). Each tab is a controller with the
  `PaneTab` protocol: `+isCompatible` decides whether it is usable (the tab
  shows `+compatibilityReason` otherwise, the pane stays usable), and timers
  run only between `-tabDidShow` and `-tabDidHide`.
- `Display/` is the Display pane: the tabs Display and Color (sources and
  tests in `Color/`, which builds nothing itself). The Color tab is there
  only when the pane is built with lcms2.
- `Keyboard/` is the Keyboard pane: the tabs Keyboard, Shortcuts (sources
  and tests in `GlobalShortcuts/`, which builds nothing itself; its defaults
  domain is still `GlobalShortcuts`) and Modifier Keys (the
  `GSFirst...Key`/`GSSecond...Key` defaults of `NSGlobalDomain`).
- `Libraries/MIDINetworkBackend/` keeps its sources in its own directory
  (shared by the `MIDI` pane and the `networkmidid` daemon): models,
  `MIDINetworkState` (the consistency rules every backend and the daemon
  use), the `MIDINetworkBackend` protocol, the networkmidid client (Distributed
  Objects, contract in `CONTROL-INTERFACE.md` and `MIDINetworkControl.h`)
  and a simulation backend. `defaults write
  io.github.gershwin-desktop.MIDINetwork Backend simulation` makes the pane
  use the simulation. Type names say network MIDI, never the wire protocol.
- `Menu/ToolkitModules/` hands the menus of GTK, Qt, Java, Tk and some egui programs to
  Menu (`make`, not GNUstep Make; its README says how each works). `gtk/tray.c`
  and `qt/tray.c` give Menu the appindicator and `QSystemTrayIcon` icons over
  `Libraries/StatusBar/SBRemoteProtocols.h` (Foundation only, no AppKit in a
  module). `egui/`
  serves released storytold programs through their own control server: keep
  `egui/preload.c` free of exported symbols and dependencies, since every
  program of the session loads it, and never print or export the token. A
  program goes into the `kPrograms` tables of `preload.c` and `menu.m` only
  after its released binary was run with and without the module; the README
  names those that stay out and why.
  `java/` serves Swing programs from a preload under the same rules, through
  JNI functions called by index: no JDK at build time, no `jni.h` copied, and
  Swing touched on the event dispatch thread only. `tk/`
  works from inside the Tcl interpreter: `tk/preload.c` may export
  `Tcl_CreateInterp` and nothing else, for the same reason. The
  environment that loads the modules is added by Filer to each program it
  starts; the table is in gershwin-filer
  (`Filer/Resources/ToolkitEnvironment.plist`), so a new module needs an
  entry there. GTK programs without a
  menu bar show the menu buttons of their header bar; which menus that makes
  is `gtk/headerrules.c` (no GTK in it, `t_HeaderMenus`). `make check` there runs the
  unit tests and the end to end runs on private Xvfb displays; the Java part
  needs a JDK and is skipped without one (`GAD_JAVAS` adds java commands).
- `MIDI/` is the MIDI pane (Other category), built in code; everything it
  shows comes from `MIDIPaneViewState` (Foundation only) and one `-render`.
- `PackageManager/` builds the `PackageManager.framework` (cross-distro package
  install/uninstall, AppImage download into the user's home, + the bundled
  header database in `Resources/headers.db`).
  It installs to `/System/Library/Frameworks`; `AppGarden`, `Build` and
  `PackageManager/OnDemand` link it system-wide (no embedding). `OnDemand` and
  `Placeholders` are built and installed only during `install`.
- What Build installs keeps its program in `App.app/<platform>/App`, with
  `Build/Resources/launcher.sh` as `App.app/App` (no patches in GNUstep:
  the launcher sets `GNUSTEP_TARGET_DIR`), and its sources in
  `Resources/Sources` with `GWBuild.plist` (`GWBundleSources`). When no
  platform fits, the launcher runs `Build -buildBundle App.app`, which compiles
  them without asking in a temporary copy (makefiles fill `./Name.app`, so no
  `GNUSTEP_BUILD_DIR`); the sources keep `.git` where there are submodules.
  Options `BuildCopiesSources` (default
  YES) and `BuildSourcesOnly` (no program until first opened); whoever needs
  a runnable program passes `-BuildSourcesOnly NO`.
- A placeholder whose program is compiled from source has a `build`
  dictionary in its `Install.plist` with the keys of a catalog entry
  (`Name` = the placeholder's name, `GitURL`, `MakefilePath`, ...).
  OnDemand hands the plist to `Build -buildPlist`; no catalog is read
  (`Placeholders/Utilities/Maps`).
- Preference panes that need packages ship a `Dependencies.plist` (packages
  plus `os_overrides` per distribution, the shape Profiler and DiskUtility
  use); `PackageManager/OnDemand.bundle` offers the install when the pane is
  selected, so the pane must stay visible (`+isCompatible` YES) without the
  tool. A pane with per-feature packages (Sharing) ships
  `Dependencies-<Feature>.plist` and asks OnDemand
  (`+installPackagesFromPlistAtPath:title:`, looked up by name at run time)
  when the feature is switched on.
- `Sharing/publishd.c` is a small C daemon, started at boot by the init
  system (`publishd.service`, `publishd.rc`, `publishd.openbsd`,
  `publishd.init`, installed by `publishd-install.sh`), that asks
  `sharing-helper` which services run and announces them with
  avahi-publish-service or dns-sd, so the computer is found before anyone
  opens the pane. While its pid file is alive the pane announces nothing
  itself. `Sharing/Tests/t_Publishd` runs it against a stand-in helper.
- `Sharing/service-control.c` turns the pane's system services on and off
  for good (now and at boot) with whichever init system runs the computer:
  systemd, sysvinit, OpenRC, runit, s6, dinit, FreeBSD rc, rcctl, launchd.
  sharing-helper uses it, Setup Assistant through the helper.
  `Sharing/Tests/t_ServiceControl` checks each one below a scratch root
  with a stand-in runner.
- `make_appimage/` is a GNUstep tool (`make_appimage`, `make_standalone`) that
  packs built `.app`/`.bundle` dirs into self-contained AppImages; uses
  `appimagetool` + `patchelf`.
- `overlay-run/` (Linux x86_64, FreeBSD and NextBSD amd64; plain C without a
  C library) runs a program with folders taken from others
  (`OVERLAY_MAP=FROM=TO[:FROM=TO]`, `OVERLAY_PROGRAM`) without root or mounts.
  It rewrites the syscall instructions (no seccomp): `os_linux.c` those of
  every object mapped, `os_bsd.c` those of libc only (patching big libraries
  broke programs). `scan.c` finds them, told by `ehranges.c` where functions
  are, only when the unwind tables cover most of the code (musl has next to
  none). On Linux programs from outside the mapped folders that a program
  starts stay overlaid too (not set-id, capability or foreign ones); on the
  BSDs they run without the overlay. FreeBSD and NextBSD also build `overlay-run-linux` for
  their Linux layer. PackageManager's install installs it. `gmake check` runs
  `Tests/`. OpenBSD cannot run it.
  `PackageManager/GWBundleBuilder` uses it for application bundles made of
  FreeBSD packages: where a placeholder's `Install.plist` has a `bundle` key
  (`program`, optional `libraries`, `environment`: variables the program starts with), OnDemand builds `~/Applications/<name>.app`
  instead of installing, and NextBSD gets placeholders only for those.
- `CursorTheme/` draws the cursor theme "Gershwin" (`makecursors.c`, plain C
  and libXcursor, shapes as distance functions, no images in the tree) at
  every size from 24 to 96, installed to `/System/Library/Icons/Gershwin`.
  libXcursor does not search there by itself (`XCURSOR_PATH`,
  `XCURSOR_THEME`).
- `svgconvert/` is a C++17 command line tool (lunasvg and plutovg vendored
  in `ThirdParty/`, MIT) that renders SVG to PNG and takes ImageMagick
  convert's SVG options (`-background -density -size -resize -gravity
  -extent`). appwrap, the Menu build and AppGarden's `gmake icons` use it,
  so no system needs ImageMagick or librsvg. Built with `ctool.make` (no
  Foundation), installed to `/System/Library/Tools`, before the other
  components by the top-level install; never install it as `convert`. Keep
  the vendored files unchanged; `svgconvert/README.md` says how to update them.
- `AddressBook/` is the address book every program shares:
  `AddressBook/Framework` builds `AddressBook.framework` (ARC) with the
  common address book interface (`ABAddressBook`, `ABPerson`, `ABGroup`,
  `ABMultiValue`, `ABSearchElement`, the `kAB...` names), written clean-room
  from the published interface: never copy headers, comments or files of
  another implementation, only keep the names compatible. Cards are vCard
  3.0 files in `~/Library/Address Book/People`, groups property lists in
  `Groups`; a save rewrites `.changed`, which other address books notice.
  `ABExtensions.h` holds what the desktop adds (display and sort names,
  multi-card vCard files, the directory, `ADDRESSBOOK_DIR` overrides it).
  The framework also has the views `ABPersonView` and `ABPeoplePickerView`;
  `AddressBook/App` is the Address Book application, which links the
  framework built in the tree.
- `Mail/` is the mail application, adopted from Mail2 (MIT) and written
  with manual retain/release (no ARC, keep it that way there). It builds a
  subset of libetpan from `Mail/ThirdParty/libetpan` (BSD, compiled with
  `-w`, keep those files unchanged) and does TLS itself on OpenSSL
  (`Sources/MailTLS.c`); it links only libraries every supported system
  already has (OpenSSL/LibreSSL, SQLite, libxml2, zlib, libdispatch), and
  `AddressBook.framework` (the one built in the tree when there is one,
  see `Mail/system.make`; the top-level makefile builds AddressBook first).
  HTML mail is shown as text until the desktop has a web view.
- `UIBridge/` is a DO-based UI-driving server (separate from the DriveUI
  uitest tooling, which moved to gershwin-developer). Do not conflate them.

- `DiskUtility/` shows ZFS pools, volumes and snapshots as a user thinks of
  them; `Documentation/ZFS.md` says which word stands for what (never say
  dataset, vdev, scrub or export in the window) and holds the safety rules.
  `DUZFSStorageBackend` wraps the backend of the platform, and every change
  to a pool is a `DUZFSAction`. `DiskUtility --mock --mock-zfs` shows
  invented disks and pools; nothing real is touched.
- `Torrent/` is a BitTorrent client with the UI of Transmission-Qt on
  libtransmission. It brings a pinned libtransmission of its own, from the
  Retransmission fork (`./build-libtransmission.sh`, into `ThirdParty/`,
  ignored by git), so the
  top-level build skips it (`.DISABLED`). One client class
  (`TorrentRpcSession`) talks RPC to the engine in the program or to a
  daemon. Tests: `Torrent/README.md`.

## Target file pitfalls

- Cross-platform blocks fall back on `UNAME_S` (Linux/FreeBSD/NextBSD/OpenBSD).
  Keep every platform's branch working; CI builds FreeBSD, Arch, Debian, OpenBSD.
- Menu icons: edit the `.svg` sources in `Menu/Resources/Icons` (named in
  `ICONS` of each status item's GNUmakefile in `Menu/StatusItems`).
  The build renders each into a two-page TIFF (18 px at 72 dpi, 36 px at
  144 dpi) in the item's `obj/Icons` with `svgconvert` and the build-time
  helper `Menu/Tools/tiffpages` (`StatusItems/Shared/Shared.make`); no
  rasters are committed and no ImageMagick is needed, only an installed
  `svgconvert`.
- AppGarden glyphs: edit the `.svg` sources, then run `gmake icons` in
  AppGarden to regenerate the committed `.tiff` files (svgconvert renders the
  pages, ImageMagick assembles the TIFF, on a developer machine only). The
  build itself renders no SVG there, and the live images do not ship
  ImageMagick, so nothing at build or run time may call `convert`/`magick`;
  use `svgconvert` for SVG. A regenerated TIFF is byte-different even when
  visually identical, so don't commit icon churn unless intended.

## Testing

- Components occasionally include bare test tools: `make_gorm/Tests/` uses
  `TEST_TOOL_NAME` + `test-tool.make`; `ICNSImageRep/test/` has `test_icns.m`;
  `Assistants/BackupAssistant/`
  has shell+ObjC test tools. Inspect the component's `GNUmakefile` for the exact tool.
- `svgconvert/`: `gmake check` builds a C++ unit test tool (argument
  parsing, output sizes as ImageMagick 7 computes them) and a PNG reader,
  then `Tests/check.sh` renders `Tests/Fixtures` and checks sizes and pixels.
  `Tests/regression.sh LIST REFDIR` compares rendered icons with reference
  PNGs (not in the repo) and fails below 30 dB except known filter/text icons.
- `networkmidid/` is the per-user network MIDI (RTP-MIDI) daemon, Foundation
  only, BSD-2 OR GPL-3 (never copy rtpmidid code, it is GPL). The protocol
  core in `Sources/Protocol` is pure (no sockets, no clock) and covered by
  `networkmidid/Tests/Unit` (`gmake -j1`, then `./obj/t_*`). It links
  `Libraries/MIDINetworkBackend` (models, `MIDINetworkState`, the control
  interface in `CONTROL-INTERFACE.md`), preferring the library built in
  this tree. The MIDI port layer (`Sources/Ports`) is the ALSA sequencer;
  NextBSD uses its raw `/dev/umidi*` devices instead (`NMDOSSMIDIPorts`,
  `t_NMDOSSMIDIPorts`), so other programs cannot connect to a session there. `Tests/Live/run-live-control.sh` runs the pane's client
  against a real networkmidid; `Tests/Interop/rtpmidid-interop.sh` (needs an
  rtpmidid binary in `RTPMIDID`) tests against rtpmidid on loopback. Both
  use a private GNUstep defaults directory and the user's control name, so
  no networkmidid of the user may run meanwhile.
- `Storage/` shows what fills a disk (list, squarified treemap, largest
  files) and moves things to `~/.Trash`. Its scanner, treemap and disk
  list are plain C in `Sources/Core` (threads over one tree, relative to
  directory descriptors, one disk only, hard links once, allocated and
  apparent sizes from fstatat). `Storage/Tests/Unit`: `gmake`, then run `./obj/t_*`,
  headless (`t_Scan` checks its totals against what the test made);
  `Storage/Tests/Window`: `t_WindowScale` (the window's minimum and a kept
  frame at scale factor 2; window frames are device pixels there), with
  `DISPLAY` set to a private Xvfb; `Tests/Bench/storage-bench.c` times a scan of a real folder.
- `Profiler/Tests/Unit/`: ObjectTesting tools for the profile model (symbol
  demangling, the perf/folded/DTrace stack parsers, call trees and the flat
  cost lists): `gmake`, then run `./obj/t_*`. `Profiler/Tests/*.uitest` drives
  the app itself from a file of folded stacks, so it needs neither perf nor
  root. `Profiler/Tests/cli_smoke.sh` checks the `profiler` command line tool
  (`sh Tests/cli_smoke.sh` after `gmake`); it needs no display either.
- `Profiler` builds two things from one engine: the app, and `profiler`, a
  tool that answers the same questions in a terminal (`profiler memory <pid>`,
  `profiler objects <program>`, `profiler report <file.folded>`, each with
  `--json`). Anything the tool needs must stay free of AppKit - `PRFormat`
  holds the number formatting for that reason, and only `PRAppearance` (the
  colours and icons) may use AppKit.
- `PackageManager/Tests/`: one tool, `PackageManagerTest`, which links the
  freshly built framework rather than the installed copy;
  `cd PackageManager && gmake test`. It also `#include`s
  `AGAppImageAssetPickerTests.m` (deliberately not in `OBJC_FILES`: its cases
  use the `TAssert` macros, which expand to a `return NO`).
- `Libraries/MIDINetworkBackend/Tests/` (models, state rules, simulation,
  factory, networkmidid client against an in-process daemon) and
  `MIDI/Tests/` (view state): `gnustep-tests --sequential Tests`, headless;
  both link the library built in the tree. `MIDI/Tests/live-pane.sh` drives
  the pane with DriveUI in an isolated slot (instructions in the script).
- Player's File > New Movie Recording shows and records cameras and capture
  dongles: `CaptureDevices` (V4L2 cameras, ALSA/OSS/sndio microphones),
  `CaptureSession` (reader threads, preview, monitoring), `CaptureRecorder`
  (QuickTime movie, H.264/AAC or the camera's own pictures and PCM) and
  `CaptureWindowController`. Needs libavdevice. Movies go to `~/Movies`.
- `Player/Tests/Unit/`: ObjectTesting tools for the playlist, the playback
  state machine and view state, the session, the FFmpeg player, radio and
  menu, the speed stretcher (`t_PlayerTimeStretch`), the camera mode and microphone
  chosen for a capture (`t_CaptureDevices`), the playback memory
  every item shares (`t_PlayerResumeStore`: position, rewind on resume,
  speed, bookmarks) and audiobooks (`t_Audiobook`, makes chaptered files
  with the `ffmpeg` command, skipped without it). Run them with `gnustep-tests --sequential .` there (the tools share
  sources); everything a tool links lives in `GNUmakefile.preamble`, since the
  runner regenerates `GNUmakefile`. `t_PlayerMenu` and `t_PlayerViews` need a
  private `DISPLAY`. `Player/Tests/*.uitest` make their media with the `ffmpeg` CLI; the
  podcast and radio directories come from `Player/Tests/Fixtures` through the
  `PlayerPodcastDirectoryURL`/`PlayerRadioDirectoryURL` defaults (file://), so
  no script needs the Internet.
- `Bottler/Tests/Unit/` (program files, the winget list and manifests, the
  matching of missing libraries, the .NET runtime a program names;
  `t_Translations`: every text of the sources and every part's title is in
  the `Localizable.strings` of each language, with the same values in the
  same order, and none is unused, so a new text needs all three) and
  `Bottler/Tests/Engine/` (shared Wine,
  Windows folder, shortcuts, document types and icons, a whole installation
  with a script in the place of Wine, layers as one folder and back for the
  parts that winetricks installs, which processes `Bottler -endAll` ends;
  `t_ProgramEnd` skips that part while Windows programs of the same user
  run; `t_ProgramNeighbors`: when a program is offered together with its
  folder): `gmake`, then run `./obj/t_*`,
  headless, no Wine and no network.
- `AppGarden/Windows/Tests/Unit/`: `t_AGWindowsCatalog` (which Windows
  programs AppGarden shows and in what order, search, what Bottler is asked
  for, installed ones, also those from a file, and the rows of the detail
  page) and `t_AGWindowsIcons` (which icon a program gets,
  checksums, rejected and unusable pictures): `gmake`, then run `./obj/t_*`,
  headless, no network.
- `Bottler/Tests/List/`: the window with the list of Windows programs:
  `t_ListFilter` (matches, their order, the time per key), `t_ListNames`
  (programs of the same name told apart), `t_ProgramDescriptions` (fetching
  and keeping descriptions, native programs of AppGarden) and `t_ListWindow`
  (needs `DISPLAY` set to a private Xvfb): `gmake`, then run `./obj/t_*`, no
  network. `./obj/show_list` opens the window with the real list.
- `Assistants/InstallationAssistant/`: installs the system, or, with "Start
  from ISO file" (`Resources/installer-ISO.sh`, NextBSD x86_64 live only),
  makes a disk that starts the running live ISO from its file. The new disk
  gets the loader in `/boot`, which the build (gershwin-desktop) replaces with
  the isoboot one; only where that one has no isoboot it is downloaded. FIXME:
  Remove both once the isoboot loader is upstreamed. The disk's partition is
  laid out to be mounted on `/Local` by the system started from it.
  `make-iso-disk.sh` and `update-iso-disk.sh` are verbatim copies from
  probonopd/nextbsd-freebsd-compat, put on the new disk; do not edit them here. `Tests/Unit/t_ISORoute` runs the engine's
  decisions with stubbed system commands: `gnustep-tests --sequential .`,
  headless.
- `Books/Tests/Selection/`: ObjectTesting tools for the reading selection
  (`t_TextSelection`, headless, every state x event pair) and the copied text
  (`t_TextExtraction`, headless; `t_CopyToPasteboard` needs `DISPLAY` set to
  a private Xvfb because the RTF writer resolves fonts, and writes only to a
  uniquely named pasteboard). `Books/Tests/Live/copy_check.sh <N>` drags
  across two paragraphs in a claimed uitest slot, presses Command-C and checks
  the slot user's pasteboard.
- `Bottler/Tests/bottler.uitest`: the windows in a real session: the list, a
  file that is no program, a program without an installer that becomes an
  application, opening it, and one that cannot be opened (needs the network
  the first time).
- `Bottler/Tests/Menus/`: the menus of Windows programs in the menu bar:
  `t_MenuTitle` and `t_MenuAnswer` (titles, shortcuts and whole menus as
  Menu wants them, damaged and oversized answers), `t_MenuStream` (the lines
  of the helper), `t_MenuBridge` (against a stand-in Menu and helper) and
  `t_WindowsMenuFiles` (the committed files in `Bottler/WindowsMenus/Built`
  belong to the sources beside them): `gmake`, then run `./obj/t_*`,
  headless. After a change in `Bottler/WindowsMenus` run
  `gmake windows-helpers` there on a machine with mingw-w64 and commit
  `Built` and `Checksums` with it; no build machine needs mingw.
- `Bottler/WindowsPanels/` (prototype, not yet part of Bottler's build or of
  the applications it makes) turns the open, save and folder dialogs of
  Windows programs into the desktop's panels: `PanelInside.c` (classic
  dialogs) and `PanelItemDialog.c` (`IFileDialog`) stand in for
  `comdlg32.dll` (Wine's own beside it as `winecomdlg32.dll`) and start
  `BottlerPanel` (path in `BOTTLER_PANEL_PROGRAM`), which asks the file panel
  server. Dialogs with parts of the program's own stay Wine's. Build the
  library with `gmake windows-library` (mingw-w64). `Bottler/Tests/Panels/`:
  `t_PanelExchange` (what the two say to each other): `gmake`, then run it,
  headless, no Wine.
- `Bottler/Tests/TaskWindows/`: what is shown during one installation:
  `t_Question` (every text, sizes, telling programs of one name apart) and
  `t_TaskProgress` (which reports of a download reach the progress row),
  both headless, and `t_TaskController` (questions answered each way,
  canceling in every state, against a stand-in task; set `DISPLAY` to a
  private Xvfb): `gmake`, then run `./obj/t_*`.
- `Books/Tests/Archive/`: `t_EPUBArchive`, the EPUB container read in
  memory with zlib (Books never unpacks a book to disk and needs no `unzip`):
  stored and deflated files, names leaving the container, damaged data.
  `gmake`, then `./obj/t_EPUBArchive`, headless.
- `Books/Tests/Bookshelf/`: `t_BookshelfLayout` (where the covers stand)
  and `t_CoverThumbnails` (the small cover copies the shelf keeps in
  Application Support/Books/Shelf Covers, so a launch decodes no full
  covers): `gmake`, then run `./obj/t_*`, headless.
- `gershwin-session/Tests/`: which supervised apps keep the session's OOM
  protection (`SessionOOM.c`) and the write into `/proc/self/oom_score_adj`
  (`t_SessionOOM`), and waiting for the window manager before the other
  apps start (`t_SessionWM`, `SessionWM.c`; it starts a private `Xvfb`
  itself and fakes the window manager's check window), and the labels and
  home-expanded plist copies of the NextBSD LaunchAgents (`t_SessionAgent`,
  `SessionAgent.c`; the launchd part, `SessionLaunchd.c`, builds only on
  NextBSD and is checked there by logging in), and when the first login
  of an account opens Setup Assistant (`t_SessionWelcome`,
  `SessionWelcome.c`): `gnustep-tests --sequential .` there, headless.
- `LoginWindow/Tests/`: the automatic login rule, the CJK font and the
  font defaults that name it, the language names, that a lost
  notification server does not end it
  (`t_LoginDaemons`), what a login tells PAM, a local session on seat0
  (`t_LocalLogin`, links libpam) and the console session record NextBSD's
  SettingsHelper reads (`t_ConsoleSession`, writes it only where
  `kern.boot_id` exists): `gnustep-tests --sequential .`, headless.
- `make_services/Tests/`: `t_SystemDefaults` (which application opens a
  type until the user picks one) and `t_DocumentIconChoice` (which file
  types get a drawn document icon, and that an application's own icon wins)
  and `t_AppImageReader` (an AppImage's desktop entry read in place, never
  copied, so a run over many AppImages takes seconds; needs `mksquashfs`):
  `gmake`, then run `./obj/t_*`, headless.
- `Assistants/AssistantFramework/Tests/Unit/` (disk names, the last page,
  error pages and the chosen keyboard layout, progress bars as wide as the
  text, what is mounted of a disk and how its unmount is announced to the
  workspace (`t_DiskMounts`), links the framework built in the tree; `gmake` in
  AssistantFramework first; `t_CompletionStep`, `t_ErrorPage` and
  `t_StepViewWidth` build views, so set `DISPLAY` to a private Xvfb) and
  `Assistants/CreateLiveMediaAssistant/Tests/Unit/` (reading the releases
  answer, refused and broken answers, the processor architecture an image
  name carries, the shortened names of the image list, headless) and
  `Assistants/SetupAssistant/Tests/Unit/` (`t_SAWelcomeRules`: when the
  welcome opens at login, the password checks, reading zone.tab and
  setting the time zone in a stand-in root, and the steps of the root run
  that sets the password and turns off Remote Login, headless):
  `gnustep-tests --sequential .`, no network.
- `Sound/Tests/Unit/`: `t_SoundBalance` (the balance as left and right
  levels, and the channel levels in what `amixer sget` prints) and
  `t_SoundAudiod` (NextBSD audiod's device names from /dev/sndstat and
  bluetoothd's headsets, scutil values, and virtual_oss gain steps):
  `gnustep-tests --sequential .`, headless, no sound hardware.
- `Assistants/BackupAssistant/Tests/Unit/`: `t_SelectiveRestore` (copying the
  chosen items from a backup into a home folder, no ZFS needed):
  `gnustep-tests --sequential .`, headless.
- `Assistants/InstallDevuanRuntime/Tests/Unit/`: `t_NextBSDLinuxSetup` (when
  a Linux root counts as present, so nextbsd-linux-bootstrap never erases
  one, and the asound.conf that points ALSA at OSS, keeping the user's own):
  `gnustep-tests --sequential .`, headless, no NextBSD needed.
- `MarkdownTextConverter/Tests/`: `t_ParagraphSpacing` and
  `t_TextBlockBackground`, `gnustep-tests --sequential .` with `DISPLAY` set
  to a private Xvfb (the converter picks fonts).
- `Mail/Tests/Unit/`: `t_MailMessage` (reading messages: plain,
  quoted-printable, other character sets, alternatives, HTML as text and its
  emphasis and tables, a message file renamed under its reader, the Resent-
  block of Redirect, file names for messages, the Reply-To header, the Bcc
  kept for Sent and taken out of what is sent, the priority (X-Priority and
  Importance), whether a message is formatted, a text encoding chosen in
  View > Text Encoding and the attachments taken out by Remove Attachments, plain text wrapped and read
  as format=flowed and its quoted-printable),
  `t_MailDates` (list and header dates in the user's locale; run with
  `LANG=en_US.UTF-8`), `t_MailAutoconfig` (finding the servers of a domain: configuration files, MX and SRV answers, no network) and `t_MailAccount` (Gmail setup: servers, app passwords, refused logins, the mailboxes of Use This Mailbox For and those Mailbox > Subscriptions shows),
  `t_MailSort` (the orders of the list's columns), `t_MailSearch` (a search
  narrowed by the scope bar, a smart mailbox's conditions), `t_MailMbox` (the mbox files of Import Mailboxes
  and Export Mailbox), `t_MailAddresses` (address lists, and the people of
  Previous Recipients), `t_MailRichText` (the HTML part of rich text, its quotations and
  its alignment; set `DISPLAY` to a private Xvfb, fonts are looked up),
  `t_MailRules` (a rule that colors new mail, one that copies it, rules of
  several conditions with each operator, the sound action, Make Rule from
  Sender, the Sieve script,
  and the colors kept by Message-ID), `t_MailContacts` (addresses completed
  from the address book, Add Sender to Address Book, the addresses of the
  Address Panel; links the AddressBook framework built in the tree) and `t_MailNotify` (the new mail notification's D-Bus
  messages, written without libdbus): `gmake`, then run each `./obj/t_*`,
  headless unless noted. It builds the vendored libetpan again through
  `Mail/libetpan.make`.
- `AddressBook/Tests/Model/`: `t_ABModel` (lists of values, cards, groups,
  searches, address layouts), `t_ABVCard` (vCards out and back, vCard 2.1,
  3.0 and 4.0 of other programs) and `t_ABStore` (saving, reading, two
  address books on the same files): `gmake check` in `AddressBook`, or
  `gmake` there and run `./obj/t_*`; headless, each in a folder of its own.
- `Console/Tests/Unit/`: `t_SyslogParse` (reading syslog lines) and
  `t_LogQuery` (a query from the New System Log Query panel, and kept in the
  defaults): `gmake`, then run `./obj/t_*`, headless.
- `DiskUtility/Tests/`: `sh run.sh` builds and runs all of it, headless;
  with `DU_TEST_DISPLAY` set to a private Xvfb also the panes
  (`Tests/Panes`: the sidebar, the tabs, the ZFS panes). `t_ZFS` runs the
  ZFS backend against recorded output. `Tests/Live/t_LiveZFS` needs root and
  ZFS and makes pools named `dutest...` on loop or md devices of its own.
- `CrashReporter/Tests/`: `t_ReportText` (crash details text),
  `gnustep-tests --sequential .`, headless.
- `Keyboard/Tests/Unit/`: `t_KeyboardFiles` (the login script, run
  against a stand-in setxkbmap, and `/etc/default/keyboard` written and read
  back), `t_ModifierKeys` (the keys the Modifier Keys tab offers, the one in
  effect without a setting, and that saving keeps the rest of the global
  domain) and `t_XkbLists` (the layouts and variants of `rules/base.lst`,
  `setxkbmap -query`, the layouts of the Keyboard menu): `gmake`, then run
  `./obj/t_*`, headless.
- `Libraries/PaneTabs/Tests/`: `t_TabbedPane` (a tab that cannot be used says
  why and is not made, a tab is active only while in view, the content
  follows the pane's size): `gmake`, then `./obj/t_TabbedPane` with `DISPLAY`
  set to a private Xvfb.
- `Color/Tests/Unit/`: `t_ProfileParser` (what the Color tab shows of an ICC
  profile, made by the test with lcms2, names in any language, and the
  profile kept per display) and `t_ProfileApplier` (the gamma ramps read
  from a profile's calibration curves; with `DISPLAY` set to a private
  Xvfb also that they reach the display's gamma table and Revert
  straightens it): `gmake`, then run `./obj/t_*`; without lcms2 they only
  say SKIP. Profiles are loaded with lcms2 and XRandR, never with xcalib.
- `MenuPrefPane/Tests/Unit/`: `t_MenuExtrasList` (the installed status
  items, the Menu Bar Items, and their order, which are ticked by their
  `StatusItem Visible` keys, only the one key changed in Menu's domain,
  the pane's strings in English, German and Japanese): `gmake`, then
  `./obj/t_MenuExtrasList`, headless.
- `Rewind/Tests/Unit/`: `t_RewindSchedule` (the schedule file as the
  system's snapshot job reads it, its report, the texts in every language)
  and `t_RewindPane` (what each control writes; with `DISPLAY` set to a
  private Xvfb and the pane built): `gmake`, then run `./obj/t_*`. The pane
  is usable only where the home folder is on ZFS and
  `/usr/libexec/nextbsd/rewind` is installed; Filer shows the snapshots.
- `appwrap/Tests/Unit/`: `t_DesktopEntry` (desktop entries, CR LF ones too,
  file names, Exec field codes; headless) and `t_BundleWriter` (the bundle
  for a command or a desktop entry, its launcher run, Info.plist and the
  document icons; set `DISPLAY` to a private Xvfb): `gmake`, then run
  `./obj/t_*`.
- `make_appimage/Tests/Unit/`: `t_LibraryChoice` (the libraries left to the
  host, ld.so.conf and its includes, the ELF files of an AppDir) and
  `t_AppRunPlist` (AppRun's plist reader, kept within the mapped file):
  `gmake`, then run `./obj/t_*`, headless.
- `UIBridge/Server/Tests/Unit/`: `t_UITree` (searching the widget tree an
  application reports, the widget under a point, the watch loop's change
  events, which X windows count as application windows): `gmake`, then
  `./obj/t_UITree`, headless.
- `Phone/Tests/Unit/`: `t_PhoneSettings` (the baresip account line, the URI
  of a call, the local address for a server, avahi-browse output; Foundation
  only, so no libre or baresip): `gmake`, then `./obj/t_PhoneSettings`,
  headless.
- `RemoteDesktop/Tests/Unit/`: `t_VNCKeys` (the keysym the VNC viewer sends
  for each key, checked against `X11/keysym.h`) and `t_RDPKeys` (the PC
  scancode the RDP viewer sends for each X keycode, extended keys too),
  `t_VNCLibrary` and `t_RDPLibrary` (loading libvncclient and FreeRDP at run
  time, and our declarations of them against the real headers where these
  are installed), headless, and `t_ConnectionWindow` (shown once connected,
  not freed by closing, losing the keyboard) and `t_LoginPanel` (asking for
  user name and password, shared by both protocols; set `DISPLAY` to a
  private Xvfb for these two): `gmake`, then run `./obj/t_*`. Remote Desktop
  links neither library and needs no headers of theirs: what it uses is
  declared in `VNCLibraryTypes.h` and `RDPLibraryTypes.h`, and it offers to
  install a missing one when a connection needs it.
- `Appearance/Tests/`: `t_FontSmoothing` (the Subpixel Rendering tab's
  reading and writing of `back-art-subpixel-text` and `GSFontHinting`,
  the defaults libs-back's cairo font options come from) and
  `t_TextRendering` (the preview's own cairo drawing: gray when off,
  colored edges with RGB, BGR mirrored, hinting changes the text; it
  must stay in step with libs-back's `set_font_options`): `gmake`, then
  run each `./obj/t_*` with
  `FONTCONFIG_FILE=/System/Library/Preferences/fonts.conf` (it draws
  Inter), headless.
- `fontconfig/Tests/check-generic-families.sh`: the generic families
  (`sans-serif`, `serif`, `monospace`, unknown names) and the classic
  PostScript names resolve to the desktop's faces with the repo's
  `fonts.conf`: `sh Tests/check-generic-families.sh` in `fontconfig`.
- `SoftwareUpdate/Tests/Models/` (the repository list, git, the update
  check and run, headless) and `SoftwareUpdate/Tests/Window/`
  (`t_ProgressDetails`: the Details arrow of the progress window opened and
  closed many times, also during the motion, and what is drawn meanwhile;
  set `DISPLAY` to a private Xvfb): `gmake`, then run `./obj/t_*`.
- `GlobalShortcuts/Tests/` (`t_GSKeyComboFormatting`, and
  `t_GSShortcutActions` for the action names the list shows) and
  `BootEnvironments/Tests/` (`t_BEBectlList`, reading `bectl list -H`):
  `gmake`, then run `./obj/t_*`, headless.
- `Menu/Tests/Unit/`: ObjectTesting tools with a hand-written `GNUmakefile`
  for Menu, its status items and what they use of Energy, Network and
  Sound: `gmake -j1`, then run each `./obj/t_*` (the GUI ones with
  `DISPLAY` set to a private Xvfb). Never run `gnustep-tests` there: it
  overwrites that `GNUmakefile` with a generated one, and most tools then
  fail to build. `Menu/Tests/ci-build.sh` builds Menu and all its test
  tools as CI does and fails on any warning; `Menu/Tests/AB` runs
  scenarios against an installed Menu in a private session
  (`sh ab.sh run`), `Menu/Tests/Perf` measures one (`perf.sh`) against
  `baseline.json`.
- `Tests/run-unit.sh` runs every listed unit suite (`SUITES` in the
  script) the way CI does after `make components`: tracked makefiles with
  GNU make, the others with `gnustep-tests`, GUI suites on a private Xvfb
  (or the dummy Xorg of `Display/Tests/live-multihead.sh`), with the fonts
  and fontconfig file of a Gershwin session (`/System/Library/Fonts`,
  `/System/Library/Preferences/fonts.conf`; never DejaVu) and
  `GNUSTEP_HOME` in a private directory. Name suites as
  arguments to run only those; `UNIT_KEEP=DIR` keeps the logs. A new suite
  goes into `SUITES`; a tool needing a program goes into `NEEDS`. CI runs
  it on Debian, Arch and FreeBSD, not yet on OpenBSD. A test file needs at
  least one `@"..."` longer than eight characters, or GNU ld cannot link it.
- For GNUstep unit/red-green tests, follow the global `gnustep-red-green-tdd`
  skill (PASS macro set + wiring).
- To drive/inspect a running GUI, use the driveui skill / `drive_ui`.

## Conventions

- Commit to `dev` (never `main` directly). Commit message style is
  `Area: short summary` (e.g. `Menu: suppress BadWindow flood from racing
  window scans`). Commit only when asked.
- No em-dashes in text; use plain `-`.
- Catalog descriptions (`Build/Resources/Catalog.plist`): write user-facing,
  "speaking" descriptions that say what the app does, not how it is built. Never
  name the underlying toolkit or platform: avoid "GNUstep", "OPENSTEP", "Cocoa",
  "macOS", "NeXT"/"NeXTSTEP", and Apple OS names (e.g. "Mac OS"). The catalog is
  shown to end users, so describe function only.
- Catalog entries take `Name`, `GitURL`, `Description`, `Category` (one of
  the XDG main categories AppGarden lists: AudioVideo, Development, Finance,
  Game, Graphics, Network, Office, Science, System, Utility) and optionally
  `IconURL`, `ScreenshotURL` (https raw file URLs, PNG or TIFF icons),
  `MakefilePath`, `MakeArgs` (gmake arguments), `Submodules` and `Libraries`
  (git URLs of libraries in repositories of their own, cloned into the app's
  `Libraries/` and built and installed before it, in the order listed).
  AppGarden lists the entries when `/Developer/Library/Sources` exists and
  its Get starts Build. `Build/tools/catalog-assets.py` finds icons and
  screenshots in the repositories; the build-catalog skill
  (`.claude/skills/build-catalog/SKILL.md`) says how to add entries. Build
  reads the catalog from its cache in the user's Library/Caches (fetched from
  `dev`), so to check an entry before pushing copy the plist there and run
  `Build.app/Build -catalogBuildName <Name> -noGui`. `Build/Tests`:
  `t_PreflightHeaders` and `t_CatalogLibraries` (`gmake`, then `./obj/t_*`).
  Builds run `gmake clean` and then `gmake -jN all` (`GWBuildEnvironment`;
  also `JOBS` for build scripts). The bar counts "Compiling file" lines and
  follows the `[ 42%]` lines of CMake parts (`GWBuildOutput`).
- New files: if the project is non-GPL, header
  `Copyright (c) 2026 Simon Peter / SPDX-License-Identifier: BSD-2-Clause`.
  Property lists get no header and no comments; what must be said there is a
  key with its value.
- Always fix build warnings and rebuild clean before finishing.
- Never commit core dumps or other large generated files: every tracked
  file ends up in each installation image. CI runs
  `Tests/check-tracked-files.sh`, which fails on a core dump (by name or
  ELF header) and on any file over 5 MB not listed in its `ALLOWED`.
