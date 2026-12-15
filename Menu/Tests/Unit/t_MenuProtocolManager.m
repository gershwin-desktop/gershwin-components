/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The menu bar's widget reaches every menu protocol handler, whichever is
   set up first, and the manager hands it back; headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MenuProtocolManager.h"

@interface FakeHandler : NSObject <MenuProtocolHandler>
@property (nonatomic, assign) id widget;
@end

@implementation FakeHandler
- (BOOL)connectToDBus { return NO; }
- (BOOL)registerService { return NO; }
- (BOOL)hasMenuForWindow:(unsigned long)windowId { (void)windowId; return NO; }
- (NSMenu *)getMenuForWindow:(unsigned long)windowId { (void)windowId; return nil; }
- (void)activateMenuItem:(NSMenuItem *)menuItem forWindow:(unsigned long)windowId
{
    (void)menuItem;
    (void)windowId;
}
- (void)registerWindow:(unsigned long)windowId serviceName:(NSString *)serviceName objectPath:(NSString *)objectPath
{
    (void)windowId;
    (void)serviceName;
    (void)objectPath;
}
- (void)unregisterWindow:(unsigned long)windowId { (void)windowId; }
- (void)scanForExistingMenuServices { }
- (NSString *)getMenuServiceForWindow:(unsigned long)windowId { (void)windowId; return nil; }
- (NSString *)getMenuObjectPathForWindow:(unsigned long)windowId { (void)windowId; return nil; }
- (void)setAppMenuWidget:(AppMenuWidget *)widget { self.widget = widget; }
@end

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    START_SET("MenuProtocolManager widget");
    {
        MenuProtocolManager *manager = [[MenuProtocolManager alloc] init];
        FakeHandler *early = [[FakeHandler alloc] init];
        FakeHandler *late = [[FakeHandler alloc] init];
        /* The manager keeps the widget weakly; any object stands in. */
        NSObject *widget = [[NSObject alloc] init];

        [manager registerProtocolHandler:early forType:MenuProtocolTypeCanonical];
        manager.appMenuWidget = (AppMenuWidget *)widget;
        PASS(manager.appMenuWidget == (AppMenuWidget *)widget,
             "the manager hands back the widget it was given");
        PASS(early.widget == widget, "a handler registered before the widget gets it");
        [manager registerProtocolHandler:late forType:MenuProtocolTypeGTK];
        PASS(late.widget == widget, "a handler registered after the widget gets it");
        [manager release];
        [early release];
        [late release];
        [widget release];
    }
    END_SET("MenuProtocolManager widget");
    [pool release];
    return 0;
}
