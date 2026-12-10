/*
 * AppController.m
 *
 * MarkdownReader Application Delegate
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AppController.h"
#import "../MarkdownTextConverter/MarkdownConsumer.h"
#import "../MarkdownTextConverter/TextBlockLayoutManager.h"
#import <AppKit/AppKit.h>

// Document window geometry: a readable column, inset like a printed page
static const CGFloat MRDocumentWidth = 640.0;
static const CGFloat MRDocumentHeight = 760.0;
static const CGFloat MRDocumentTextInset = 16.0;
static const CGFloat MRCascadeOffset = 24.0;

@implementation AppController

- (void) applicationWillFinishLaunching: (NSNotification *)notifier
{
  NSString *appName = @"Markdown Reader";
  NSMenu *mainMenu = [[NSMenu alloc] initWithTitle: appName];
  NSMenuItem *item;

  NSMenu *appMenu = [[NSMenu alloc] initWithTitle: appName];
  [appMenu addItemWithTitle: [NSString stringWithFormat: @"About %@", appName]
                     action: @selector(showAboutPanel:)
              keyEquivalent: @""];
  [appMenu addItem: [NSMenuItem separatorItem]];
  [appMenu addItemWithTitle: [NSString stringWithFormat: @"Hide %@", appName]
                     action: @selector(hide:)
              keyEquivalent: @"h"];
  [appMenu addItemWithTitle: @"Hide Others"
                     action: @selector(hideOtherApplications:)
              keyEquivalent: @""];
  [appMenu addItemWithTitle: @"Show All"
                     action: @selector(unhideAllApplications:)
              keyEquivalent: @""];
  [appMenu addItem: [NSMenuItem separatorItem]];
  [appMenu addItemWithTitle: [NSString stringWithFormat: @"Quit %@", appName]
                     action: @selector(terminate:)
              keyEquivalent: @"q"];
  item = (NSMenuItem *)[mainMenu addItemWithTitle: appName action: NULL keyEquivalent: @""];
  [mainMenu setSubmenu: appMenu forItem: item];
  RELEASE(appMenu);

  NSMenu *fileMenu = [[NSMenu alloc] initWithTitle: @"File"];
  [fileMenu addItemWithTitle: @"Open..."
                      action: @selector(openDocument:)
               keyEquivalent: @"o"];
  item = [[NSMenuItem alloc] initWithTitle: @"Close All"
                                    action: @selector(closeAllWindows:)
                             keyEquivalent: @"w"];
  [item setKeyEquivalentModifierMask: (NSEventModifierFlagCommand | NSEventModifierFlagOption)];
  [fileMenu addItem: item];
  RELEASE(item);
  item = (NSMenuItem *)[mainMenu addItemWithTitle: @"File" action: NULL keyEquivalent: @""];
  [mainMenu setSubmenu: fileMenu forItem: item];
  RELEASE(fileMenu);

  // Documents are read-only, so Edit offers only what works on a selection
  NSMenu *editMenu = [[NSMenu alloc] initWithTitle: @"Edit"];
  [editMenu addItemWithTitle: @"Copy"
                      action: @selector(copy:)
               keyEquivalent: @"c"];
  [editMenu addItemWithTitle: @"Select All"
                      action: @selector(selectAll:)
               keyEquivalent: @"a"];
  [editMenu addItem: [NSMenuItem separatorItem]];
  [editMenu addItemWithTitle: @"Find..."
                      action: @selector(performFindPanelAction:)
               keyEquivalent: @"f"];
  item = (NSMenuItem *)[mainMenu addItemWithTitle: @"Edit" action: NULL keyEquivalent: @""];
  [mainMenu setSubmenu: editMenu forItem: item];
  RELEASE(editMenu);

  NSMenu *windowMenu = [[NSMenu alloc] initWithTitle: @"Window"];
  [windowMenu addItemWithTitle: @"Minimize"
                        action: @selector(performMiniaturize:)
                 keyEquivalent: @"m"];
  [windowMenu addItemWithTitle: @"Zoom"
                        action: @selector(performZoom:)
                 keyEquivalent: @""];
  [windowMenu addItemWithTitle: @"Close"
                        action: @selector(performClose:)
                 keyEquivalent: @"w"];
  [windowMenu addItem: [NSMenuItem separatorItem]];
  [windowMenu addItemWithTitle: @"Bring All to Front"
                        action: @selector(arrangeInFront:)
                 keyEquivalent: @""];
  item = (NSMenuItem *)[mainMenu addItemWithTitle: @"Window" action: NULL keyEquivalent: @""];
  [mainMenu setSubmenu: windowMenu forItem: item];
  [NSApp setWindowsMenu: windowMenu];
  RELEASE(windowMenu);

  [NSApp setMainMenu: mainMenu];
  RELEASE(mainMenu);
}

// Launched without a document: ask for one, as there is nothing to show yet.
// AppKit skips this when the app was started to open files.
- (BOOL) applicationShouldOpenUntitledFile: (NSApplication *)sender
{
  return YES;
}

- (BOOL) applicationOpenUntitledFile: (NSApplication *)sender
{
  // Deferred so the modal panel runs once the event loop is up
  [self performSelector: @selector(openDocument:) withObject: nil afterDelay: 0.0];
  return YES;
}

- (void) openDocument: (id)sender
{
  NSOpenPanel *panel = [NSOpenPanel openPanel];
  [panel setAllowsMultipleSelection: YES];
  [panel setCanChooseDirectories: NO];
  [panel setCanChooseFiles: YES];
  
  if ([panel runModalForDirectory: nil file: nil types: @[@"md", @"markdown", @"txt"]] == NSOKButton)
    {
      NSArray *files = [panel filenames];
      for (NSString *filename in files)
        {
          [self application: NSApp openFile: filename];
        }
    }
}

- (BOOL) application: (NSApplication *)app openFile: (NSString *)filename
{
  NSData *data = [NSData dataWithContentsOfFile: filename];
  if (!data)
    {
      [self reportDocument: filename
               notOpenedBecause: [self readFailureReasonForFile: filename]];
      return NO;
    }

  NSAttributedString *content = [MarkdownConsumer parseData: data
                                                    options: nil
                                         documentAttributes: NULL
                                                      error: NULL
                                                      class: [NSAttributedString class]];

  if (!content)
    {
      // The converter only gives up on text that is not UTF-8
      [self reportDocument: filename
               notOpenedBecause: @"Markdown Reader can only open plain text documents."];
      return NO;
    }

  // A page-like column that never runs past the usable screen height
  NSRect visible = [[NSScreen mainScreen] visibleFrame];
  NSRect contentRect = NSMakeRect(0, 0, MRDocumentWidth,
                                  MIN(MRDocumentHeight, NSHeight(visible) - MRCascadeOffset * 3));
  NSWindow *window = [[NSWindow alloc] initWithContentRect: contentRect
                                                 styleMask: NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask | NSResizableWindowMask
                                                   backing: NSBackingStoreBuffered
                                                     defer: NO];
  [window setTitle: [filename lastPathComponent]];

  // Each new document steps down and right from the last, starting top left
  static NSPoint cascadePoint;
  if (NSEqualPoints(cascadePoint, NSZeroPoint))
    {
      cascadePoint = NSMakePoint(NSMinX(visible) + MRCascadeOffset,
                                 NSMaxY(visible) - MRCascadeOffset);
    }
  cascadePoint = [window cascadeTopLeftFromPoint: cascadePoint];

  NSScrollView *scrollView = [[NSScrollView alloc] initWithFrame: [[window contentView] bounds]];
  [scrollView setHasVerticalScroller: YES];
  [scrollView setHasHorizontalScroller: NO];
  [scrollView setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
  [scrollView setBorderType: NSNoBorder];

  NSTextView *textView = [[NSTextView alloc] initWithFrame: [[scrollView contentView] bounds]];
  [textView setMinSize: NSMakeSize(0.0, [[scrollView contentView] bounds].size.height)];
  [textView setMaxSize: NSMakeSize(FLT_MAX, FLT_MAX)];
  [textView setVerticallyResizable: YES];
  [textView setHorizontallyResizable: NO];
  [textView setAutoresizingMask: NSViewWidthSizable];
  [[textView textContainer] setContainerSize: NSMakeSize([[scrollView contentView] bounds].size.width, FLT_MAX)];
  [[textView textContainer] setWidthTracksTextView: YES];
  // Draws the boxes behind code blocks, which the stock one leaves out
  TextBlockLayoutManager *layoutManager = [[TextBlockLayoutManager alloc] init];
  [[textView textContainer] replaceLayoutManager: layoutManager];
  RELEASE(layoutManager);
  
  // Set the attributed string
  [[textView textStorage] setAttributedString: content];
  [textView setEditable: NO];
  [textView setTextContainerInset: NSMakeSize(MRDocumentTextInset, MRDocumentTextInset)];

  [scrollView setDocumentView: textView];
  [window setContentView: scrollView];
  
  RELEASE(textView);
  RELEASE(scrollView);
  
  [window makeKeyAndOrderFront: self];
  // Ensure the window object is released when closed so we don't leak
  [window setReleasedWhenClosed: YES];

  return YES;
}

// The alert names the document and says in plain words why it did not open
- (void) reportDocument: (NSString *)filename notOpenedBecause: (NSString *)reason
{
  NSAlert *alert = [[NSAlert alloc] init];
  [alert setAlertStyle: NSWarningAlertStyle];
  [alert setMessageText: [NSString stringWithFormat:
    @"The document \"%@\" could not be opened.", [filename lastPathComponent]]];
  [alert setInformativeText: reason];
  [alert addButtonWithTitle: @"OK"];
  [alert runModal];
  RELEASE(alert);
}

- (NSString *) readFailureReasonForFile: (NSString *)filename
{
  NSFileManager *fm = [NSFileManager defaultManager];
  BOOL isDirectory = NO;
  if (![fm fileExistsAtPath: filename isDirectory: &isDirectory])
    {
      return @"The file could not be found. It may have been moved or deleted.";
    }
  if (isDirectory)
    {
      return @"It is a folder, not a document.";
    }
  if (![fm isReadableFileAtPath: filename])
    {
      return @"You do not have permission to open it.";
    }
  return @"The file could not be read.";
}

- (void) showAboutPanel: (id)sender
{
  Class infoPanelClass = NSClassFromString(@"GSInfoPanel");

  [NSApp orderFrontStandardAboutPanel: sender];
  /* The theme titles the panel after the executable, which has no space
   * in its name; the panel should carry the name the user sees. */
  for (NSWindow *w in [NSApp windows])
    {
      if (infoPanelClass != Nil && [w isKindOfClass: infoPanelClass])
        {
          [w setTitle: @"About Markdown Reader"];
        }
    }
}

- (IBAction) closeAllWindows: (id)sender
{
  for (NSWindow *w in [NSApp windows])
    {
      // Only close standard document windows
      if (![w isKindOfClass: [NSPanel class]])
        [w performClose: sender];
    }
}

- (BOOL) applicationShouldTerminateAfterLastWindowClosed: (NSApplication *)sender
{
  // Do not terminate the app when the last window closes; keep the app running
  return NO;
}

@end
