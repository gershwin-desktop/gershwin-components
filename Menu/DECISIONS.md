# Fixes outside Menu

Some special cases of QUIRKS.md are best fixed at their cause, which lives
outside `Menu/`: in the menu client of GNUstep programs, the window
manager, the GNUstep libraries or another component of this repository.
Each row names the fix, the QUIRKS rows it answers, and what Menu does as
long as the fix is not made, so none of them blocks Menu. Ids are QUIRKS
rows.

## gershwin-eau-theme (GershwinBehaviors.bundle, the menu client of GNUstep programs)

| Fix | Rows | What Menu does meanwhile |
|---|---|---|
| Native registration carries a generation and the program name | Q006, Q009, Q111 | Window id plus pid; a late unregister from another pid is ignored |
| Register the top-level X window, never a child | Q112 | One walk to the top-level in the Native source |
| Push the menu instead of being asked | Q003, Q107 | One request when a window comes forward, on the DO thread |
| Drop the "only one cached menu" fallback that sends clicks to the wrong window | Q133 | Nothing needed in Menu; the bug is in the client |
| End menu tracking when an item is chosen with Return | Q241 | A button release is posted |
| Push item states after each event loop turn (only if the request at a press turns out to be slow) | Q222 | One state request per press |
| Find the Menu of its own display through the `_MENU_S<n>` selection, not /proc | S06 | Nothing in Menu |

## gershwin-windowmanager

| Fix | Rows | What Menu does meanwhile |
|---|---|---|
| No `_NET_ACTIVE_WINDOW` 0 while the focus moves inside one program; unmanaged helper windows never active | Q033, Q058 | 0 means "no decision yet" in Focus, one drained event queue long |
| Publish the active window once it is mapped; update `_ACTIVE_APPLICATION` when a windowless frontmost program quits | Q055, Q036 | Focus checks the map state; the keyboard window is followed |
| Recompute the work area on one strut change; read struts set before mapping | Q078, Q080 | Struts are set before mapping and again on every geometry change |
| List the global-menu atoms in its own `_NET_SUPPORTED` | Q137 | Menu adds them |
| Give the keyboard back to the previous window when an unmanaged window lets it go | Q305 | Menu's focus return |

## libs-gui, libs-back, libs-base (all optional)

| Fix | Rows | What Menu does meanwhile |
|---|---|---|
| libs-gui: close the first-level dropdown when tracking ends under the default interface style | Q220 | Bar UI closes the panel it opened |
| libs-gui: NSMenuView retains its menu; end of tracking names a replaced menu | Q069, Q001 | Bar state never replaces a menu while a dropdown is open |
| libs-gui: placement and resizing after screen and scale changes | Q074, Q083, Q086 | Bar UI places its windows itself |
| libs-gui: subviews redrawn over their opaque ancestor | Q095 | The bar is one opaque view |
| libs-gui: `setSubmenu:` keeps action and target; `openURL:` on a bundle launches it | Q125, Q394 | The action is set after `setSubmenu:`; the launcher starts the executable |
| libs-back: top pixel row; screen list after RandR; key presses to a grabbing program without key window | Q070, Q075, Q085, Q240 | Menu works around each (see the rows) |
| libs-back: SIGTERM handled through a pipe, not `-terminate:` in the signal handler | S08 | Menu installs its own handler |
| libs-base: `NSRunLoopCommonModes` as the set of common modes; process arguments on the BSDs | Q435, Q200 | One modes helper; the toolkit modules pass the arguments |

## In this repository, outside Menu

Made:

- The Display pane posts a distributed notification after storing the scale factor (Q084); Menu listens instead of polling.
- Player pushes its state (Q356); Menu does not poll it.
- MenuPrefPane writes the status item keys and posts the notification Menu listens to (Q368, Q377).
- One ARC makefile fragment builds all status item bundles (Q391, `StatusItems/Shared`).

Open:

- Menu posts a start notification, and the toolkit modules reconnect on it instead of their 2 s checks.
- Sound runs libjack in a helper process (Q447).

## Behavior choices

- New status item bundles are picked up at start and on the rescan notice of MenuPrefPane, not by a poll (Q382): GNUstep cannot unload code, and replacing loaded files crashed Menu (Q436).
- The media hub (MPRIS, native player, `GSMediaControl`) is a module of Menu (`Sources/Media`), not part of the media status item, because programs use `GSMediaControl` whether the item shows (Q337).
