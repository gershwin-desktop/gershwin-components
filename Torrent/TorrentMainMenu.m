/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import "TorrentMainMenu.h"

/* Qt's Ctrl shortcuts are Command shortcuts on the GNUstep side; Command is the
 * modifier the desktop's own menus use, so the keys stay where users expect. */
static const NSUInteger kCommand = NSCommandKeyMask;
static const NSUInteger kShift = NSShiftKeyMask;
static const NSUInteger kOption = NSAlternateKeyMask;

/* Goes to whatever has the keyboard, not to the window controller. */
static NSMenuItem *ResponderItem(NSString *title, SEL action, NSString *key)
{
  return [[NSMenuItem alloc] initWithTitle: title action: action keyEquivalent: key];
}

static NSString *KeyString(unichar character)
{
  return [NSString stringWithCharacters: &character length: 1];
}

static NSMenuItem *MenuItem(NSString *title, SEL action, NSString *key, NSUInteger modifiers)
{
  NSMenuItem *item = [[NSMenuItem alloc] initWithTitle: title action: action keyEquivalent: key];
  [item setKeyEquivalentModifierMask: modifiers];
  return item;
}

static NSMenuItem *CheckableItem(NSString *title, SEL action)
{
  NSMenuItem *item = MenuItem(title, action, @"", 0);
  return item;
}

static NSMenuItem *Submenu(NSString *title, NSArray<NSMenuItem *> *items)
{
  NSMenu *menu = [[NSMenu alloc] initWithTitle: title];
  for (NSMenuItem *item in items)
    {
      [menu addItem: item];
    }
  NSMenuItem *holder = [[NSMenuItem alloc] initWithTitle: title action: NULL keyEquivalent: @""];
  [holder setSubmenu: menu];
  /* What NSMenu does for its own submenus; without it the item is disabled. */
  [holder setTarget: menu];
  [holder setAction: @selector(submenuAction:)];
  return holder;
}

static NSMenuItem *Separator(void)
{
  NSMenuItem *separator = (NSMenuItem *)[NSMenuItem separatorItem];
  return separator;
}

/* Actions that belong to the application itself go to NSApp (nil target); the
 * rest go to the window controller that owns the torrent list. */
static void Retarget(NSMenu *menu, id target)
{
  for (NSMenuItem *item in [menu itemArray])
    {
      SEL action = [item action];
      if (action == @selector(terminate:) || action == @selector(orderFrontStandardAboutPanel:)
          || action == @selector(hide:) || action == @selector(hideOtherApplications:)
          || action == @selector(unhideAllApplications:) || action == @selector(performClose:)
          || action == @selector(performMiniaturize:) || action == @selector(performZoom:))
        {
          continue;
        }
      if ([item submenu] == nil)
        {
          [item setTarget: target];
        }
      else
        {
          Retarget([item submenu], target);
        }
    }
}

@implementation TorrentMainMenu

+ (NSArray<NSMenuItem *> *)torrentItems
{
  NSMenuItem *queueTop = MenuItem(@"Move to Top", @selector(queueMoveTop:), @"", 0);
  NSMenuItem *queueUp = MenuItem(@"Move Up", @selector(queueMoveUp:), KeyString(NSUpArrowFunctionKey), kCommand);
  NSMenuItem *queueDown = MenuItem(@"Move Down", @selector(queueMoveDown:), KeyString(NSDownArrowFunctionKey), kCommand);
  NSMenuItem *queueBottom = MenuItem(@"Move to Bottom", @selector(queueMoveBottom:), @"", 0);
  NSMenuItem *queue = Submenu(@"Queue", @[queueTop, queueUp, queueDown, queueBottom]);

  return @[
    MenuItem(@"Properties", @selector(showProperties:), KeyString(NSCarriageReturnCharacter), kOption),
    MenuItem(@"Open Folder", @selector(openTorrentFolder:), @"e", kCommand),
    Separator(),
    MenuItem(@"Start", @selector(startSelectedTorrents:), @"s", kCommand),
    MenuItem(@"Start Now", @selector(startSelectedTorrentsNow:), @"s", kCommand | kShift),
    queue,
    MenuItem(@"Ask Tracker for More Peers", @selector(askTrackerForMorePeers:), @"", 0),
    MenuItem(@"Pause", @selector(stopSelectedTorrents:), @"p", kCommand),
    Separator(),
    MenuItem(@"Set Location...", @selector(setLocation:), @"", 0),
    MenuItem(@"Verify Local Data", @selector(verifySelectedTorrents:), @"", 0),
    MenuItem(@"Copy Magnet Link to Clipboard", @selector(copyMagnetLink:), @"", 0),
    Separator(),
    /* No key equivalent: the menu would take Backspace from every text field.
     * The list handles Delete itself. */
    MenuItem(@"Remove", @selector(removeSelectedTorrents:), @"", 0),
    MenuItem(@"Delete Files and Remove", @selector(deleteSelectedTorrents:), @"", 0),
  ];
}

/* Also the context menu of the list. */
+ (NSMenu *)torrentMenuWithTarget: (id)target
{
  NSMenuItem *holder = Submenu(@"Torrent", [self torrentItems]);
  Retarget([holder submenu], target);
  return [holder submenu];
}

