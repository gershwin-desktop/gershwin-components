/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The bar's dropdowns (S4): the bar's NSMenu has its titles at once and
   each dropdown builds its items from the model only when it is about to
   open, once; states patched before it opened wait for it, states patched
   while it is open change its items in place; the panels are one-shot
   (Q097).  Starts a private Xvfb (the toolkit needs a display for its
   menus). */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MBMenuNode.h"
#import "MBBarMenuView.h"
#import "MBTestXvfb.h"

static MBMenuNode *Leaf(NSString *title, NSString *key, BOOL enabled, MBMenuState state)
{
    return [[[MBMenuNode alloc] initWithTitle:title role:MBMenuRoleItem keyEquivalent:key
                                    modifiers:NSCommandKeyMask enabled:enabled state:state
                                     children:nil token:title] autorelease];
}

static MBMenuNode *Menu(NSString *title, NSArray *children)
{
    return [MBMenuNode submenuWithTitle:title role:MBMenuRoleSubmenu children:children
                                  token:nil];
}

static NSArray *BarNodes(void)
{
    MBMenuNode *recent = Menu(@"Open Recent", @[ Leaf(@"notes.txt", nil, YES, MBMenuStateOff) ]);
    MBMenuNode *file = Menu(@"File", @[ Leaf(@"New", @"n", YES, MBMenuStateOff),
                                        [MBMenuNode separator],
                                        Leaf(@"Revert", nil, NO, MBMenuStateOff),
                                        recent ]);
    MBMenuNode *edit = Menu(@"Edit", @[ Leaf(@"Copy", @"c", NO, MBMenuStateOff) ]);
    return @[ file, edit ];
}

