# Status items: what the documented interface says, and what we decide

The status bar interface (`NSStatusBar`, `NSStatusItem`, `NSStatusBarButton`)
is implemented clean-room. This file is the only source the implementation
works from: a description, in our own words, of the published reference
documentation of these classes (read 2026-12-16), followed by our own
decisions where the documentation says nothing. No code, header or comment
of another implementation is used; libs-gui's placeholder classes (LGPL)
are only read to see what exists.

## What the documentation says

### NSStatusBar (subclass of NSObject)
- Manages the status items shown in the bar of the whole session. Items may
  show text or an icon, a menu, send an action, or show a custom view.
  Programs are told not to depend on status items being available and to
  let people hide them.
- `+systemStatusBar`: the status bar of the session's menu bar.
- `-statusItemWithLength:(CGFloat)`: a new item given that much space; it
  is added to the bar at once.
- `-removeStatusItem:(NSStatusItem *)`: takes the item off the bar.
- `isVertical` (read-only BOOL): whether the bar is vertical.
- `thickness` (CGFloat): the bar's thickness in pixels.
- Length constants: `NSSquareStatusItemLength` (as long as the bar is thick)
  and `NSVariableStatusItemLength` (as long as the contents need). No
  values are documented; libs-gui already defines them as -2 and -1.

### NSStatusItem (subclass of NSObject)
Current members:
- `button` (read-only `NSStatusBarButton *`, may be nil): made by the item;
  its image, target, action and tool tip are how the item looks and acts.
- `menu` (`NSMenu *`, may be nil): the pull-down menu shown on a click.
  While a menu is set, the single-click action is not used. nil removes it.
- `length` (CGFloat): the width on a horizontal bar, or one of the two
  length constants.
- `visible` (BOOL, getter `isVisible`, default YES): shows or hides the
  item. It also changes when the person removes the item by hand, and can
  be observed with key-value observing. It is kept and restored through
  `autosaveName`. It stays YES while the item is only hidden for lack of
  room on the bar.
- `autosaveName` (string, setting nil gives the automatic name back): a
  unique name under which the item's information is saved and restored.
  Without one, the system picks a unique name. A program with several
  items should name each right after making it.
- `behavior` (`NSStatusItemBehavior`, options):
  `NSStatusItemBehaviorRemovalAllowed` (the person may remove the item) and
  `NSStatusItemBehaviorTerminationOnRemoval` (removing the item quits the
  program). No values are documented.
- `statusBar` (read-only): the bar that shows the item.
- `target`, `action`: who gets which message when the item is clicked.
- `view` (`NSView *`): a custom view shown in the item's place.
- An "expanded interface" (a delegate and a session object) is listed as
  current; only one-line abstracts exist. Out of scope until documented
  better.

Deprecated but still available (we implement them, forwarding to the
button where that is the obvious meaning): `title`, `attributedTitle`,
`image`, `alternateImage` (shown while highlighted), `enabled`,
`highlightMode`, `toolTip`, `doubleAction`, `-sendActionOn:`,
`-popUpStatusItemMenu:` (shows a menu under the item),
`-drawStatusBarBackgroundInRect:withHighlight:` (draws the bar's background
for a custom view, highlighted or not).

### NSStatusBarButton (subclass of NSButton)
- `appearsDisabled` (BOOL): looks disabled or off while still working
  (clicks and actions still happen).

### Not documented
How people reorder or remove items, what exactly `autosaveName` stores
besides visibility, the raw values of the options and constants, whether
the action is also sent when a menu is set, and how a vertical bar lays
out items.

## Our decisions where the documentation is silent

- **Option values:** `NSStatusItemBehaviorRemovalAllowed = 1 << 1`,
  `NSStatusItemBehaviorTerminationOnRemoval = 1 << 2`. Programs use the
  names; the values only have to be distinct bits.
- **Default behavior:** none of the options, so items can neither be removed
  nor quit their program unless the program asks for it.
- **Reordering and removing:** dragging an item with Command held moves it
  along the bar; dragging it off the bar removes it if `RemovalAllowed`
  is set (and quits the program if `TerminationOnRemoval` is set), else it
  springs back. This is the classic desktop's behavior.
