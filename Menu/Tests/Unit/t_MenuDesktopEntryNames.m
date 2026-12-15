/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Programs without an application bundle are named after their desktop
   entry: reading the entry, finding the entry of a window by its class,
   and shortening the entry's name to a menu title.  The entries are
   written here like those of GIMP, Chromium, gedit and xterm. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MenuDesktopEntryNames.h"

static NSMutableDictionary *Entry(NSString *file, NSString *name, NSString *wmClass)
{
  NSMutableDictionary *entry = [NSMutableDictionary dictionaryWithObjectsAndKeys:
                                 file, @"file", name, @"Name", nil];
  if (wmClass != nil)
    {
      [entry setObject: wmClass forKey: @"StartupWMClass"];
    }
  return entry;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("reading an entry")
    NSDictionary *gimp = MenuDesktopEntryFields(
      @"[Desktop Entry]\r\nType=Application\r\nName=GNU Image Manipulation Program\r\n"
      @"Name[de]=GNU Bildbearbeitungsprogramm\r\n# comment\r\nStartupWMClass=gimp-3.0\r\n"
      @"[Desktop Action new-window]\r\nName=New Window\r\n");
    PASS_EQUAL([gimp objectForKey: @"Name"], @"GNU Image Manipulation Program",
               "the name of the main group, not an action's, CR LF lines too");
    PASS_EQUAL([gimp objectForKey: @"StartupWMClass"], @"gimp-3.0", "and the class it declares");
    PASS(MenuDesktopEntryFields(@"[Desktop Entry]\nType=Link\nName=Site\n") == nil, "a link is no program");
    PASS(MenuDesktopEntryFields(@"[Desktop Entry]\nName=Old\nHidden=true\n") == nil, "a hidden entry is gone");
    PASS(MenuDesktopEntryFields(@"Name=Loose\n") == nil, "a name outside the group counts not");
    PASS(MenuDesktopEntryFields(@"[Desktop Entry]\nType=Application\n") == nil, "an entry without a name neither");
    PASS(MenuDesktopEntryFields(nil) == nil, "nor no text");
    PASS_EQUAL([MenuDesktopEntryFields(@"[Desktop Entry]\n Name = Spaced \n") objectForKey: @"Name"],
               @"Spaced", "spaces around keys and values go");
  END_SET("reading an entry")

  START_SET("the entry of a window")
    NSArray *entries = @[ Entry(@"chromium", @"Chromium Web Browser", @"chromium"),
                          Entry(@"gimp", @"GNU Image Manipulation Program", @"gimp-3.0"),
                          Entry(@"org.gnome.gedit", @"gedit", nil),
                          Entry(@"debian-xterm", @"XTerm", @"XTerm"),
                          Entry(@"brave-browser", @"Brave Web Browser", @"brave-origin"),
                          Entry(@"brave-origin", @"Brave Origin Beta", nil) ];
    PASS_EQUAL([MenuDesktopEntryForWindow(@"chromium", @"Chromium", entries) objectForKey: @"file"],
               @"chromium", "by the class it declares");
    PASS_EQUAL([MenuDesktopEntryForWindow(@"gimp", @"Gimp", entries) objectForKey: @"file"],
               @"gimp", "by its file name when the declared class differs (gimp-3.0)");
    PASS_EQUAL([MenuDesktopEntryForWindow(@"gedit", @"Gedit", entries) objectForKey: @"file"],
               @"org.gnome.gedit", "by the last part of a reverse domain file name");
    PASS_EQUAL([MenuDesktopEntryForWindow(@"brave-origin", @"Brave-origin", entries) objectForKey: @"file"],
               @"brave-browser", "a declared class outranks another entry's file name");
    PASS(MenuDesktopEntryForWindow(@"unknown", @"Unknown", entries) == nil, "a program without an entry has none");
    PASS(MenuDesktopEntryForWindow(nil, nil, entries) == nil, "nor a window without a class");
  END_SET("the entry of a window")

  START_SET("the short name")
    PASS_EQUAL(MenuDesktopEntryShortName(@"Chromium Web Browser", @[ @"Chromium", @"chromium" ]),
               @"Chromium", "the leading words that are the program");
    PASS_EQUAL(MenuDesktopEntryShortName(@"GNU Image Manipulation Program", @[ @"Gimp", @"gimp" ]),
               @"GIMP", "the initials that are");
    PASS_EQUAL(MenuDesktopEntryShortName(@"Python (v3.13)", @[ @"python3" ]), @"Python",
               "without a trailing parenthesis");
    PASS_EQUAL(MenuDesktopEntryShortName(@"Print Settings", @[ @"System-config-printer" ]),
               @"Print Settings", "a name unlike the class stays whole");
    PASS_EQUAL(MenuDesktopEntryShortName(@"gedit", @[ @"Gedit" ]), @"gedit", "written as the program writes it");
    PASS_EQUAL(MenuDesktopEntryShortName(@"Brave Web Browser", @[]), @"Brave Web Browser",
               "with nothing to compare, the name");
  END_SET("the short name")

  START_SET("the directories")
    NSArray *dirs = MenuDesktopEntryDirectories(@{}, @"/home/ada");
    PASS_EQUAL(dirs, (@[ @"/home/ada/.local/share/applications", @"/usr/local/share/applications",
                         @"/usr/share/applications",
                         @"/home/ada/.local/share/flatpak/exports/share/applications",
                         @"/var/lib/flatpak/exports/share/applications" ]),
               "the user's first, then the system's, then Flatpak's");
    dirs = MenuDesktopEntryDirectories(@{ @"XDG_DATA_HOME": @"/data", @"XDG_DATA_DIRS": @"/opt/share::/usr/share/" },
                                       @"/home/ada");
    PASS_EQUAL([dirs subarrayWithRange: NSMakeRange(0, 3)],
               (@[ @"/data/applications", @"/opt/share/applications", @"/usr/share/applications" ]),
               "as the environment says, without empty parts");
  END_SET("the directories")

  [pool release];
  return 0;
}
