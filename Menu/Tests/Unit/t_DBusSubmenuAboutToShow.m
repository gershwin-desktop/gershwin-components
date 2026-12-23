/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A program's D-Bus submenus are filled when they open: the menu shows
   what the program exports after AboutToShow and the "opened" event, on the
   first opening and on every later one, and the program hears when it
   closes.  Real menus are opened and closed the way the menu bar's tracking
   does it, so DISPLAY has to name a private X server; the connection with
   the program behind it, the shortcuts and the Quit controller are
   stand-ins. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "GSTestPlainTheme.h"
#import "DBusMenuParser.h"
#import "DBusSubmenuManager.h"

@interface X11ShortcutManager : NSObject
@end
@implementation X11ShortcutManager
+ (id) sharedManager
{
  return nil;
}
@end

@interface MenuQuitController : NSObject
@end
@implementation MenuQuitController
+ (id) sharedController
{
  return nil;
}
@end

static NSArray *Item(int itemId, NSString *label, NSArray *children)
{
  NSMutableDictionary *properties = [NSMutableDictionary dictionary];
  [properties setObject: label forKey: @"label"];
  if (children != nil)
    {
      [properties setObject: @"submenu" forKey: @"children-display"];
    }
  return [NSArray arrayWithObjects: [NSNumber numberWithInt: itemId], properties,
                    children != nil ? children : [NSArray array], nil];
}

static NSArray *Separator(int itemId)
{
  return [NSArray arrayWithObjects: [NSNumber numberWithInt: itemId],
                    [NSDictionary dictionaryWithObject: @"separator" forKey: @"type"],
                    [NSArray array], nil];
}

/* A program that numbers its whole menu anew and adds a page to its History
   whenever that is opened, as Firefox does. */
@interface GNUDBusConnection : NSObject
{
@public
  NSMutableArray *calls;
  int base;
  int pages;
  BOOL hangs;
}
@property (nonatomic, assign) int replyTimeout;
@end

@implementation GNUDBusConnection
- (id) init
{
  if ((self = [super init]) != nil)
    {
      calls = [NSMutableArray new];
      base = 100;
      _replyTimeout = 5000;
    }
  return self;
}
- (void) dealloc
{
  [calls release];
  [super dealloc];
}
- (NSArray *) layout
{
  NSMutableArray *history = [NSMutableArray array];
  int i;
  [history addObject: Separator(base + 10)];
  [history addObject: Item(base + 11, @"Show All History", nil)];
  [history addObject: Separator(base + 12)];
  [history addObject: Separator(base + 13)];
  for (i = 0; i < pages; i++)
    {
      [history addObject: Item(base + 20 + i, @"Same Title", nil)];
    }
  [history addObject: Item(base + 14, @"Recently Closed",
                           [NSArray arrayWithObject: Item(base + 15, @"A Page", nil)])];
  [history addObject: Separator(base + 16)];
  return Item(0, @"Root", [NSArray arrayWithObjects:
    Item(base + 1, @"History", history), nil]);
}
- (id) callMethod: (NSString *)method
        onService: (NSString *)service
       objectPath: (NSString *)path
        interface: (NSString *)interface
        arguments: (NSArray *)arguments
{
  int itemId = [[arguments objectAtIndex: 0] intValue];
  if ([method isEqualToString: @"GetLayout"])
    {
      return hangs ? nil : [NSArray arrayWithObjects: [NSNumber numberWithInt: 1],
                                      [self layout], nil];
    }
  NSString *what = [method isEqualToString: @"Event"] ? [arguments objectAtIndex: 1] : method;
  [calls addObject: [NSString stringWithFormat: @"%@ %d", what, itemId - base]];
  if ([what isEqualToString: @"opened"] && itemId == base + 1)
    {
      base += 100;
      pages++;
    }
  return [NSNumber numberWithBool: NO];
}
- (BOOL) awaitSignalOfInterface: (NSString *)interfaceName
                     objectPath: (NSString *)objectPath
                        timeout: (int)timeout
                     afterCalls: (void (^)(void))body
{
  body();
  return YES;
}
@end

static NSString *TitlesOf(NSMenu *menu)
{
  NSMutableArray *titles = [NSMutableArray array];
  NSEnumerator *e = [[menu itemArray] objectEnumerator];
  NSMenuItem *item;
  while ((item = [e nextObject]) != nil)
    {
      [titles addObject: [item isSeparatorItem] ? @"-" : [item title]];
    }
  return [titles componentsJoinedByString: @"|"];
}