+ (NSMenu *)trayMenuWithTarget: (id)target
{
  NSMenuItem *holder = Submenu(@"Torrent", @[
    MenuItem(@"Open...", @selector(openTorrentFile:), @"", 0),
    MenuItem(@"Open URL...", @selector(openTorrentURL:), @"", 0),
    Separator(),
    MenuItem(@"Preferences...", @selector(showPreferences:), @"", 0),
    Separator(),
    MenuItem(@"Show or Hide Main Window", @selector(toggleMainWindow:), @"", 0),
    MenuItem(@"Start All", @selector(startAllTorrents:), @"", 0),
    MenuItem(@"Pause All", @selector(pauseAllTorrents:), @"", 0),
    MenuItem(@"Quit", @selector(terminate:), @"", 0),
  ]);
  Retarget([holder submenu], target);
  return [holder submenu];
}

+ (NSMenu *)mainMenuWithTarget: (id)target
{
  NSMenu *mainMenu = [[NSMenu alloc] initWithTitle: @"Torrent"];

  /* Application */
  NSArray *application = @[
    MenuItem(@"About Torrent", @selector(orderFrontStandardAboutPanel:), @"", 0),
    Separator(),
    MenuItem(@"Preferences...", @selector(showPreferences:), @",", kCommand),
    Separator(),
    MenuItem(@"Hide Torrent", @selector(hide:), @"h", kCommand),
    MenuItem(@"Hide Others", @selector(hideOtherApplications:), @"h", kCommand | kOption),
    MenuItem(@"Show All", @selector(unhideAllApplications:), @"", 0),
    Separator(),
    MenuItem(@"Quit Torrent", @selector(terminate:), @"q", kCommand),
  ];

  /* File */
  NSArray *file = @[
    MenuItem(@"Open...", @selector(openTorrentFile:), @"o", kCommand),
    MenuItem(@"Open URL...", @selector(openTorrentURL:), @"u", kCommand),
    MenuItem(@"New...", @selector(newTorrent:), @"n", kCommand),
    Separator(),
    MenuItem(@"Close Window", @selector(performClose:), @"w", kCommand),
  ];

  /* Edit */
  /* The three standard items are what lets text fields cut, copy and paste. */
  NSArray *edit = @[
    ResponderItem(@"Cut", @selector(cut:), @"x"),
    ResponderItem(@"Copy", @selector(copy:), @"c"),
    ResponderItem(@"Paste", @selector(paste:), @"v"),
    Separator(),
    MenuItem(@"Select All", @selector(selectAllTorrents:), @"a", kCommand),
    MenuItem(@"Deselect All", @selector(deselectAllTorrents:), @"a", kCommand | kShift),
    Separator(),
    MenuItem(@"Change Session...", @selector(changeSession:), @"", 0),
  ];

  NSMutableArray *transfers = [NSMutableArray arrayWithArray: [self torrentItems]];
  [transfers addObject: Separator()];
  [transfers addObject: MenuItem(@"Start All", @selector(startAllTorrents:), @"", 0)];
  [transfers addObject: MenuItem(@"Pause All", @selector(pauseAllTorrents:), @"", 0)];

  /* View: the sort items are one radio group; the window controller sets the state. */
  NSArray *view = @[
    CheckableItem(@"Compact View", @selector(toggleCompactView:)),
    Separator(),
    CheckableItem(@"Toolbar", @selector(toggleToolbar:)),
    CheckableItem(@"Filterbar", @selector(toggleFilterBar:)),
    CheckableItem(@"Statusbar", @selector(toggleStatusBar:)),
    Separator(),
    CheckableItem(@"Sort by Activity", @selector(sortByActivity:)),
    CheckableItem(@"Sort by Age", @selector(sortByAge:)),
    CheckableItem(@"Sort by Name", @selector(sortByName:)),
    CheckableItem(@"Sort by Progress", @selector(sortByProgress:)),
    CheckableItem(@"Sort by Queue", @selector(sortByQueue:)),
    CheckableItem(@"Sort by Ratio", @selector(sortByRatio:)),
    CheckableItem(@"Sort by Size", @selector(sortBySize:)),
    CheckableItem(@"Sort by State", @selector(sortByState:)),
    CheckableItem(@"Sort by Time Left", @selector(sortByETA:)),
    Separator(),
    CheckableItem(@"Reverse Sort Order", @selector(reverseSortOrder:)),
  ];

  NSArray *window = @[
    MenuItem(@"Minimize", @selector(performMiniaturize:), @"m", kCommand),
    MenuItem(@"Zoom", @selector(performZoom:), @"", 0),
  ];

  NSArray *help = @[
    MenuItem(@"Statistics", @selector(showStatistics:), @"", 0),
    Separator(),
    MenuItem(@"Donate", @selector(donate:), @"", 0),
    Separator(),
    MenuItem(@"Contents", @selector(showHelp:), KeyString(NSF1FunctionKey), 0),
  ];

  [mainMenu addItem: Submenu(@"Torrent", application)];
  [mainMenu addItem: Submenu(@"File", file)];
  [mainMenu addItem: Submenu(@"Edit", edit)];
  [mainMenu addItem: Submenu(@"Transfers", transfers)];
  [mainMenu addItem: Submenu(@"View", view)];
  NSMenuItem *windowItem = Submenu(@"Window", window);
  [mainMenu addItem: windowItem];
  [mainMenu addItem: Submenu(@"Help", help)];
  [NSApp setWindowsMenu: [windowItem submenu]];

  for (NSMenuItem *topItem in [mainMenu itemArray])
    {
      Retarget([topItem submenu], target);
    }
  return mainMenu;
}

@end