- **Menu's own items:** the items of the bundles Menu loads may be
  removed by the person (`NSStatusItemBehaviorRemovalAllowed`), as each
  can be unticked in the Menu preference pane, which brings them back.
  Removing one also unticks it in the pane's list.
- **Left out for one run:** a list of items given to Menu on its command
  line hides the others for that run only: their `visible` reads NO (so
  their refreshes stop) while their saved visibility stays.
- **What `autosaveName` stores:** visibility and the position among the
  items, in Menu's defaults domain under
  `StatusItem Visible <name>` and `StatusItem Position <name>`. The keys
  the menu extras were kept under before (`GSMenuExtraEnabled`,
  `GSMenuExtraOrder`) are read once and written under these (Q368).
- **Automatic name:** `Item-<n>` with n counting the program's items in
  creation order, so a program that makes its items in the same order keeps
  their places without naming them.
- **Menu and action:** with a menu set, a click opens the menu and no
  action is sent; without a menu, a click sends the action (on mouse up,
  or as `-sendActionOn:` asks), a double click the double action.
- **Vertical bar:** never; `isVertical` is NO and `thickness` is the
  height of Menu's bar.
- **Where items appear:** to the left of the clock group, in their saved
  positions; new items to the left of the existing ones. When the bar runs
  out of room, items are hidden from the left (`visible` stays YES).
- **Other programs:** a program's items are shown by Menu while the
  program runs and disappear when it ends. They reach Menu whatever theme
  the program uses: the client is `StatusItems.bundle`, loaded through the
  `GSAppKitUserBundles` default, never part of a theme.
- **How other programs' items travel:** the bundle links libStatusBar, so
  in the program the items are the library's own; `SBRemoteClient` sends
  the state of all of them (title, image, tool tip, length, enabled,
  autosave name, behavior, action mask, menu with submenus) to Menu with
  one oneway Distributed Objects message per run loop pass in which
  anything changed. Menu (`SBRemoteHost`, served by the status items host
  under `io.github.gershwin-desktop.StatusItems.<user>.<display>`) shows
  each as an item named `<bundle identifier> <autosave name>` (the process
  name for a program without a bundle; ` 2` and on when two running
  programs would share a name). A click, a chosen menu entry (by its index
  path), and the menu delegate's opening and closing travel back as oneway
  messages; entries the delegate adds when the menu opens show the next
  time it opens (Menu never changes a menu under the pointer). Nothing is
  contacted until the program makes its first item. Items go when the
  program's connection dies; Menu announces itself with a distributed
  notification when it starts, and a program that has items connects again.
  Menu's saved visibility wins when it first sees an item; after that
  either side's change reaches the other, and removing an item that has
  `NSStatusItemBehaviorTerminationOnRemoval` quits the program, not Menu.
  Not carried: custom views and `-popUpStatusItemMenu:`.
- **Tray icons of GTK and Qt programs:** without a session bus a program
  would draw these into the X system tray. The toolkit modules send them
  over the channel above instead (appindicator of GTK 2 and 3,
  `QSystemTrayIcon` of Qt 5 and 6), so Menu shows them as items and draws
  their menus. What stays in the X system tray is listed in
  `ToolkitModules/README.md`.
- **Other buttons and the wheel:** the right button opens an item's menu as
  the left one does. An item without a menu gets its action for the right
  or the other button only if it asked for them with `-sendActionOn:`
  (`NSRightMouseDownMask`, `NSOtherMouseDownMask`). The wheel turned over an
  item goes to its target if the target answers
  `-statusItem:scrollWheel:` (the tray's items do); otherwise nothing.
- **Click on an item without a menu:** the action is sent when the button
  comes up over the item, as with a button; released elsewhere, nothing.
- **Tray items (freedesktop StatusNotifierItem):** Menu is the status
  notifier watcher and a host (or only a host when another watcher runs).
  Each item becomes an `NSStatusItem` whose autosave name is `Tray <Id>`
  (`Tray <Id> 2` for a second item of the same Id), so the person can
  place and hide them like any other. A `Passive` item has length 0 and is
  hidden; `NeedsAttention` shows the attention icon. Its menu (DBusMenu)
  is the item's menu; without one the left button sends Activate, the
  right ContextMenu, the middle SecondaryActivate, the wheel Scroll. Icons
  come from the item's pixmaps (the size nearest the bar) or from PNG
  files of the icon themes; an icon only in SVG shows the title instead.