static void Open(NSMenu *menu, NSInteger index)
{
  [[menu menuRepresentation] attachSubmenuForItemAtIndex: index];
}

/* A menu with a separator for each "-" and an item for each other title. */
static NSString *TitlesShownFor(NSString *titles)
{
  NSMenu *menu = [[[NSMenu alloc] initWithTitle: @"Edit"] autorelease];
  NSMutableArray *children = [NSMutableArray array];

  for (NSString *title in [titles componentsSeparatedByString: @"|"])
    {
      int itemId = 100 + (int)[children count];
      [children addObject: [title isEqual: @"-"] ? Separator(itemId)
                                                 : Item(itemId, title, nil)];
    }
  [DBusMenuParser addItemsFromLayoutChildren: children
                                      toMenu: menu
                                 serviceName: nil
                                  objectPath: nil
                              dbusConnection: nil];
  return TitlesOf(menu);
}

int main(void)
{
  GSTestUsePlainTheme();
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  [NSApplication sharedApplication];

  GNUDBusConnection *program = [[GNUDBusConnection new] autorelease];
  NSMenu *bar = [DBusMenuParser parseMenuFromDBusResult:
                   [NSArray arrayWithObjects: [NSNumber numberWithInt: 1], [program layout], nil]
                                            serviceName: @":1.10"
                                             objectPath: @"/com/canonical/menu/0"
                                         dbusConnection: program];
  [bar retain];
  [bar display];
  NSMenu *history = [[bar itemAtIndex: 0] submenu];

  START_SET("a submenu filled when it opens");
  PASS_EQUAL(TitlesOf(history), @"Show All History|-|Recently Closed",
             "no separator stands first, last or next to another one");
  Open(bar, 0);
  PASS_EQUAL([program->calls componentsJoinedByString: @", "], @"AboutToShow 1, opened 1",
             "the program is told that the submenu opens");
  PASS_EQUAL(TitlesOf(history), @"Show All History|-|Same Title|Recently Closed",
             "the first opening shows what the program filled in");

  [program->calls removeAllObjects];
  Open(history, 3);
  PASS_EQUAL([program->calls componentsJoinedByString: @", "], @"AboutToShow 14, opened 14",
             "a nested submenu is asked for by the id it has now");
  [program->calls removeAllObjects];
  /* Menu ends the tracking by closing the menu itself, which then still
     names the submenu that was open in it. */
  [history close];
  PASS_EQUAL([program->calls componentsJoinedByString: @", "], @"closed 14, closed 1",
             "the program is told once of each submenu that closes");

  Open(bar, 0);
  PASS_EQUAL(TitlesOf(history), @"Show All History|-|Same Title|Same Title|Recently Closed",
             "the next opening asks the program again");
  PASS([history attachedMenu] == nil,
       "a submenu open at the last closing is forgotten with its item");
  END_SET("a submenu filled when it opens");

  START_SET("items of the same title");
  [program->calls removeAllObjects];
  NSMenuItem *second = [history itemAtIndex: 3];
  [[second target] performSelector: [second action] withObject: second];
  PASS_EQUAL([program->calls componentsJoinedByString: @", "], @"clicked 21",
             "the second of two equal titles is the one chosen");
  [[bar menuRepresentation] detachSubmenu];
  END_SET("items of the same title");

  START_SET("a program that does not answer");
  program->hangs = YES;
  [program->calls removeAllObjects];
  NSString *before = TitlesOf(history);
  Open(bar, 0);
  PASS_EQUAL(TitlesOf(history), before, "the submenu shows what it had");
  PASS([program->calls count] == 0, "it is not asked anything more");
  PASS(program.replyTimeout == 5000, "other calls wait as long as ever");
  [[bar menuRepresentation] detachSubmenu];
  END_SET("a program that does not answer");

  START_SET("separators around items a program does not show");
  /* The Edit menu of Kate begins with four separators in a row. */
  PASS_EQUAL(TitlesShownFor(@"-|-|-|-|Undo"), @"Undo",
             "separators in a row at the beginning are not shown");
  PASS_EQUAL(TitlesShownFor(@"Undo|-|-|Cut|-"), @"Undo|-|Cut",
             "several between two items are one, the last is dropped");
  END_SET("separators around items a program does not show");

  [bar close];
  [bar release];
  [pool release];
  return 0;
}