/* The nodes with one leaf's states changed, the shape kept. */
static NSArray *Patched(NSArray *bar, NSUInteger top, NSUInteger index, BOOL enabled,
                        MBMenuState state)
{
    NSMutableArray *nodes = [[bar mutableCopy] autorelease];
    MBMenuNode *menu = nodes[top];
    NSMutableArray *children = [[menu.children mutableCopy] autorelease];
    children[index] = [children[index] nodeWithEnabled:enabled state:state];
    nodes[top] = [menu nodeWithChildren:children];
    return nodes;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    pid_t xvfb = MBTestXvfbStart();
    if (xvfb == 0) {
        printf("SKIP: no Xvfb for the dropdowns\n");
        [pool release];
        return 0;
    }
    [NSApplication sharedApplication];
    NSObject *target = [[[NSObject alloc] init] autorelease];

    START_SET("titles at once, dropdowns on demand")
        NSArray *nodes = BarNodes();
        NSMenu *bar = MBBarMenuFromNodes(@"gs-client", nodes, target, @selector(description));
        PASS([bar numberOfItems] == 2, "the bar has its two titles at once");
        PASS_EQUAL([[bar itemAtIndex:0] title], @"File", "File first");
        NSMenu *file = [[bar itemAtIndex:0] submenu];
        PASS(file != nil && [file numberOfItems] == 0,
             "a dropdown has no items before it opens (Q097)");
        PASS_EQUAL([file title], @"File", "but its title");
        PASS(![file autoenablesItems], "the model says what is enabled");

        [file update];
        PASS([file numberOfItems] == 4, "its items are made when it is about to open");
        NSMenuItem *newItem = [file itemAtIndex:0];
        PASS_EQUAL([newItem keyEquivalent], @"n", "with their key equivalents");
        PASS([newItem target] == target && [newItem action] == @selector(description),
             "sending the action to the target");
        PASS([[newItem representedObject] isEqual:[nodes[0] children][0]],
             "and carrying their nodes");
        PASS([[file itemAtIndex:1] isSeparatorItem], "separator");
        PASS(![[file itemAtIndex:2] isEnabled], "disabled as the model says");
        NSMenu *recent = [[file itemAtIndex:3] submenu];
        PASS(recent != nil && [recent numberOfItems] == 0, "a submenu of it waits as well");
        [recent update];
        PASS([recent numberOfItems] == 1, "and is made when it opens");

        [file update];
        PASS([file numberOfItems] == 4 && [file itemAtIndex:0] == newItem,
             "opened again, it keeps its items: filled once");
        NSMenu *edit = [[bar itemAtIndex:1] submenu];
        PASS([edit numberOfItems] == 0, "a dropdown never opened stays empty");
    END_SET("titles at once, dropdowns on demand")

    START_SET("states patched")
        NSArray *nodes = BarNodes();
        NSMenu *bar = MBBarMenuFromNodes(@"gs-client", nodes, target, @selector(description));
        NSMenu *file = [[bar itemAtIndex:0] submenu];
        NSMenu *edit = [[bar itemAtIndex:1] submenu];
        [file update];
        NSMenuItem *revert = [file itemAtIndex:2];

        NSArray *patched = Patched(nodes, 0, 2, YES, MBMenuStateOn);
        patched = Patched(patched, 1, 0, YES, MBMenuStateMixed);
        MBPatchMenuStates(bar, patched);
        PASS([file itemAtIndex:2] == revert, "an open dropdown keeps its items (Q127)");
        PASS([revert isEnabled] && [revert state] == NSOnState, "with the new states");
        PASS([[revert representedObject] isEqual:[patched[0] children][2]],
             "and the new values to activate");
        PASS([edit numberOfItems] == 0, "a dropdown not built yet stays empty");
        [edit update];
        NSMenuItem *copy = [edit itemAtIndex:0];
        PASS([copy isEnabled] && [copy state] == NSMixedState,
             "and is built with the states patched before it opened");
    END_SET("states patched")

    START_SET("the menu for the inspector")
        NSMenu *menu = MBMenuFromNodes(@"gs-client", BarNodes(), nil, NULL);
        NSMenu *file = [[menu itemAtIndex:0] submenu];
        PASS([file numberOfItems] == 4 && [[[file itemAtIndex:3] submenu] numberOfItems] == 1,
             "the copy the inspector walks has every item at once");
    END_SET("the menu for the inspector")

    START_SET("opened from the bar")
        NSMenu *bar = MBBarMenuFromNodes(@"gs-client", BarNodes(), target, @selector(description));
        NSMenuView *view = [bar menuRepresentation];
        NSMenu *file = [[bar itemAtIndex:0] submenu];
        [view attachSubmenuForItemAtIndex:0];
        PASS([file numberOfItems] == 4, "attaching the dropdown fills it before it shows");
        NSWindow *panel = [file window];
        PASS(panel != nil && [panel isVisible], "its panel is on screen");
        PASS([panel isOneShot], "and one-shot, so a closed menu keeps no window (Q097)");
        [view detachSubmenu];
        PASS(![panel isVisible], "detached, the panel is gone");
    END_SET("opened from the bar")

    START_SET("filled anew at each opening")
        NSMutableArray *told = [NSMutableArray array];
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        for (NSString *name in @[ MBDropdownWillOpenNotification,
                                  MBDropdownDidCloseNotification ]) {
            [nc addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
                [told addObject:[NSString stringWithFormat:@"%@ %@",
                                 [name isEqual:MBDropdownWillOpenNotification] ? @"opens" : @"closed",
                                 [(MBMenuNode *)[note object] title]]];
            }];
        }
        NSArray *nodes = BarNodes();
        __block NSArray *now = [nodes[0] children];
        __block int reads = 0;
        MBBarSetChildrenReader(^NSArray *(MBMenuNode *node) {
            if (![node.title isEqualToString:@"File"]) {
                return nil;
            }
            reads++;
            return now;
        });
        NSMenu *bar = MBBarMenuFromNodes(@"gs-client", nodes, target, @selector(description));
        MBBarMenuView *view = [[[MBBarMenuView alloc] initWithFrame:NSZeroRect] autorelease];
        [view setHorizontal:YES];
        [bar setMenuRepresentation:view];
        NSMenu *file = [[bar itemAtIndex:0] submenu];
        [view attachSubmenuForItemAtIndex:0];
        NSMenuItem *kept = [file itemAtIndex:0];
        PASS([file numberOfItems] == 4 && reads == 1, "read once for one opening");
        [[file menuRepresentation] attachSubmenuForItemAtIndex:3];
        PASS([[[file itemAtIndex:3] submenu] numberOfItems] == 1, "a submenu opens in it");
        /* The bar ends tracking by closing the dropdown itself, which then
           still names the submenu that was open. */
        [file close];
        PASS_EQUAL([told componentsJoinedByString:@", "],
                   @"opens File, opens Open Recent, closed Open Recent, closed File",
                   "each opening and closing is told once");
        PASS(reads == 1, "a menu that closes is not read");

        [view attachSubmenuForItemAtIndex:0];
        PASS([file itemAtIndex:0] == kept, "nothing changed: the items stay");
        [file close];

        now = [now arrayByAddingObject:Leaf(@"Close", @"w", YES, MBMenuStateOff)];
        [view attachSubmenuForItemAtIndex:0];
        PASS([file numberOfItems] == 5, "one more item is there as the menu opens");
        PASS([file attachedMenu] == nil, "the submenu gone with its item is forgotten");
        [file close];

        now = [Patched(nodes, 0, 2, YES, MBMenuStateOn)[0] children];
        [view attachSubmenuForItemAtIndex:0];
        PASS([[file itemAtIndex:2] isEnabled] && [[file itemAtIndex:2] state] == NSOnState,
             "and so are other states");
        MBPatchMenuStates(bar, nodes);
        PASS(![[file itemAtIndex:2] isEnabled], "which still follow the program while it is open");
        [file close];
        MBBarSetChildrenReader(nil);
    END_SET("filled anew at each opening")

    MBTestXvfbStop(xvfb);
    [pool release];
    return 0;
}
