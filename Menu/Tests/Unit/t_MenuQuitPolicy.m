/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The Quit Menu adds for programs whose menus have none: which menus have a
   Quit already, which programs keep Command-Q for themselves, the menu's
   name, and which windows Quit asks to close.  Menus like Chromium's, a GTK
   program's and a GNUstep application's are built here, so neither those
   programs nor a display are needed. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MenuQuitPolicy.h"

static NSMenuItem *Item(NSString *title, NSString *key, NSUInteger mods)
{
  NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle: title action: NULL keyEquivalent: key] autorelease];
  [item setKeyEquivalentModifierMask: mods];
  return item;
}

static NSMenu *MenuWith(NSString *title, NSArray *submenus)
{
  NSMenu *bar = [[[NSMenu alloc] initWithTitle: @""] autorelease];
  NSMenuItem *top = [[[NSMenuItem alloc] initWithTitle: title action: NULL keyEquivalent: @""] autorelease];
  NSMenu *sub = [[[NSMenu alloc] initWithTitle: title] autorelease];
  for (NSMenuItem *item in submenus)
    {
      [sub addItem: item];
    }
  [top setSubmenu: sub];
  [bar addItem: top];
  return bar;
}

static NSDictionary *Window(unsigned long w, int pid, NSString *machine, NSString *cls,
                            BOOL transient, BOOL deletable)
{
  NSMutableDictionary *d = [NSMutableDictionary dictionary];
  [d setObject: @(w) forKey: @"window"];
  [d setObject: @(pid) forKey: @"pid"];
  if (machine != nil)
    {
      [d setObject: machine forKey: @"machine"];
    }
  if (cls != nil)
    {
      [d setObject: cls forKey: @"class"];
    }
  [d setObject: @(transient) forKey: @"transient"];
  [d setObject: @(deletable) forKey: @"deletable"];
  return d;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  // Menus with submenus make their panels, which need the window server.
  [NSApplication sharedApplication];

  START_SET("labels");
  PASS(MenuQuitLabelMeansQuit(@"Quit"), "Quit");
  PASS(MenuQuitLabelMeansQuit(@"_Quit"), "a GTK mnemonic is ignored");
  PASS(MenuQuitLabelMeansQuit(@"E&xit"), "a Qt mnemonic is ignored");
  PASS(MenuQuitLabelMeansQuit(@"Exit…"), "a trailing ellipsis is ignored");
  PASS(MenuQuitLabelMeansQuit(@"Quit Inkscape"), "Quit and the name");
  PASS(MenuQuitLabelMeansQuit(@"Beenden"), "German");
  PASS(MenuQuitLabelMeansQuit(@"GIMP beenden"), "German with the name");
  PASS(MenuQuitLabelMeansQuit(@"Quitter"), "French");
  PASS(!MenuQuitLabelMeansQuit(@"Exit Full Screen"), "Exit Full Screen is not quitting");
  PASS(!MenuQuitLabelMeansQuit(@"Close Window"), "Close Window is not quitting");
  PASS(!MenuQuitLabelMeansQuit(@"Force Quit…"), "Force Quit is not the program's quit");
  PASS(!MenuQuitLabelMeansQuit(@""), "an empty label is not quitting");
  END_SET("labels");

  START_SET("menus");
  /* Chromium's File menu: no Quit, and Command-Shift-W closes a window */
  NSMenu *chromium = MenuWith(@"File", @[ Item(@"New tab", @"t", NSCommandKeyMask),
                                          Item(@"Close Window", @"w", NSCommandKeyMask | NSShiftKeyMask),
                                          Item(@"Close Tab", @"w", NSCommandKeyMask),
                                          Item(@"Print…", @"p", NSCommandKeyMask) ]);
  PASS(!MenuQuitMenuHasQuit(chromium), "Chromium's menus have no Quit");

  NSMenuItem *gtkQuit = Item(@"Leave", @"", 0);
  [gtkQuit setRepresentedObject: @"app.quit"];
  PASS(MenuQuitMenuHasQuit(MenuWith(@"File", @[ gtkQuit ])), "a GTK app.quit action is a Quit");
  NSMenuItem *unityQuit = Item(@"Leave", @"", 0);
  [unityQuit setRepresentedObject: @"unity.-Quit"];
  PASS(MenuQuitMenuHasQuit(MenuWith(@"File", @[ unityQuit ])), "an appmenu-gtk-module quit is a Quit");
  PASS(MenuQuitMenuHasQuit(MenuWith(@"File", @[ Item(@"Leave", @"q", NSControlKeyMask) ])),
       "Control-Q is a Quit");
  PASS(!MenuQuitMenuHasQuit(MenuWith(@"File", @[ Item(@"Leave", @"q", NSControlKeyMask | NSShiftKeyMask) ])),
       "Control-Shift-Q is not a Quit");
  PASS(MenuQuitMenuHasQuit(MenuWith(@"TextEdit", @[ Item(@"Quit TextEdit", @"q", NSCommandKeyMask) ])),
       "a GNUstep application's Quit is found");

  /* Deeper than the first level */
  NSMenu *nested = MenuWith(@"File", @[ Item(@"Open", @"o", NSCommandKeyMask) ]);
  NSMenuItem *more = Item(@"More", @"", 0);
  NSMenu *moreMenu = [[[NSMenu alloc] initWithTitle: @"More"] autorelease];
  [moreMenu addItem: Item(@"Exit", @"", 0)];
  [more setSubmenu: moreMenu];
  [[[[nested itemArray] objectAtIndex: 0] submenu] addItem: more];
  PASS(MenuQuitMenuHasQuit(nested), "a Quit in a submenu is found");

  /* Menu's own items do not count */
  NSMenu *withSystem = MenuWith(@"File", @[ Item(@"New tab", @"t", NSCommandKeyMask) ]);
  NSMenuItem *system = Item(@"⌘", @"", 0);
  NSMenu *systemMenu = [[[NSMenu alloc] initWithTitle: @"⌘"] autorelease];
  [systemMenu addItem: Item(@"Quit", @"", 0)];
  [system setSubmenu: systemMenu];
  [withSystem insertItem: system atIndex: 0];
  NSMenuItem *added = Item(@"Chromium", @"", 0);
  NSMenu *addedMenu = [[[NSMenu alloc] initWithTitle: @"Chromium"] autorelease];
  [addedMenu addItem: Item(@"Quit Chromium", @"q", NSCommandKeyMask)];
  [added setSubmenu: addedMenu];
  [added setRepresentedObject: MenuQuitAddedMenuMarker];
  [withSystem insertItem: added atIndex: 1];
  PASS(!MenuQuitMenuHasQuit(withSystem),
       "the system menu and the Quit Menu added are not the program's Quit");
  END_SET("menus");

  START_SET("programs");
  PASS(MenuQuitSkipsApplication(@"xterm", @"XTerm"), "xterm keeps Alt-Q");
  PASS(MenuQuitSkipsApplication(@"gnome-terminal-server", @"Gnome-terminal"), "GNOME Terminal");
  PASS(MenuQuitSkipsApplication(@"xfce4-terminal", @"Xfce4-terminal"), "Xfce Terminal");
  PASS(MenuQuitSkipsApplication(@"kitty", @"kitty"), "kitty");
  PASS(MenuQuitSkipsApplication(@"emacs", @"Emacs"), "Emacs");
  PASS(MenuQuitSkipsApplication(@"emacs-gtk", @"Emacs"), "Emacs built with GTK");
  PASS(!MenuQuitSkipsApplication(@"chromium", @"Chromium"), "Chromium gets a Quit");
  PASS(!MenuQuitSkipsApplication(@"google-chrome", @"Google-chrome"), "Google Chrome gets a Quit");
  PASS(!MenuQuitSkipsApplication(nil, nil), "a window without a class is not a terminal");
  PASS_EQUAL(MenuQuitApplicationName(@"Google-chrome"), @"Google Chrome", "Google Chrome's name");
  PASS_EQUAL(MenuQuitApplicationName(@"Chromium"), @"Chromium", "Chromium's name");
  PASS(MenuQuitApplicationName(@"") == nil, "no class, no name");
  PASS((MenuQuitAddsQuitForRecord(@{@"instance": @"chromium", @"class": @"Chromium"})),
       "Chromium's window gets a Quit");
  PASS(!(MenuQuitAddsQuitForRecord(@{@"instance": @"Workspace", @"class": @"GNUstep",
                                    @"gnustep": @YES})),
       "a GNUstep program, the Workspace among them, keeps its own menus");
  PASS(!(MenuQuitAddsQuitForRecord(@{@"instance": @"xterm", @"class": @"XTerm"})),
       "a terminal keeps Alt-Q");
  PASS(!(MenuQuitAddsQuitForRecord(@{})), "a window without a class gets none");
  PASS(!MenuQuitAddsQuitForRecord(nil), "nor does no window");
  END_SET("programs");

  START_SET("windows");
  NSDictionary *front = Window(1, 100, @"host", @"Chromium", NO, YES);
  NSArray *all = @[ front,
                    Window(2, 100, @"host", @"Chromium", NO, YES),
                    Window(3, 100, @"host", @"Chromium", YES, YES),
                    Window(4, 200, @"host", @"Chromium", NO, YES),
                    Window(5, 100, @"other", @"Chromium", NO, YES),
                    Window(6, 100, @"host", @"Chromium", NO, NO) ];
  PASS_EQUAL(MenuQuitWindowsToClose(all, front), (@[ @1, @2 ]),
             "the windows of the process, not its dialogs, another process, another machine "
             "or a window that cannot be asked to close");

  NSDictionary *noPid = Window(7, 0, nil, @"Leafpad", NO, YES);
  NSArray *byClass = @[ noPid, Window(8, 0, nil, @"Leafpad", NO, YES),
                        Window(9, 0, nil, @"Other", NO, YES) ];
  PASS_EQUAL(MenuQuitWindowsToClose(byClass, noPid), (@[ @7, @8 ]),
             "without a process the class decides");
  PASS_EQUAL(MenuQuitWindowsToClose(byClass, Window(10, 0, nil, nil, NO, YES)), (@[]),
             "nothing to go on, nothing is closed");
  PASS_EQUAL(MenuQuitWindowsToClose(all, nil), (@[]), "no window in front, nothing is closed");
  END_SET("windows");

  [arp release];
  return 0;
}
