/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Each program numbers its D-Bus menu items on its own, so two programs
   can have a submenu with the same id.  Opening one program's submenu must
   not keep the other's from being asked with AboutToShow.  Headless: the
   connection, the parser and the Quit controller are stand-ins. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "DBusSubmenuManager.h"

/* Records which programs were asked with AboutToShow and answers that the
   submenu changed, so the delegate refreshes it. */
@interface GNUDBusConnection : NSObject
{
@public
  NSMutableArray *asked;
}
- (id) callMethod: (NSString *)method
        onService: (NSString *)service
       objectPath: (NSString *)path
        interface: (NSString *)interface
        arguments: (NSArray *)arguments;
@end

@implementation GNUDBusConnection
- (id) init
{
  if ((self = [super init]) != nil)
    {
      asked = [NSMutableArray new];
    }
  return self;
}
- (void) dealloc
{
  [asked release];
  [super dealloc];
}
- (id) callMethod: (NSString *)method
        onService: (NSString *)service
       objectPath: (NSString *)path
        interface: (NSString *)interface
        arguments: (NSArray *)arguments
{
  if ([method isEqualToString: @"AboutToShow"])
    {
      [asked addObject: service];
      return [NSNumber numberWithBool: YES];
    }
  /* GetLayout: an empty submenu. */
  NSArray *layout = [NSArray arrayWithObjects: [arguments objectAtIndex: 0],
                              [NSDictionary dictionary], [NSArray array], nil];
  return [NSArray arrayWithObjects: [NSNumber numberWithInt: 1], layout, nil];
}
@end

/* What the delegate asks of the submenu; a real NSMenu would need an
   application and a display for its window. */
@interface FakeSubmenu : NSObject
{
  NSMutableArray *items;
}
- (NSArray *) itemArray;
- (NSString *) title;
- (void) removeAllItems;
- (void) addItem: (id)item;
@end

@implementation FakeSubmenu
- (id) init
{
  if ((self = [super init]) != nil)
    {
      items = [NSMutableArray new];
    }
  return self;
}
- (void) dealloc
{
  [items release];
  [super dealloc];
}
- (NSArray *) itemArray
{
  return items;
}
- (NSString *) title
{
  return @"Edit";
}
- (void) removeAllItems
{
  [items removeAllObjects];
}
- (void) addItem: (id)item
{
  [items addObject: item];
}
@end

@interface DBusMenuParser : NSObject
@end
@implementation DBusMenuParser
@end

@interface MenuQuitController : NSObject
@end
@implementation MenuQuitController
+ (id) sharedController
{
  return nil;
}
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  GNUDBusConnection *connection = [[GNUDBusConnection new] autorelease];
  NSNumber *itemId = [NSNumber numberWithInt: 5];
  DBusSubmenuDelegate *first = [[[DBusSubmenuDelegate alloc]
    initWithServiceName: @":1.10" objectPath: @"/MenuBar/1"
         dbusConnection: connection itemId: itemId] autorelease];
  DBusSubmenuDelegate *second = [[[DBusSubmenuDelegate alloc]
    initWithServiceName: @":1.20" objectPath: @"/MenuBar/1"
         dbusConnection: connection itemId: itemId] autorelease];
  NSMenu *firstMenu = (NSMenu *)[[FakeSubmenu new] autorelease];
  NSMenu *secondMenu = (NSMenu *)[[FakeSubmenu new] autorelease];

  /* Menu always sets submenus up through the manager first, which makes
     its table of refreshed submenus. */
  [DBusSubmenuManager cleanup];

  START_SET("AboutToShow per program")
  [first menuWillOpen: firstMenu];
  [second menuWillOpen: secondMenu];
  PASS([connection->asked containsObject: @":1.10"],
       "the first program's submenu is asked with AboutToShow");
  PASS([connection->asked containsObject: @":1.20"],
       "a second program's submenu with the same id is asked too");
  END_SET("AboutToShow per program")

  [DBusSubmenuManager cleanup];
  [pool release];
  return 0;
}
