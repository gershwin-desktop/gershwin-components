/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The menu model: a program's menu data of the native protocol to nodes
   (every key of GNUStepMenuIPC.h's menu data, malformed input left out, the
   activation token), the diff of two values, states by place and by
   title, and nodes back to the NSMenu the bar shows, states patched in
   place.  The NSMenu part starts a private Xvfb (the toolkit needs a
   display for its menus). */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MBMenuNode.h"
#import "MBNativeSource.h"
#import "MBBarMenuView.h"
#import "MBTestXvfb.h"

static const unsigned char MBTinyPNG[] = {
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44,
    0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1f,
    0x15, 0xc4, 0x89, 0x00, 0x00, 0x00, 0x0d, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63, 0xf8,
    0xcf, 0xc0, 0xf0, 0x1f, 0x00, 0x05, 0x00, 0x01, 0xff, 0x89, 0x99, 0x3d, 0x1d, 0x00, 0x00,
    0x00, 0x00, 0x49, 0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82
};

/* What gs-client sends, with every key the importer reads. */
static NSDictionary *ClientData(void)
{
    NSData *png = [NSData dataWithBytes:MBTinyPNG length:sizeof(MBTinyPNG)];
    return @{
        @"title": @"gs-client",
        @"authoritative": @NO,
        @"items": @[
            @{@"title": @"About", @"enabled": @YES},
            @{@"title": @"File", @"submenu": @{@"title": @"File menu", @"items": @[
                @{@"title": @"New", @"keyEquivalent": @"n",
                  @"keyEquivalentModifierMask": @(NSCommandKeyMask), @"enabled": @YES,
                  @"state": @1},
                @{@"isSeparator": @YES},
                @{@"title": @"Revert", @"enabled": @NO, @"state": @(-1)},
                @{@"title": @"Print", @"image": png, @"onStateImage": png,
                  @"shortcutViaMenu": @YES, @"keyEquivalent": @"p",
                  @"keyEquivalentModifierMask": @(NSCommandKeyMask)}
            ]}},
            @"not an item",
            @{@"title": @42, @"keyEquivalent": @7, @"enabled": @"yes",
              @"submenu": @"not a menu"},
            @{@"title": @"Quit gs-client", @"keyEquivalent": @"q",
              @"keyEquivalentModifierMask": @(NSCommandKeyMask)}
        ]
    };
}

static MBMenuNode *Leaf(NSString *title, BOOL enabled, MBMenuState state)
{
    return [[[MBMenuNode alloc] initWithTitle:title role:MBMenuRoleItem keyEquivalent:nil
                                    modifiers:0 enabled:enabled state:state children:nil
                                        token:title] autorelease];
}

