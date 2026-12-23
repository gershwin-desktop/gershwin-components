/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBBarMenuView.h"
#import "MBMenuNode.h"
#import "MBMenuIcon.h"
#import "MenuBarGeometry.h"

void MBBarDrawMenuItems(NSMenuView *view, NSRect dirtyRect)
{
    /* Sized first, as the theme's drawing is: the items' places come from
       the sizing, and an item added since has no place before it. */
    if ([view needsSizing]) {
        [view sizeToFit];
    }
    NSMenuItemCell *cell;
    for (NSInteger i = 0; (cell = [view menuItemCellForItemAtIndex:i]) != nil; i++) {
        NSRect rect = [view rectOfItemAtIndex:i];
        if (NSIntersectsRect(dirtyRect, rect)) {
            [cell drawWithFrame:rect inView:view];
        }
    }
}

/* A dropdown built on demand (Q097, ARCHITECTURE.md section 6): it holds
   the values of its items and makes the items only when it is about to
   open, so a switch to a program builds only its titles.  Never filled
   while it is tracked: it is filled before it opens and the bar never
   changes a shown structure (Q219). */
@interface MBDropdownMenu : NSMenu
- (instancetype)initWithNode:(MBMenuNode *)node title:(NSString *)title target:(id)target
                      action:(SEL)action;
/* The view that shows it opens it now. */
- (void)willOpen;
- (void)patchStates:(NSArray *)nodes;
@end

/* The toolkit asks a menu's delegate for its items at every change of it
   too, so only the view that attaches a dropdown knows that it opens. */
static void TellDropdown(NSMenuView *view, NSInteger index)
{
    NSMenu *menu = [view menu];
    if (index < 0 || index >= [menu numberOfItems]) {
        return;
    }
    NSMenu *submenu = [[menu itemAtIndex:index] submenu];
    if ([submenu isKindOfClass:[MBDropdownMenu class]]) {
        [(MBDropdownMenu *)submenu willOpen];
    }
}

/* The items of a dropdown, whose submenus are dropdowns as well. */
@interface MBDropdownView : NSMenuView
@end

@implementation MBDropdownView

- (void)attachSubmenuForItemAtIndex:(NSInteger)index
{
    TellDropdown(self, index);
    [super attachSubmenuForItemAtIndex:index];
}

@end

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

/* Only the items: NSMenuView would have the theme paint a menu background
   of its own first, a second clear and gradient over this view's frame
   alone, laid on the bar view's.  The two match only while the theme's
   background looks the same in every piece of the bar and the views'
   frames agree with the bar's to the pixel; anything else is a strip of
   another shade.  The bar view paints the one background for the whole
   bar before any of its views draws (Q095). */
- (void)drawRect:(NSRect)dirtyRect
{
    MBBarDrawMenuItems(self, dirtyRect);
}

- (BOOL)isOpaque
{
    return NO;
}

- (void)attachSubmenuForItemAtIndex:(NSInteger)index
{
    TellDropdown(self, index);
    [super attachSubmenuForItemAtIndex:index];
}

/* The release ends here: passed on, NSView would hand it up the responder
   chain to the bar view and back. */
- (void)mouseUp:(NSEvent *)event
{
    (void)event;
}

@end

NSString *const MBDropdownWillOpenNotification = @"MBDropdownWillOpenNotification";
NSString *const MBDropdownDidCloseNotification = @"MBDropdownDidCloseNotification";

static NSMenuItem *ItemFromNode(MBMenuNode *node, id target, SEL action, BOOL lazy);

/* The item for node, added to menu.  GNUstep replaces the action of an item
   with a submenu by its own, once with the submenu and again when the item
   joins a menu, so a click on a folder's item would do nothing: given back
   after both, for the items whose click opens something (a folder, System
   Preferences) and for those only; the titles of a program's menus are
   never activated (Q125).  Hovering still opens the submenu. */
static void AddNode(NSMenu *menu, MBMenuNode *node, id target, SEL action, BOOL lazy)
{
    NSMenuItem *item = ItemFromNode(node, target, action, lazy);
    [menu addItem:item];
    NSDictionary *token = [node.token isKindOfClass:[NSDictionary class]] ? node.token : nil;
    if (node.children != nil && (token[@"open"] != nil || token[@"command"] != nil)) {
        [item setTarget:target];
        [item setAction:action];
    }
}

static NSArray *(^ChildrenReader)(MBMenuNode *node);

void MBBarSetChildrenReader(NSArray *(^reader)(MBMenuNode *node))
{
    ChildrenReader = [reader copy];
}

static NSMenu *MenuFromNodes(NSString *title, NSArray *nodes, id target, SEL action, BOOL lazy)
{
    NSMenu *menu = [[NSMenu alloc] initWithTitle:title ?: @""];
    /* The model says what is enabled; nothing asks the targets. */
    [menu setAutoenablesItems:NO];
    for (MBMenuNode *node in nodes) {
        AddNode(menu, node, target, action, lazy);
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
    /* Made with the item, so a submenu's pictures are read when it opens
       and never into a menu being tracked (Q073, Q219). */
    NSImage *icon = MBMenuIcon(node.iconPath, node.iconFile);
    if (icon != nil) {
        [item setImage:icon];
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
    /* Its items come from the reader, not from the node: states of the
       node's own children do not belong to them. */
    BOOL _dynamic;
    BOOL _filled;
    /* Its opening was told and its closing not yet: a menu may be closed
       more than once, or without having been opened. */
    BOOL _open;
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
        [self setMenuRepresentation:[[MBDropdownView alloc] initWithFrame:NSZeroRect]];
        /* GNUstep declares every delegate method required; only
           menuNeedsUpdate: is used. */
        [self setDelegate:(id<NSMenuDelegate>)self];
    }
    return self;
}

- (void)willOpen
{
    _open = YES;
    [[NSNotificationCenter defaultCenter] postNotificationName:MBDropdownWillOpenNotification
                                                        object:_node];
    /* Read at each opening, and the items made again only when they
       changed (Q444); other submenus are made once. */
    NSArray *fresh = ChildrenReader != nil ? ChildrenReader(_node) : nil;
    if (fresh != nil && ![fresh isEqualToArray:_nodes]) {
        _nodes = [fresh copy];
        _dynamic = MBMenuDiff(_node.children, fresh) == MBMenuChangeStructure;
        _filled = NO;
    }
    [self fill];
}

- (void)menuNeedsUpdate:(NSMenu *)menu
{
    (void)menu;
    [self fill];
}

- (void)fill
{
    if (_filled) {
        return;
    }
    _filled = YES;
    /* A closed menu still names the submenu that was open in it, without
       owning it; closing that one makes it forget it before it goes away
       with its item. */
    [[self attachedMenu] close];
    /* A copy: the toolkit hands out its own array. */
    for (NSMenuItem *item in [[self itemArray] copy]) {
        [self removeItem:item];
    }
    for (MBMenuNode *node in _nodes) {
        AddNode(self, node, _target, _action, YES);
    }
}

- (void)close
{
    [super close];
    [self tellClosed];
}

- (void)closeTransient
{
    [super closeTransient];
    [self tellClosed];
}

- (void)tellClosed
{
    if (_open) {
        _open = NO;
        [[NSNotificationCenter defaultCenter]
            postNotificationName:MBDropdownDidCloseNotification object:_node];
    }
}

- (void)patchStates:(NSArray *)nodes
{
    if (_dynamic) {
        return;
    }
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
