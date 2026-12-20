/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Status items of other programs: the program's client and Menu's host
   as two connections in this process, each with a bar of its own (the
   client's is "the program's", the host's is "Menu's").  Covers the
   server's name, what an item sends (title, image, tool tip, length,
   enabled, autosave name), the name it gets in Menu, a click and a double
   click, a menu with a submenu and a chosen entry reaching the program,
   the menu delegate told of opening and closing and the new entries shown
   after the close, visibility both ways (Menu's saved choice wins at
   first), behavior, removal, the program leaving, and Menu restarting.
   Needs DISPLAY (a private X server). */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "SBRemote.h"
#import "SBStatusItemPrivate.h"

@interface Program : NSObject
{
@public
    NSUInteger clicks;
    NSUInteger doubleClicks;
    NSUInteger chosen;
    NSUInteger deepChosen;
    NSUInteger opened;
    NSUInteger closed;
    NSMenu *menu;
}
@end

@implementation Program
- (void)clicked:(id)sender
{
    clicks++;
}
- (void)doubleClicked:(id)sender
{
    doubleClicks++;
}
- (void)choose:(id)sender
{
    chosen++;
}
- (void)chooseDeep:(id)sender
{
    deepChosen++;
}
- (void)menuWillOpen:(NSMenu *)m
{
    opened++;
    [m addItemWithTitle:@"Added On Open" action:@selector(choose:) keyEquivalent:@""];
}
- (void)menuDidClose:(NSMenu *)m
{
    closed++;
}
@end

/* Runs the loop until condition holds, at most 5 s. */
static BOOL Until(BOOL (^condition)(void))
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:5.0];
    while (!condition()) {
        if ([end timeIntervalSinceNow] < 0) {
            return NO;
        }
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                 beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
    return YES;
}