static MBMenuNode *Menu(NSString *title, NSArray *children)
{
    return [MBMenuNode submenuWithTitle:title role:MBMenuRoleSubmenu children:children token:nil];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    START_SET("menu data to model")
        MBMenuNode *root = MBNativeMenuFromData(ClientData(), 0x1200007);
        PASS_EQUAL(root.title, @"gs-client", "the root carries the program's title");
        PASS([root.children count] == 4, "four items: the malformed one is left out (Q426)");
        MBMenuNode *about = [root.children objectAtIndex:0];
        PASS(about.children == nil && about.enabled, "About is an enabled leaf");
        PASS_EQUAL(about.token, (@{@"native": @YES, @"window": @0x1200007, @"path": @[ @0 ]}),
                   "its token names the window and its place");
        MBMenuNode *file = [root.children objectAtIndex:1];
        PASS(file.token == nil && [file.children count] == 4, "File is a submenu of four items");
        PASS_EQUAL(file.submenuTitle, @"File menu", "with the submenu's own title");
        MBMenuNode *newItem = [file.children objectAtIndex:0];
        PASS_EQUAL(newItem.keyEquivalent, @"n", "key equivalent");
        PASS(newItem.modifiers == NSCommandKeyMask, "modifier mask");
        PASS(newItem.state == MBMenuStateOn, "state 1 is on");
        PASS_EQUAL([newItem.token objectForKey:@"path"], (@[ @1, @0 ]), "a nested path");
        PASS([[file.children objectAtIndex:1] isSeparator], "isSeparator");
        MBMenuNode *revert = [file.children objectAtIndex:2];
        PASS(!revert.enabled && revert.state == MBMenuStateMixed, "disabled, state -1 is mixed");
        MBMenuNode *print = [file.children objectAtIndex:3];
        PASS([print.images objectForKey:@"image"] != nil
             && [print.images objectForKey:@"onStateImage"] != nil
             && [print.images count] == 2, "images kept as PNG data (Q129)");
        PASS(print.shortcutViaMenu, "shortcutViaMenu (Q198)");
        PASS(print.enabled, "an item without enabled is enabled");
        MBMenuNode *odd = [root.children objectAtIndex:2];
        PASS([odd.title isEqualToString:@""] && [odd.keyEquivalent isEqualToString:@""]
             && odd.children == nil && odd.enabled,
             "values of the wrong type are ignored, never trusted");
        PASS_EQUAL([odd.token objectForKey:@"path"], (@[ @3 ]),
                   "the path counts the program's items, the skipped one too");
        PASS(MBNativeMenuFromData((id)@"no", 1) == nil, "data that is no dictionary gives nothing");
        PASS([MBNativeMenuFromData(@{}, 1).children count] == 0, "an empty menu gives an empty root");

        NSDictionary *deep = @{@"title": @"x", @"items": @[]};
        for (int i = 0; i < 100; i++) {
            deep = @{@"title": @"x", @"items": @[ @{@"title": @"in", @"submenu": deep} ]};
        }
        PASS(MBNativeMenuFromData(deep, 1) != nil, "a menu nested too deep is cut, not followed");
        PASS(MBNativePIDOfClient(@"io.github.gershwin-desktop.MenuClient.1234") == 1234,
             "the pid of a client name");
        PASS(MBNativePIDOfClient(@"nothing") == 0, "none in another name");
    END_SET("menu data to model")

    START_SET("menu diff")
        NSArray *a = @[ Menu(@"File", @[ Leaf(@"New", YES, MBMenuStateOff) ]) ];
        NSArray *same = @[ Menu(@"File", @[ Leaf(@"New", YES, MBMenuStateOff) ]) ];
        NSArray *states = @[ Menu(@"File", @[ Leaf(@"New", NO, MBMenuStateOn) ]) ];
        NSArray *renamed = @[ Menu(@"File", @[ Leaf(@"Old", YES, MBMenuStateOff) ]) ];
        NSArray *longer = @[ Menu(@"File", @[ Leaf(@"New", YES, MBMenuStateOff),
                                              Leaf(@"Open", YES, MBMenuStateOff) ]) ];
        PASS(MBMenuDiff(a, same) == MBMenuChangeNone, "an equal value is no change (Q005)");
        PASS(MBMenuDiff(a, states) == MBMenuChangeStates, "enabled and state only");
        PASS(MBMenuDiff(a, renamed) == MBMenuChangeStructure, "a changed submenu item is a change (Q014)");
        PASS(MBMenuDiff(a, longer) == MBMenuChangeStructure, "an added item is a change");
        PASS(MBMenuDiff(a, @[]) == MBMenuChangeStructure, "so is a menu gone");
        PASS([[a objectAtIndex:0] isEqual:[same objectAtIndex:0]], "equal values are equal");
        MBMenuNode *node = Leaf(@"Copy", YES, MBMenuStateOff);
        PASS([node copy] == node, "a copy is the value itself");
        [node release];
        PASS([node nodeWithEnabled:YES state:MBMenuStateOff] == node,
             "no change gives the same value");
    END_SET("menu diff")

    START_SET("states by place and by title")
        MBMenuNode *root = Menu(@"p", @[ Menu(@"Edit", @[ Leaf(@"Copy", NO, MBMenuStateOff),
                                                          [MBMenuNode separator],
                                                          Leaf(@"Bold", YES, MBMenuStateOff) ]) ]);
        MBMenuNode *push = Menu(@"p", @[ Menu(@"Edit", @[ Leaf(@"Copy", YES, MBMenuStateOff),
                                                          [MBMenuNode separator],
                                                          Leaf(@"Bold", YES, MBMenuStateOn) ]) ]);
        MBMenuNode *changed = MBMenuNodeWithStatesOf(root, push);
        MBMenuNode *edit = [changed.children objectAtIndex:0];
        PASS([[edit.children objectAtIndex:0] enabled], "Copy enabled by place (Q116)");
        PASS(((MBMenuNode *)[edit.children objectAtIndex:2]).state == MBMenuStateOn, "Bold checked");
        PASS(![[[[root.children objectAtIndex:0] children] objectAtIndex:0] enabled],
             "the value pushed before is unchanged");
        MBMenuNode *other = Menu(@"p", @[ Menu(@"Edit", @[ Leaf(@"Copy", YES, MBMenuStateOff) ]) ]);
        PASS(MBMenuNodeWithStatesOf(root, other) == root, "another shape changes nothing");

        NSArray *triples = @[ @[ @"Bold", @YES, @(-1) ], @[ @"Copy", @YES, @0 ], @"junk",
                              @[ @"Short" ] ];
        MBMenuNode *flat = MBMenuNodeWithFlatStates(root, triples);
        edit = [flat.children objectAtIndex:0];
        PASS([[edit.children objectAtIndex:0] enabled], "Copy enabled by title");
        PASS(((MBMenuNode *)[edit.children objectAtIndex:2]).state == MBMenuStateMixed, "Bold mixed by title");
        PASS(MBMenuNodeWithFlatStates(root, @[]) == root, "no triples change nothing");
    END_SET("states by place and by title")

    pid_t xvfb = MBTestXvfbStart();
    if (xvfb == 0) {
        printf("SKIP: no Xvfb for the NSMenu part\n");
        [pool release];
        return 0;
    }
    [NSApplication sharedApplication];

    START_SET("model back to NSMenu")
        MBMenuNode *root = MBNativeMenuFromData(ClientData(), 9);
        NSObject *target = [[[NSObject alloc] init] autorelease];
        NSMenu *bar = MBMenuFromNodes(root.title, root.children, target, @selector(description));
        PASS_EQUAL([bar title], @"gs-client", "the bar menu has the program's title");
        PASS([bar numberOfItems] == 4, "four items");
        NSMenuItem *about = [bar itemAtIndex:0];
        PASS([about target] == target && [about action] == @selector(description),
             "a leaf sends the action to the target");
        PASS([[about representedObject] isEqual:[root.children objectAtIndex:0]],
             "and carries its node (Q163, Q226)");
        NSMenu *file = [[bar itemAtIndex:1] submenu];
        PASS_EQUAL([file title], @"File menu", "the submenu's own title");
        NSMenuItem *newItem = [file itemAtIndex:0];
        PASS_EQUAL([newItem keyEquivalent], @"n", "key equivalent");
        PASS([newItem keyEquivalentModifierMask] == NSCommandKeyMask, "modifier mask");
        PASS([newItem state] == NSOnState, "on state");
        PASS([[file itemAtIndex:1] isSeparatorItem], "separator");
        PASS(![[file itemAtIndex:2] isEnabled] && [[file itemAtIndex:2] state] == NSMixedState,
             "disabled and mixed");
        NSMenuItem *print = [file itemAtIndex:3];
        PASS([print image] != nil && [print onStateImage] != nil, "the program's images");
        PASS(![bar autoenablesItems] && ![file autoenablesItems],
             "the model says what is enabled, nothing asks the targets");

        NSMutableArray *patched = [NSMutableArray array];
        for (MBMenuNode *node in root.children) {
            [patched addObject:node];
        }
        MBMenuNode *fileNode = [root.children objectAtIndex:1];
        NSMutableArray *fileItems = [[fileNode.children mutableCopy] autorelease];
        [fileItems replaceObjectAtIndex:2 withObject:[[fileItems objectAtIndex:2]
                                                         nodeWithEnabled:YES state:MBMenuStateOff]];
        [patched replaceObjectAtIndex:1 withObject:[fileNode nodeWithChildren:fileItems]];
        NSMenuItem *revert = [file itemAtIndex:2];
        MBPatchMenuStates(bar, patched);
        PASS([file itemAtIndex:2] == revert, "the patch keeps the items");
        PASS([revert isEnabled] && [revert state] == NSOffState, "and gives them the new states");
        PASS([[revert representedObject] isEqual:[fileItems objectAtIndex:2]],
             "and the new values to activate");
    END_SET("model back to NSMenu")

    MBTestXvfbStop(xvfb);
    [pool release];
    return 0;
}
