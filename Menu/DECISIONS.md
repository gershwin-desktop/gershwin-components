# Decisions for the owner (from phase 1)

Phase 1 (cards R1.1-A to D, `inventory/dispositions-*.md`, merged into the
Disposition column of QUIRKS.md) found fixes at the cause that live outside
`Menu/`. Each needs the owner's answer before work starts. None blocks the
rewrite: every row has a fallback inside the rewrite, named here, which the
rewrite uses until the answer comes. Ids are QUIRKS rows.

## gershwin-eau-theme (GershwinBehaviors.bundle, the menu client of GNUstep programs)

| Fix | Rows | Fallback in the rewrite |
|---|---|---|
| Native registration carries a generation and the program name (PLAN candidate 4) | Q006, Q009, Q111 | Window id plus pid as today; a late unregister from another pid is ignored |
| Register the top-level X window, never a child (candidate 5) | Q112 | One walk to the top-level in the Native source |
| Push the menu instead of being asked (candidate 1) | Q003, Q107 | One request when a window comes forward, on the DO thread |
| Drop the "only one cached menu" fallback that sends clicks to the wrong window | Q133 | none needed in Menu; the bug is in the client |
| End menu tracking when an item is chosen with Return | Q241 | A button release is posted, as today |
| Push item states after each event loop turn (only if R0.7 shows the press-time request is slow) | Q222 | One state request per press |
| Find the Menu of its own display through the `_MENU_S<n>` selection, not /proc | S06 | none in Menu |

## gershwin-windowmanager

| Fix | Rows | Fallback |
|---|---|---|
| No `_NET_ACTIVE_WINDOW` 0 while the focus moves inside one program; unmanaged helper windows never active (candidate 2) | Q033, Q058 | 0 means "no decision yet" in Focus, one drained event queue long |
| Publish the active window once it is mapped; update `_ACTIVE_APPLICATION` when a windowless frontmost program quits | Q055, Q036 | Focus checks the map state; the keyboard window is followed |
| Recompute the work area on one strut change; read struts set before mapping (measure first) | Q078, Q080 | Struts set after mapping and set again on screen changes |
| List the global-menu atoms in its own `_NET_SUPPORTED` | Q137 | Menu adds them as today |
| Give the keyboard back to the previous window when an unmanaged window lets it go | Q305 | Menu's focus return |

## libs-gui, libs-back, libs-base (all optional)

| Fix | Rows | Fallback |
|---|---|---|
| libs-gui: close the first-level dropdown when tracking ends under the default interface style | Q220, AppMenuWidget.m:1777 | Bar UI closes the panel it opened |
| libs-gui: NSMenuView retains its menu; end of tracking names a replaced menu | Q069, Q001 | Bar state never replaces a menu while a dropdown is open |
| libs-gui: placement and resizing after screen and scale changes | Q074, Q083, Q086 | Bar UI places its windows itself |
| libs-gui: subviews redrawn over their opaque ancestor (candidate 8) | Q095 | The bar is one opaque view |
| libs-gui: `setSubmenu:` keeps action and target; `openURL:` on a bundle launches it | Q125, Q394 | Set after; the launcher starts the executable |
| libs-back: top pixel row; screen list after RandR; key presses to a grabbing program without key window | Q070, Q075, Q085, Q240 | As today |
| libs-back: SIGTERM handled through a pipe, not `-terminate:` in the signal handler | S08 | Menu installs its own handler, as today |
| libs-base: `NSRunLoopCommonModes` as the set of common modes; process arguments on the BSDs | Q435, Q200 | One modes helper; the toolkit modules pass the arguments |

## In this repository, outside Menu (no outside answer needed, done when the slice needs it)

- Display pane posts a notification after storing the scale factor (Q084): Menu's 1 s poll goes.
- Menu posts a start notification; the toolkit modules reconnect on it instead of their 2 s checks.
- Player pushes its state (Q356, MediaHub.m:22): the 2 s and 60 s polls go.
- MenuPrefPane writes the status item keys and posts the notification (Q368, Q377).
- Sound runs libjack in a helper process (Q447).
- One ARC makefile fragment for all status item bundles (Q391).

## Open for the owner (behavior choices)

- Q382: new status item bundles are picked up after a rescan notice or a restart, not by a 10 s poll (GNUstep cannot unload code; replacing loaded files crashed Menu, Q436).
- S9: the media hub (MPRIS, native player, `GSMediaControl`) stays outside the media status item, as a Media module of about 500 lines in Menu (PLAN Phase 2), or as a small service of its own.
