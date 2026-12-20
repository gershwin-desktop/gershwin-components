/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "BooksAppDelegate.h"
#import "ComicArchive.h"
#import "BookshelfController.h"
#import "LibraryStore.h"
#import "LibraryBook.h"
#import "OPDSBrowserController.h"

@implementation BooksAppDelegate
{
  BookshelfController *_shelf;
  OPDSBrowserController *_browser;
  BOOL _launchedWithFile;
}

- (void)applicationWillFinishLaunching:(NSNotification *)notifier
{
  [self buildMainMenu];
}

- (void)applicationDidFinishLaunching:(NSNotification *)notifier
{
  if (_shelf == nil)
    _shelf = [[BookshelfController alloc] init];
  // Restore the book that was left open: open it directly and keep the shelf
  // hidden. Only fall back to the bookshelf when nothing was open before.
  if (!_launchedWithFile)
    {
      NSString *last = [[LibraryStore sharedStore] currentBookPath];
      if (last != nil && [[NSFileManager defaultManager] fileExistsAtPath:last])
        {
          LibraryBook *b = [_shelf bookForPath:last];
          if (b && [_shelf openBook:b])
            return;
        }
      [_shelf showWindow:self];
    }
}

- (void)buildMainMenu
{
  // Build a fresh main menu rather than appending to GNUstep's default one,
  // which already carries an application menu; otherwise we'd get two "Books".
  NSMenu *mainMenu = [[NSMenu alloc] initWithTitle:@"MainMenu"];
  NSString *appName = [[NSProcessInfo processInfo] processName];

  NSMenu *appMenu = [[NSMenu alloc] initWithTitle:appName];
  [appMenu addItemWithTitle:[NSString stringWithFormat:NSLocalizedString(@"About %@", nil), appName]
                      action:@selector(orderFrontStandardAboutPanel:)
               keyEquivalent:@""];
  [appMenu addItem:[NSMenuItem separatorItem]];
  [appMenu addItemWithTitle:[NSString stringWithFormat:NSLocalizedString(@"Hide %@", nil), appName]
                      action:@selector(hide:)
               keyEquivalent:@"h"];
  [appMenu addItemWithTitle:NSLocalizedString(@"Hide Others", nil)
                      action:@selector(hideOtherApplications:)
               keyEquivalent:@""];
  [appMenu addItemWithTitle:NSLocalizedString(@"Show All", nil)
                      action:@selector(unhideAllApplications:)
               keyEquivalent:@""];
  [appMenu addItem:[NSMenuItem separatorItem]];
  [appMenu addItemWithTitle:[NSString stringWithFormat:NSLocalizedString(@"Quit %@", nil), appName]
                      action:@selector(terminate:)
               keyEquivalent:@"q"];
  NSMenuItem *appItem = (NSMenuItem *)[mainMenu addItemWithTitle:appName action:NULL keyEquivalent:@""];
  [mainMenu setSubmenu:appMenu forItem:appItem];

  NSMenu *fileMenu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"File", nil)];
  [fileMenu addItemWithTitle:NSLocalizedString(@"Add Book...", nil)
                       action:@selector(addBookFromMenu:)
                keyEquivalent:@"o"];
  [fileMenu addItemWithTitle:NSLocalizedString(@"Book Store", nil)
                       action:@selector(browseStore:)
                keyEquivalent:@"S"];
  [fileMenu addItemWithTitle:NSLocalizedString(@"Open Library", nil)
                       action:@selector(showShelf:)
                keyEquivalent:@""];
  NSMenuItem *fileItem = (NSMenuItem *)[mainMenu addItemWithTitle:NSLocalizedString(@"File", nil) action:NULL keyEquivalent:@""];
  [mainMenu setSubmenu:fileMenu forItem:fileItem];

  NSMenu *editMenu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Edit", nil)];
  [editMenu addItemWithTitle:NSLocalizedString(@"Undo", nil) action:@selector(undo:) keyEquivalent:@"z"];
  [editMenu addItemWithTitle:NSLocalizedString(@"Redo", nil) action:@selector(redo:) keyEquivalent:@"Z"];
  [editMenu addItem:[NSMenuItem separatorItem]];
  [editMenu addItemWithTitle:NSLocalizedString(@"Cut", nil) action:@selector(cut:) keyEquivalent:@"x"];
  [editMenu addItemWithTitle:NSLocalizedString(@"Copy", nil) action:@selector(copy:) keyEquivalent:@"c"];
  [editMenu addItemWithTitle:NSLocalizedString(@"Paste", nil) action:@selector(paste:) keyEquivalent:@"v"];
  [editMenu addItemWithTitle:NSLocalizedString(@"Select All", nil) action:@selector(selectAll:) keyEquivalent:@"a"];
  [editMenu addItem:[NSMenuItem separatorItem]];
  // Highlighting is its own command so that selecting text to copy it never
  // leaves a mark in the book.
  [editMenu addItemWithTitle:NSLocalizedString(@"Highlight Selection", nil)
                      action:@selector(highlightSelection:)
               keyEquivalent:@"H"];
  NSMenuItem *editItem = (NSMenuItem *)[mainMenu addItemWithTitle:NSLocalizedString(@"Edit", nil) action:NULL keyEquivalent:@""];
  [mainMenu setSubmenu:editMenu forItem:editItem];

  NSMenu *windowMenu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Window", nil)];
  [windowMenu addItemWithTitle:NSLocalizedString(@"Minimize", nil) action:@selector(performMiniaturize:) keyEquivalent:@"m"];
  [windowMenu addItemWithTitle:NSLocalizedString(@"Zoom", nil) action:@selector(performZoom:) keyEquivalent:@""];
  [windowMenu addItem:[NSMenuItem separatorItem]];
  [windowMenu addItemWithTitle:NSLocalizedString(@"Bring All to Front", nil)
                        action:@selector(arrangeInFront:)
                 keyEquivalent:@""];
  NSMenuItem *windowItem = (NSMenuItem *)[mainMenu addItemWithTitle:NSLocalizedString(@"Window", nil) action:NULL keyEquivalent:@""];
  [mainMenu setSubmenu:windowMenu forItem:windowItem];
  [NSApp setWindowsMenu:windowMenu];

  /* No Help menu: Books ships no help pages, and an empty menu only
   * shows up grayed out. */

  [NSApp setMainMenu:mainMenu];
}