static NSStatusItem *First(NSStatusBar *bar)
{
    return [SBStatusBarItems(bar) firstObject];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    if (getenv("DISPLAY") == NULL || *getenv("DISPLAY") == '\0') {
        printf("SKIP: t_StatusRemote needs DISPLAY set to a private X server\n");
        [pool release];
        return 0;
    }
    [NSApplication sharedApplication];
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults removePersistentDomainForName:[[NSProcessInfo processInfo] processName]];
    [defaults setBool:NO forKey:@"StatusItem Visible org.example.prog beta"];

    START_SET("the server's name")
    NSString *name = SBRemoteServerName();
    PASS([name rangeOfString:NSUserName()].location != NSNotFound, "names the user");
    setenv("DISPLAY", ":77.0", 1);
    PASS([SBRemoteServerName() hasSuffix:@"_77_0"] && ![SBRemoteServerName() isEqual:name],
         "and the display, which differs between sessions");
    END_SET("the server's name")

    NSString *serverName = [NSString stringWithFormat:@"io.github.gershwin-desktop.StatusItemsTest.%d",
                                                      (int)getpid()];
    SBStatusBar *programBar = [[[SBStatusBar alloc] init] autorelease];
    SBStatusBar *menuBar = [[[SBStatusBar alloc] init] autorelease];
    SBRemoteHost *host = [[[SBRemoteHost alloc] initWithName:serverName] autorelease];
    host.announces = NO;
    host.bar = menuBar;
    SBRemoteClient *client = [[[SBRemoteClient alloc] initWithServerName:serverName
                                                        bundleIdentifier:@"org.example.prog"] autorelease];
    client.bar = programBar;
    Program *program = [[Program new] autorelease];
    NSStatusItem *alpha = nil, *mirror = nil, *beta = nil, *betaMirror = nil;

    START_SET("an item reaches Menu")
    [client start];
    [client flush];
    PASS(!client.connected, "no server, no connection, and no error");
    PASS([host start], "the host registers its name");
    PASS(SBRemoteHostIsServing(), "and says it serves, so Menu sends nothing itself");
    alpha = [programBar statusItemWithLength:40.0];
    [alpha setAutosaveName:@"alpha"];
    [alpha setTitle:@"Alpha"];
    [alpha setToolTip:@"The tip"];
    NSImage *image = [[[NSImage alloc] initWithSize:NSMakeSize(16, 16)] autorelease];
    [image lockFocus];
    [[NSColor redColor] set];
    NSRectFill(NSMakeRect(0, 0, 16, 16));
    [image unlockFocus];
    [alpha setImage:image];
    [alpha setTarget:program];
    [alpha setAction:@selector(clicked:)];
    [alpha setDoubleAction:@selector(doubleClicked:)];
    PASS(Until(^BOOL { return [SBStatusBarItems(menuBar) count] == 1; }), "it shows on Menu's bar");
    PASS(client.connected && [host clientCount] == 1, "one program is connected");
    mirror = First(menuBar);
    PASS(Until(^BOOL { return [[mirror title] isEqual:@"Alpha"] && [mirror image] != nil; }),
         "with its title and image");
    PASS([[mirror toolTip] isEqual:@"The tip"], "its tool tip");
    PASS([mirror length] == 40.0, "its length");
    PASS([SBStatusItemSavedName(mirror) isEqual:@"org.example.prog alpha"],
         "named after the program's bundle identifier and the item's autosave name");
    [alpha setTitle:@"Beta"];
    [alpha setEnabled:NO];
    PASS(Until(^BOOL { return [[mirror title] isEqual:@"Beta"] && ![mirror isEnabled]; }),
         "a change of the item follows");
    [alpha setEnabled:YES];
    END_SET("an item reaches Menu")

    START_SET("clicks")
    PASS(Until(^BOOL { return [mirror isEnabled]; }), "the item is enabled again");
    PASS(SBStatusItemSendAction(mirror, 1), "a click on Menu's item sends its action");
    PASS(Until(^BOOL { return program->clicks == 1; }), "which runs in the program");
    SBStatusItemSendAction(mirror, 2);
    PASS(Until(^BOOL { return program->doubleClicks == 1; }), "a double click runs the double action");
    PASS(program->clicks == 1, "and not the action");
    END_SET("clicks")

    START_SET("a menu")
    NSMenu *menu = [[[NSMenu alloc] initWithTitle:@""] autorelease];
    [menu setAutoenablesItems:NO];
    [menu addItemWithTitle:@"One" action:@selector(choose:) keyEquivalent:@""];
    [menu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *more = (NSMenuItem *)[menu addItemWithTitle:@"More" action:NULL keyEquivalent:@""];
    NSMenu *sub = [[[NSMenu alloc] initWithTitle:@"More"] autorelease];
    [sub setAutoenablesItems:NO];
    NSMenuItem *deep = (NSMenuItem *)[sub addItemWithTitle:@"Deep" action:@selector(chooseDeep:) keyEquivalent:@""];
    [deep setState:NSOnState];
    [menu setSubmenu:sub forItem:more];
    NSMenuItem *off = (NSMenuItem *)[menu addItemWithTitle:@"Off" action:@selector(choose:) keyEquivalent:@""];
    [off setEnabled:NO];
    for (NSMenuItem *entry in [menu itemArray]) {
        [entry setTarget:program];
        [entry setEnabled:entry != off];
    }
    [deep setEnabled:YES];
    [deep setTarget:program];
    [alpha setMenu:menu];
    PASS(Until(^BOOL { return [mirror menu] != nil; }), "the item gets a menu");
    NSMenu *shown = [mirror menu];
    PASS([shown numberOfItems] == 4 && [[shown itemAtIndex:0] title] != nil
         && [[[shown itemAtIndex:0] title] isEqual:@"One"], "with the program's entries");
    PASS([[shown itemAtIndex:1] isSeparatorItem], "a separator stays one");
    PASS([[[[shown itemAtIndex:2] submenu] itemAtIndex:0] state] == NSOnState,
         "a submenu and the state of its entries");
    PASS(![[shown itemAtIndex:3] isEnabled], "a disabled entry stays disabled");
    [shown performActionForItemAtIndex:0];
    PASS(Until(^BOOL { return program->chosen == 1; }), "a chosen entry runs in the program");
    [[[shown itemAtIndex:2] submenu] performActionForItemAtIndex:0];
    PASS(Until(^BOOL { return program->deepChosen == 1; }), "also one of a submenu");
    [alpha setMenu:nil];
    PASS(Until(^BOOL { return [mirror menu] == nil; }), "no menu in the program, none in Menu");
    END_SET("a menu")

    START_SET("a menu filled when it opens")
    NSMenu *lazy = [[[NSMenu alloc] initWithTitle:@""] autorelease];
    [lazy setAutoenablesItems:NO];
    [lazy addItemWithTitle:@"First" action:@selector(choose:) keyEquivalent:@""];
    [lazy setDelegate:program];
    [alpha setMenu:lazy];
    PASS(Until(^BOOL { return [mirror menu] != nil; }), "the item has its menu");
    NSMenu *lazyShown = [mirror menu];
    [[lazyShown delegate] menuWillOpen:lazyShown];
    PASS(Until(^BOOL { return program->opened == 1; }), "the program's delegate hears of the opening");
    [[lazyShown delegate] menuDidClose:lazyShown];
    PASS(Until(^BOOL { return program->closed == 1; }), "and of the closing");
    PASS(Until(^BOOL { return [[mirror menu] numberOfItems] == 2; }),
         "the entry it added shows when the menu opens next");
    [alpha setMenu:nil];
    END_SET("a menu filled when it opens")

    START_SET("visibility and behavior")
    beta = [programBar statusItemWithLength:NSVariableStatusItemLength];
    [beta setAutosaveName:@"beta"];
    [beta setTitle:@"B"];
    [beta setBehavior:NSStatusItemBehaviorRemovalAllowed | NSStatusItemBehaviorTerminationOnRemoval];
    PASS(Until(^BOOL { return [SBStatusBarItems(menuBar) count] == 2; }), "a second item comes");
    betaMirror = [SBStatusBarItems(menuBar) objectAtIndex:1];
    PASS(Until(^BOOL { return ![betaMirror isVisible]; }), "Menu's saved choice (hidden) wins at first");
    PASS(Until(^BOOL { return ![beta isVisible]; }), "and the program is told");
    PASS([betaMirror behavior] == NSStatusItemBehaviorRemovalAllowed,
         "Menu may let the person remove it, but never quits for the program");
    [betaMirror setVisible:YES];
    PASS(Until(^BOOL { return [beta isVisible]; }), "the person bringing it back reaches the program");
    [alpha setVisible:NO];
    PASS(Until(^BOOL { return ![mirror isVisible]; }), "the program hiding its item hides it in Menu");
    [alpha setVisible:YES];
    PASS(Until(^BOOL { return [mirror isVisible]; }), "and showing it again shows it");
    END_SET("visibility and behavior")

    START_SET("removal")
    [programBar removeStatusItem:beta];
    PASS(Until(^BOOL { return [SBStatusBarItems(menuBar) count] == 1; }), "a removed item leaves Menu's bar");
    [programBar removeStatusItem:alpha];
    PASS(Until(^BOOL { return [SBStatusBarItems(menuBar) count] == 0; }), "and the last one too");
    END_SET("removal")

    /* The program that dies and Menu that restarts need two processes (in
       one, the connection's root is the object itself): check-status-client.sh
       in rewrite/Menu/Tests/Clients runs them. */
    START_SET("Menu stopping")
    alpha = [programBar statusItemWithLength:NSVariableStatusItemLength];
    [alpha setAutosaveName:@"alpha"];
    PASS(Until(^BOOL { return [SBStatusBarItems(menuBar) count] == 1; }), "an item is on Menu's bar");
    [host stop];
    PASS(!SBRemoteHostIsServing() && [SBStatusBarItems(menuBar) count] == 0 && [host clientCount] == 0,
         "a host that stops leaves no item behind");
    SBRemoteHost *again = [[[SBRemoteHost alloc] initWithName:serverName] autorelease];
    again.announces = NO;
    again.bar = menuBar;
    PASS([again start], "the next Menu registers the name");
    [client stop];
    [client flush];
    PASS(Until(^BOOL { return [SBStatusBarItems(menuBar) count] == 1; }),
         "and gets the program's items when it connects again");
    [again stop];
    END_SET("Menu stopping")

    [defaults removePersistentDomainForName:[[NSProcessInfo processInfo] processName]];
    [pool release];
    return 0;
}
