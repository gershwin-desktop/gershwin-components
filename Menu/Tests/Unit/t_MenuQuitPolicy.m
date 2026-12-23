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
  PASS_EQUAL(MenuQuitApplicationName(@"com.anthropic.Claude"), @"Claude",
             "a reverse domain name gives its last part");
  PASS_EQUAL(MenuQuitApplicationName(@"org.mozilla.firefox"), @"Firefox", "capitalized");
  PASS_EQUAL(MenuQuitApplicationName(@"org.gnome.Nautilus"), @"Nautilus", "GNOME's file manager");
  PASS_EQUAL(MenuQuitApplicationName(@"io.github.some_app"), @"Some App", "spelled like other classes");
  PASS_EQUAL(MenuQuitApplicationName(@"Gimp-3.0"), @"Gimp 3.0", "a version is no domain");
  PASS_EQUAL(MenuQuitApplicationName(@"Org.Example.App"), @"Org.Example.App",
             "nor is a capitalized first part");
  PASS_EQUAL(MenuQuitApplicationName(@"com.example.2048"), @"Com.example.2048",
             "nor a last part that is not a word");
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


  START_SET("a Quit in the File menu");
  NSMenu *bar = [[[NSMenu alloc] initWithTitle: @""] autorelease];
  NSMenuItem *system = [[[NSMenuItem alloc] initWithTitle: @"\u2318" action: NULL keyEquivalent: @""] autorelease];
  [system setSubmenu: [[[NSMenu alloc] initWithTitle: @"\u2318"] autorelease]];
  [bar addItem: system];
  NSMenu *withFile = MenuWith(@"File", @[ Item(@"New", @"n", NSCommandKeyMask),
                                          [NSMenuItem separatorItem],
                                          Item(@"Close All", @"w", NSCommandKeyMask | NSShiftKeyMask),
                                          [NSMenuItem separatorItem],
                                          Item(@"Quit", @"q", NSCommandKeyMask) ]);
  NSMenuItem *fileItem = [[[withFile itemAtIndex: 0] retain] autorelease];
  [withFile removeItemAtIndex: 0];
  [bar addItem: fileItem];
  NSMenu *file = [fileItem submenu];
  NSMenuItem *quit = [file itemAtIndex: 4];
  NSMenuItem *added = [[[NSMenuItem alloc] initWithTitle: @"Gimp" action: NULL keyEquivalent: @""] autorelease];
  [added setRepresentedObject: MenuQuitAddedMenuMarker];
  [bar insertItem: added atIndex: 1];

  PASS(MenuQuitFirstApplicationMenuItem(bar) == fileItem,
       "the first of the program's menus is File, after the system menu and the added menu");
  PASS(MenuQuitFirstApplicationMenuItem([[[NSMenu alloc] initWithTitle: @""] autorelease]) == nil,
       "an empty bar has none");
  PASS(MenuQuitTitleNamesApplication(@"GIMP", @[ @"Gimp", @"gimp" ]), "GIMP names the program Gimp");
  PASS(MenuQuitTitleNamesApplication(@"Google Chrome", @[ @"google-chrome" ]) == NO,
       "a name is compared as written, without its spaces");
  PASS(MenuQuitTitleNamesApplication(@"LibreOffice", @[ @"Libre Office" ]), "spaces do not count");
  PASS(!MenuQuitTitleNamesApplication(@"File", @[ @"Gimp", @"gimp" ]), "File does not");
  PASS(!MenuQuitTitleNamesApplication(@"", @[ @"" ]), "nor does no title");

  NSArray *taken = MenuQuitTakeQuitFromMenu(file);
  PASS([taken count] == 2 && [[taken objectAtIndex: 0] objectForKey: @"item"] == quit,
       "Quit is taken, then the separator before it");
  PASS([file numberOfItems] == 3 && ![[file itemAtIndex: 2] isSeparatorItem],
       "File ends with Close All, without a separator at its end");
  PASS(!MenuQuitMenuHasQuit(bar), "the bar has no Quit left in the program's menus");

  NSMenu *app = [[[NSMenu alloc] initWithTitle: @"Gimp"] autorelease];
  [app addItem: quit];
  [quit setTitle: @"Quit Gimp"];
  /* The program still reports enabled and check states for "Quit" in File. */
  PASS(MenuQuitItemWithProgramTitle(file, @"Quit", taken) == quit,
       "the program's Quit in File is the moved item");
  PASS(MenuQuitItemWithProgramTitle(file, @"Close All", taken) == [file itemAtIndex: 2],
       "the other items of File are found by their titles");
  PASS(MenuQuitItemWithProgramTitle(app, @"Quit", taken) == nil,
       "not in a menu the Quit was not taken from");
  PASS(MenuQuitItemWithProgramTitle(file, @"Quit", nil) == nil,
       "nor when nothing was taken");
  PASS_EQUAL(MenuQuitProgramTitleOfItem(quit, taken), @"Quit",
             "the moved item has the program's title for its states");
  PASS_EQUAL(MenuQuitProgramTitleOfItem([file itemAtIndex: 0], taken), [[file itemAtIndex: 0] title],
             "another item has its own");
  PASS(MenuQuitProgramMenuOfItem(quit, taken) == file,
       "the moved item is still one of File for the program");
  PASS(MenuQuitProgramMenuOfItem([app itemAtIndex: 0], nil) == app,
       "an item that was not taken is in the menu it stands in");
  MenuQuitPutBack(taken);
  PASS([file numberOfItems] == 5 && [file itemAtIndex: 4] == quit
       && [[file itemAtIndex: 3] isSeparatorItem],
       "putting back restores File as it was");
  PASS_EQUAL([quit title], @"Quit", "under its own label");
  PASS([app numberOfItems] == 0, "and the item leaves the added menu");

  taken = MenuQuitTakeQuitFromMenu(file);
  [file addItem: Item(@"Quit", @"q", NSCommandKeyMask)];
  MenuQuitPutBack(taken);
  PASS([file numberOfItems] == 4, "a menu the program filled with a Quit again gets no second one");

  NSMenu *middle = MenuWith(@"File", @[ Item(@"Open", @"o", NSCommandKeyMask), [NSMenuItem separatorItem],
                                        Item(@"Exit", @"", 0), [NSMenuItem separatorItem],
                                        Item(@"Recent", @"", 0) ]);
  NSMenu *menu = [[middle itemAtIndex: 0] submenu];
  taken = MenuQuitTakeQuitFromMenu(menu);
  PASS([taken count] == 2 && [menu numberOfItems] == 3,
       "between two separators, Exit goes with one of them");
  NSMenuItem *leave = [[taken objectAtIndex: 0] objectForKey: @"item"];
  PASS(MenuQuitGiveQuitKey(leave) && [[leave keyEquivalent] isEqualToString: @"q"]
       && [leave keyEquivalentModifierMask] == NSCommandKeyMask, "without a key it gets Command-Q");
  PASS(!MenuQuitGiveQuitKey(leave), "only once");
  MenuQuitPutBack(taken);
  PASS([menu numberOfItems] == 5 && [[[menu itemAtIndex: 2] title] isEqualToString: @"Exit"],
       "and both come back where they were");
  PASS([[leave keyEquivalent] length] == 0 && [leave keyEquivalentModifierMask] == 0, "without the key");
  NSMenuItem *controlQ = Item(@"Quit", @"q", NSControlKeyMask);
  PASS(!MenuQuitGiveQuitKey(controlQ) && [controlQ keyEquivalentModifierMask] == NSControlKeyMask,
       "a program that knows the Q key keeps its own");

  NSMenu *nested = MenuWith(@"File", @[ Item(@"Open", @"o", NSCommandKeyMask) ]);
  PASS(MenuQuitTakeQuitFromMenu([[nested itemAtIndex: 0] submenu]) == nil, "a menu without Quit gives nothing");
  MenuQuitPutBack(nil);
  PASS(YES, "putting back nothing does nothing");
  END_SET("a Quit in the File menu");

  START_SET("the names of installed bundles");
  NSDictionary *list = @{ @"Claude.app": @"/Applications/Claude.app",
                          @"VLC media player.app": @"/Applications/VLC media player.app",
                          @"Brave Origin.app": @"/Applications/Brave Origin.app",
                          @"brave_origin.app": @"/Local/Applications/brave_origin.app",
                          @"Notes.txt": @"/Applications/Notes.txt",
                          @"Broken.app": @42 };
  NSDictionary *hints = @{ @"/Applications/Claude.app": @[ @"com.anthropic.Claude" ],
                           @"/Applications/VLC media player.app": @[ @"vlc" ] };
  NSDictionary *names = MenuQuitBundleNamesByClass(list, hints);
  PASS_EQUAL(MenuQuitBundleNameForWindow(@"claude", @"com.anthropic.Claude", names), @"Claude",
             "Claude's class names Claude.app, as in the Dock");
  PASS_EQUAL(MenuQuitBundleNameForWindow(@"vlc", @"Vlc", names), @"VLC media player",
             "the instance counts when the class does not");
  PASS_EQUAL(MenuQuitBundleNameForWindow(@"brave-origin", @"Brave-origin", names), @"Brave Origin",
             "the bundle's own name, without case, spaces, hyphens and underscores");
  PASS(MenuQuitBundleNameForWindow(@"gimp", @"Gimp", names) == nil, "a program without a bundle has none");
  PASS(MenuQuitBundleNameForWindow(nil, nil, names) == nil, "nor a window without a class");
  PASS([names objectForKey: @"notes"] == nil && [names objectForKey: @"broken"] == nil,
       "only applications with a path count");
  PASS_EQUAL(MenuQuitClassHintsInInfo(@{ @"GSX11WindowClass": @"vlc" }), (@[ @"vlc" ]), "one class");
  PASS_EQUAL(MenuQuitClassHintsInInfo(@{ @"GSX11WindowClass": @[ @"a", @3, @"b" ] }), (@[ @"a", @"b" ]),
             "a list of classes, without what is not one");
  PASS_EQUAL(MenuQuitClassHintsInInfo(@{}), (@[]), "none");
  END_SET("the names of installed bundles");

  START_SET("programs nothing installed names");
  PASS_EQUAL(MenuQuitFallbackName(@{ @"class": @"Gimp", @"instance": @"gimp" }), @"Gimp", "the class first");
  PASS_EQUAL(MenuQuitFallbackName(@{ @"class": @"sun-awt-X11-XFramePeer", @"instance": @"jetbrains-idea" }),
             @"Jetbrains Idea", "Java's class says nothing, the instance does");
  PASS_EQUAL(MenuQuitFallbackName(@{ @"class": @"Wine", @"instance": @"notepad.exe" }), @"Notepad",
             "a Windows program by its executable, without .exe");
  PASS_EQUAL(MenuQuitFallbackName(@{ @"executable": @"/opt/tool/bin/frobnicate" }), @"Frobnicate",
             "without a class, the executable");
  PASS_EQUAL(MenuQuitFallbackName(@{ @"class": @"java", @"executable": @"/usr/bin/java",
                                     @"title": @"Untitled - Sweet Home 3D" }),
             @"Sweet Home 3D", "an interpreter says nothing, the title's program part does");
  PASS_EQUAL(MenuQuitFallbackName(@{ @"executable": @"/usr/bin/python3.13", @"title": @"Calculator" }),
             @"Calculator", "a versioned interpreter neither");
  PASS(MenuQuitFallbackName(@{ @"title": @"A very long page title that is surely no program name at all" }) == nil,
       "a long title is no name");
  PASS(MenuQuitFallbackName(@{}) == nil, "nothing names nothing");
  PASS(MenuQuitNameIsGeneric(@"ruby3.3") && MenuQuitNameIsGeneric(@"wine64-preloader")
       && !MenuQuitNameIsGeneric(@"rubymine"), "interpreters, not programs named like them");
  PASS_EQUAL(MenuQuitTitleProgramPart(@"report.odt \u2014 Writer"), @"Writer", "the part after a dash");
  PASS((MenuQuitAddsQuitForRecord(@{ @"executable": @"/opt/tool/bin/frobnicate" })),
       "a program named only by its executable gets a Quit");
  PASS((MenuQuitAddsMenuForRecord(@{ @"instance": @"xterm", @"class": @"XTerm" })),
       "a terminal gets the menu");
  PASS(!(MenuQuitAddsQuitForRecord(@{ @"instance": @"xterm", @"class": @"XTerm" })),
       "but not Command-Q");
  PASS(!(MenuQuitAddsMenuForRecord(@{ @"instance": @"Workspace", @"class": @"GNUstep", @"gnustep": @YES })),
       "a GNUstep program gets none, its menus are its own");
  PASS(!MenuQuitAddsMenuForRecord(@{}) && !MenuQuitAddsMenuForRecord(nil),
       "nor a window nothing names");
  END_SET("programs nothing installed names");

  START_SET("Command-Q of the added Quit")
    NSDictionary *xterm = @{ @"instance": @"xterm", @"class": @"XTerm" };
    NSDictionary *emacs = @{ @"instance": @"emacs", @"class": @"Emacs" };
    NSDictionary *xlogo = @{ @"instance": @"xlogo", @"class": @"XLogo" };
    PASS(MenuQuitAddedQuitTakesKey(xterm, NO),
         "a terminal without menus of its own gets Command-Q");
    PASS(!MenuQuitAddedQuitTakesKey(emacs, YES),
         "Emacs with its own menus keeps the key");
    PASS(MenuQuitAddedQuitTakesKey(xlogo, NO) && MenuQuitAddedQuitTakesKey(xlogo, YES),
         "any other program gets it either way");
    PASS(!MenuQuitAddedQuitTakesKey(@{ @"instance": @"Workspace", @"class": @"GNUstep", @"gnustep": @YES }, NO),
         "a GNUstep program gets no added Quit");
    PASS(!MenuQuitAddedQuitTakesKey(nil, NO), "nor does no window");

    NSMenu *bar = [[[NSMenu alloc] initWithTitle: @"bar"] autorelease];
    [bar addItemWithTitle: @"\u2318" action: NULL keyEquivalent: @""];
    NSMenuItem *added = (NSMenuItem *)[bar addItemWithTitle: @"XTerm" action: NULL keyEquivalent: @""];
    [added setRepresentedObject: MenuQuitAddedMenuMarker];
    PASS(!MenuQuitMenuHasProgramMenus(bar), "the system menu and the added menu are Menu's own");
    PASS(!MenuQuitMenuHasProgramMenus(nil), "no menu has none");
    [bar addItemWithTitle: @"File" action: NULL keyEquivalent: @""];
    PASS(MenuQuitMenuHasProgramMenus(bar), "a File menu is the program's");
  END_SET("Command-Q of the added Quit")

  [arp release];
  return 0;
}
