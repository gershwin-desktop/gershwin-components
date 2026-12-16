# Task cards for the Menu rewrite

See `AGENT_BRIEF.md` for the rules and `PLAN.md` for the phases. Status:
open, running, review, done.

## Phase 0

### R0.2 Quirk inventory, first pass (four cards, run in parallel)

Common to the four cards:

Goal: list every special case the old Menu handles in your group, one row
each, so the rewrite can be tested against all of them.

Produce: `rewrite/Menu/inventory/<group>.md` with one table:

```
| Id | Symptom (what a user sees without it) | Trigger (program, toolkit, sequence) | Old code (file:line) | Cause (if known) | Test today |
```

- Id: `<group letter><number>`, for example `A01`. The lead renumbers when
  merging into QUIRKS.md.
- Symptom: plain words, from the user's side ("the bar flickers to empty
  when switching to Chromium").
- Trigger: the program or toolkit and the sequence of events, as precise as
  the code or the commit says.
- Old code: every place that handles it, as `path:line` relative to `Menu/`.
- Cause: what the comment or commit says is behind it; "unknown" if
  nothing says.
- Test today: the unit test (`Tests/Unit/t_*.m`, with the set name) or
  uitest (`Tests/*.uitest`) that covers it, or "none". Check by reading the
  tests, do not guess.

What counts as a row: a workaround, retry, grace period, timer with a
special purpose, filter, cache rule, program-specific branch, race guard,
error trap, or a policy that changes what the user sees (adding Quit,
renaming menus). Ordinary features are not rows unless they contain such a
case. Also list, in a second table, every timer you find (`NSTimer`,
`performSelector:afterDelay:`, `dispatch_after`, run loop timers):
`| file:line | period | why it exists |`.

How to find them: read every file of your group fully, not only grep
hits. Search terms that help: workaround, quirk, hack, race, retry, grace,
late, early, never, transient, stale, BadWindow, XSetErrorHandler,
afterDelay, and program names (Chromium, Chrome, Firefox, Electron, GIMP,
LibreOffice, Qt, GTK, Java, Wine, xterm, Terminal, Steam).

Done when: every file of the group is read and listed at the top of your
file as "read: <file> (<lines> lines)"; each row has all columns filled.

Do not: change any source file; build anything.

#### R0.2-A Bar, focus and windows (group A)
Files in `Menu/`: AppMenuWidget.*, MenuController.*, MenuApplication.*,
MenuApplicationActivation.*, MenuBarStateMachine.*, MenuBarView.*,
MenuBarGeometry.*, MenuBarLayout.*, CustomMenuPanel.*, RoundedCornersView.*,
WindowMonitor.*, WindowSwitchContext.*, MenuUtils.*, MenuFocusReturn.*,
MenuTransientOwner.*, MenuWindowMemory.*, MenuWindowWatchdog.*,
MenuXErrorTrap.*, PrimaryMonitor.*, MenuRunLoopModes.h, GSWeakTimer.*,
main.m.

#### R0.2-B Menu sources (group B)
Files in `Menu/`: DBusConnection.*, DBusMenu*.*, DBusSubmenuManager.*,
GTK*.*, GNUStepMenu*.*, GNUStepMenuIPC.h, MenuProtocolManager.*,
MenuCacheManager.*, MenuPushGate.*, MenuContentsMatch.*, MenuInfoSubmenu.*,
MenuDBusWakeups.*, MenuItemSubmenuSwizzle.m, and `ToolkitModules/`
(core, gtk, gtk4, qt, README.md).

#### R0.2-C Quit, system, shortcuts, search and the rest (group C)
Files in `Menu/`: MenuQuit*.*, ForceQuitPanel.*, SystemActions.*,
X11ShortcutManager.*, MenuShortcutItems.*, MenuPowerKey.*,
MediaKeyController.*, MPRISMediaController.*, MediaHub.*, ActionSearch*.*,
AboutComputer*.*, MenuInstanceTakeover.*, CrashHandler.*,
ProcessHogMonitor.*, MenuExtraManager.*, GSMenuExtra*.*, GSExtrasMenuView.*,
MenuExtrasPrefPanel.*, MenuItemsFolder.*, TintedMenuItemCell.*,
MenuTrackingKeyboard.*, MenuCloseKey.*, MenuDesktopEntryNames.*,
RunningApplicationList.*, MenuProfiler.*, *BacklightBackend.*.
The bundles in `MenuExtras/` are not part of this card.

#### R0.2-D History and documents (group D)
Read: `git log --format='%h %s%n%b' -- Menu` (every commit), and
`Menu/ARCHITECTURE_REVIEW.md`, `ARCHITECTURE_PROPOSED.md`, `OPTIMIZATION.md`,
`CACHING.md`, `PROFILING.md`, `PROTOCOL.md`, `README.md`.
Rows: every commit whose title or body describes behavior that now works,
or a problem that no longer happens, in the bar, focus, menus, sources,
quit, search or shortcuts (skip MenuExtras-only commits, build-only commits
and pure refactors; list the skipped commits by hash in one line each at
the end, with the reason). For each row the "Old code" column names the
files the commit changed. The "Test today" column names the test the commit
added, if any.

### R0.3 Inspector (lead)
### R0.4 Stand-in programs (cards follow after R0.2)
### R0.5 A/B runner (cards follow after R0.2)
### R0.6 Protocol usage of real programs
### R0.7 Performance baseline
### R0.8 Switch-off checks
