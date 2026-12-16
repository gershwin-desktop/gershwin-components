/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBBarMenuView.h"
#import "MBMenuNode.h"
#import "MenuBarGeometry.h"

@implementation MBBarMenuView
{
    /* NSMenuView does not retain its menu, which its menu normally owns;
       here the view owns it (Q069). */
    NSMenu *_ownedMenu;
}

- (void)setMenu:(NSMenu *)menu
{
    if (menu != nil) {
        _ownedMenu = menu;
    }
    [super setMenu:menu];
    if (menu == nil) {
        _ownedMenu = nil;
    }
}

/* Tracking looks the pointer up here, and the screen's top pixel row lies
   just above the view (Q070). */
- (NSInteger)indexOfItemAtPoint:(NSPoint)point
{
    return [super indexOfItemAtPoint:MenuBarPointOffTopEdge(point, NSMaxY([self bounds]))];
}

- (NSView *)hitTest:(NSPoint)point
{
    return [super hitTest:MenuBarPointOffTopEdge(point, NSMaxY([self frame]))];
}

- (void)drawRect:(NSRect)dirtyRect
{
    [[NSColor clearColor] set];
    NSRectFill(dirtyRect);
    [super drawRect:dirtyRect];
}

- (BOOL)isOpaque
{
    return NO;
}

/* The release ends here: passed on, NSView would hand it up the responder
   chain to the bar view and back. */
- (void)mouseUp:(NSEvent *)event
{
    (void)event;
}

@end

static NSMenuItem *ItemFromNode(MBMenuNode *node, id target, SEL action)
{
    if ([node isSeparator]) {
        return (NSMenuItem *)[NSMenuItem separatorItem];
    }
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:node.title action:NULL
                                           keyEquivalent:node.keyEquivalent];
    [item setKeyEquivalentModifierMask:node.modifiers];
    [item setEnabled:node.enabled];
    [item setState:MBMenuStateToAppKit(node.state)];
    [item setRepresentedObject:node];
    if (node.token != nil) {
        [item setTarget:target];
        [item setAction:action];
    }
    for (NSString *key in node.images) {
        NSImage *image = [[NSImage alloc] initWithData:node.images[key]];
        if (image == nil) {
            continue;
        }
        /* The standard check and dash stay the theme's (Q129). */
        if ([key isEqualToString:@"image"]) {
            [item setImage:image];
        } else if ([key isEqualToString:@"onStateImage"]) {
            [item setOnStateImage:image];
        } else if ([key isEqualToString:@"mixedStateImage"]) {
            [item setMixedStateImage:image];
        } else if ([key isEqualToString:@"offStateImage"]) {
            [item setOffStateImage:image];
        }
    }
    if (node.children != nil) {
        NSString *title = node.role == MBMenuRoleSystemMenu ? @"System"
                          : node.submenuTitle ?: node.title;
        /* Attached after the item has its action: GNUstep's setSubmenu:
           keeps a custom action only when it is set first (Q125). */
        [item setSubmenu:MBMenuFromNodes(title, node.children, target, action)];
    }
    return item;
}

NSMenu *MBMenuFromNodes(NSString *title, NSArray *nodes, id target, SEL action)
{
    NSMenu *menu = [[NSMenu alloc] initWithTitle:title ?: @""];
    /* The model says what is enabled; nothing asks the targets. */
    [menu setAutoenablesItems:NO];
    for (MBMenuNode *node in nodes) {
        [menu addItem:ItemFromNode(node, target, action)];
    }
    return menu;
}

void MBPatchMenuStates(NSMenu *menu, NSArray *nodes)
{
    NSArray *items = [menu itemArray];
    for (NSUInteger i = 0; i < [items count] && i < [nodes count]; i++) {
        NSMenuItem *item = items[i];
        MBMenuNode *node = nodes[i];
        if ([node isSeparator]) {
            continue;
        }
        [item setEnabled:node.enabled];
        [item setState:MBMenuStateToAppKit(node.state)];
        [item setRepresentedObject:node];
        if ([item hasSubmenu]) {
            MBPatchMenuStates([item submenu], node.children);
        }
    }
}
