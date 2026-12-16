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

/* A dropdown built on demand (Q097, ARCHITECTURE.md section 6): it holds
   the values of its items and makes the items only when the toolkit is
   about to show it (menuNeedsUpdate:, sent right before the panel is
   sized and ordered front), so a switch to a program builds only its
   titles.  Never filled while it is tracked: it is filled before it opens
   and the bar never changes a shown structure (Q219). */
@interface MBDropdownMenu : NSMenu
- (instancetype)initWithNode:(MBMenuNode *)node title:(NSString *)title target:(id)target
                      action:(SEL)action;
@property (nonatomic, readonly) BOOL filled;
- (void)patchStates:(NSArray *)nodes;
@end

NSString *const MBDropdownWillOpenNotification = @"MBDropdownWillOpenNotification";

static NSMenuItem *ItemFromNode(MBMenuNode *node, id target, SEL action, BOOL lazy);

static NSMenu *MenuFromNodes(NSString *title, NSArray *nodes, id target, SEL action, BOOL lazy)
{
    NSMenu *menu = [[NSMenu alloc] initWithTitle:title ?: @""];
    /* The model says what is enabled; nothing asks the targets. */
    [menu setAutoenablesItems:NO];
    for (MBMenuNode *node in nodes) {
        [menu addItem:ItemFromNode(node, target, action, lazy)];
    }
    return menu;
}

static NSMenuItem *ItemFromNode(MBMenuNode *node, id target, SEL action, BOOL lazy)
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
        [item setSubmenu:lazy ? [[MBDropdownMenu alloc] initWithNode:node title:title
                                                              target:target action:action]
                              : MenuFromNodes(title, node.children, target, action, NO)];
    }
    return item;
}

@implementation MBDropdownMenu
{
    MBMenuNode *_node;
    NSArray *_nodes;
    __weak id _target;
    SEL _action;
}

- (instancetype)initWithNode:(MBMenuNode *)node title:(NSString *)title target:(id)target
                      action:(SEL)action
{
    self = [super initWithTitle:title];
    if (self) {
        _node = node;
        _nodes = [node.children copy];
        _target = target;
        _action = action;
        [self setAutoenablesItems:NO];
        /* GNUstep declares every delegate method required; only
           menuNeedsUpdate: is used. */
        [self setDelegate:(id<NSMenuDelegate>)self];
    }
    return self;
}

- (void)menuNeedsUpdate:(NSMenu *)menu
{
    [[NSNotificationCenter defaultCenter] postNotificationName:MBDropdownWillOpenNotification
                                                        object:_node];
    if (_filled) {
        return;
    }
    _filled = YES;
    for (MBMenuNode *node in _nodes) {
        [self addItem:ItemFromNode(node, _target, _action, YES)];
    }
}

- (void)patchStates:(NSArray *)nodes
{
    if (_filled) {
        MBPatchMenuStates(self, nodes);
    }
    _nodes = [nodes copy];
}

@end

/* Menu panels are one-shot: a closed menu gives its window back to the
   server instead of keeping one per menu ever opened (Q097). */
@interface NSMenuPanel : NSPanel
@end

@implementation NSMenuPanel (MBOneShot)

- (BOOL)isOneShot
{
    return YES;
}

@end

NSMenu *MBMenuFromNodes(NSString *title, NSArray *nodes, id target, SEL action)
{
    return MenuFromNodes(title, nodes, target, action, NO);
}

NSMenu *MBBarMenuFromNodes(NSString *title, NSArray *nodes, id target, SEL action)
{
    return MenuFromNodes(title, nodes, target, action, YES);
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
        if ([[item submenu] isKindOfClass:[MBDropdownMenu class]]) {
            [(MBDropdownMenu *)[item submenu] patchStates:node.children];
        } else if ([item hasSubmenu]) {
            MBPatchMenuStates([item submenu], node.children);
        }
    }
}