- (void)addBookFromMenu:(id)sender
{
  if (_shelf == nil) _shelf = [[BookshelfController alloc] init];
  [_shelf addBook:sender];
}

- (void)showShelf:(id)sender
{
  if (_shelf == nil) _shelf = [[BookshelfController alloc] init];
  [_shelf showWindow:self];
}

- (void)browseStore:(id)sender
{
  if (_browser == nil)
    _browser = [[OPDSBrowserController alloc] initWithFeedURL:nil title:nil];
  [_browser showWindow:self];
}

- (BOOL)application:(NSApplication *)app openFile:(NSString *)filename
{
  if ([[filename pathExtension] caseInsensitiveCompare:@"epub"] == NSOrderedSame
      || [ComicArchive isComicPath:filename])
    {
      _launchedWithFile = YES;
      [[LibraryStore sharedStore] addBookAtPath:filename];
      if (_shelf == nil) _shelf = [[BookshelfController alloc] init];
      if ([_shelf openBookForPath:filename])
        return YES;
      [_shelf showWindow:self];
      return YES;
    }
  return NO;
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)app
{
  // Only quit when the shelf itself is closed. Other windows (reader, store)
  // closing should not terminate the app while the shelf is still around
  // (even if hidden).
  for (NSWindow *win in [app windows])
    {
      if ([win isVisible] && win != [_shelf window])
        return NO;
    }
  return YES;
}

@end
