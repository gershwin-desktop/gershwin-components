/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SBStatusItemPrivate.h"
#import <GNUstepGUI/GSTheme.h>

@implementation SBStatusItem
{
    __weak SBStatusBar *_owner;
    SBStatusBarButton *_itemButton;
    NSMenu *_itemMenu;
    NSView *_customView;
    CGFloat _width;
    BOOL _shown;
    BOOL _sessionHidden;
    NSStatusItemBehavior _itemBehavior;
    /* The program's own autosave name, nil while the automatic one is
       used. */
    NSString *_ownName;
    NSString *_autoName;
    BOOL _highlights;
    SEL _double;
    NSInteger _mask;
}

- (instancetype)initWithBar:(SBStatusBar *)bar length:(CGFloat)length
              automaticName:(NSString *)name
{
    self = [super init];
    if (self) {
        _owner = bar;
        _width = length;
        _shown = YES;
        _autoName = [name copy];
        _mask = NSLeftMouseUpMask;
        _itemButton = [[SBStatusBarButton alloc] initWithFrame:NSZeroRect];
        /* The toolkit names a new button "Button"; an item shows nothing
           until its program says what. */
        [_itemButton setTitle:@""];
        [_itemButton setBordered:NO];
        [_itemButton setItem:self];
        [self restore];
    }
    return self;
}

- (void)detach
{
    _owner = nil;
}

- (void)changed
{
    [_owner itemChanged:self];
}

- (void)buttonChanged
{
    [self changed];
}

#pragma mark - Saving under the autosave name

- (NSString *)visibleKey
{
    return [SBStatusItemVisibleKeyPrefix stringByAppendingString:[self autosaveName]];
}

/* What was saved under the name wins over the default; with nothing
   saved the item keeps what it has (Q371: no key hides nothing). */
- (void)restore
{
    id saved = [[NSUserDefaults standardUserDefaults] objectForKey:[self visibleKey]];
    if ([saved respondsToSelector:@selector(boolValue)]) {
        _shown = [saved boolValue];
    }
}

/* Visibility and place together, written at once, so another process
   (the preference pane) never reads one without the other (Q384). */
- (void)save
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setBool:_shown forKey:[self visibleKey]];
    [defaults synchronize];
}

#pragma mark - Current members

- (NSStatusBarButton *)button
{
    return _itemButton;
}

- (BOOL)isVisible
{
    return _shown && !_sessionHidden;
}

- (void)setVisible:(BOOL)visible
{
    if (visible == _shown) {
        return;
    }
    [self willChangeValueForKey:@"visible"];
    _shown = visible;
    [self didChangeValueForKey:@"visible"];
    [self save];
    [self changed];
}

- (BOOL)isShown
{
    return _shown;
}

- (void)hideForSession:(BOOL)hidden
{
    if (hidden == _sessionHidden) {
        return;
    }
    [self willChangeValueForKey:@"visible"];
    _sessionHidden = hidden;
    [self didChangeValueForKey:@"visible"];
    [self changed];
}

/* Changed through the methods above, which tell the observers
   themselves. */
+ (BOOL)automaticallyNotifiesObserversForKey:(NSString *)key
{
    return [key isEqualToString:@"visible"] ? NO : [super automaticallyNotifiesObserversForKey:key];
}

- (NSStatusItemBehavior)behavior
{
    return _itemBehavior;
}

- (void)setBehavior:(NSStatusItemBehavior)behavior
{
    _itemBehavior = behavior;
}

- (NSString *)autosaveName
{
    return _ownName ?: _autoName;
}

- (void)setAutosaveName:(NSString *)name
{
    NSString *wanted = [name length] > 0 ? [name copy] : nil;
    if (wanted == _ownName || [wanted isEqualToString:_ownName]) {
        return;
    }
    BOOL wasShown = _shown;
    _ownName = wanted;
    [self restore];
    if (wasShown != _shown) {
        [self changed];
    }
}

- (NSStatusBar *)statusBar
{
    return _owner;
}

- (CGFloat)length
{
    return _width;
}

- (void)setLength:(CGFloat)length
{
    if (length == _width) {
        return;
    }
    _width = length;
    [self changed];
}

- (NSMenu *)menu
{
    return _itemMenu;
}

- (void)setMenu:(NSMenu *)menu
{
    if (menu == _itemMenu) {
        return;
    }
    _itemMenu = menu;
    [self changed];
}

- (NSView *)view
{
    return _customView;
}

- (void)setView:(NSView *)view
{
    if (view == _customView) {
        return;
    }
    _customView = view;
    [self changed];
}

#pragma mark - Members that act through the button

- (id)target
{
    return [_itemButton target];
}

- (void)setTarget:(id)target
{
    [_itemButton setTarget:target];
}

- (SEL)action
{
    return [_itemButton action];
}

- (void)setAction:(SEL)action
{
    [_itemButton setAction:action];
}

- (SEL)doubleAction
{
    return _double;
}

- (void)setDoubleAction:(SEL)action
{
    _double = action;
}

- (NSInteger)sendActionOn:(NSInteger)mask
{
    NSInteger previous = _mask;
    _mask = mask;
    return previous;
}

- (NSInteger)actionMask
{
    return _mask;
}

- (NSString *)title
{
    return [_itemButton title];
}

- (void)setTitle:(NSString *)title
{
    [_itemButton setTitle:title ?: @""];
}

- (NSAttributedString *)attributedTitle
{
    return [_itemButton attributedTitle];
}

- (void)setAttributedTitle:(NSAttributedString *)title
{
    [_itemButton setAttributedTitle:title ?: [[NSAttributedString alloc] initWithString:@""]];
}

- (NSImage *)image
{
    return [_itemButton image];
}

- (void)setImage:(NSImage *)image
{
    [_itemButton setImage:image];
}

- (NSImage *)alternateImage
{
    return [_itemButton alternateImage];
}

- (void)setAlternateImage:(NSImage *)image
{
    [_itemButton setAlternateImage:image];
}

- (BOOL)isEnabled
{
    return [_itemButton isEnabled];
}

- (void)setEnabled:(BOOL)enabled
{
    [_itemButton setEnabled:enabled];
}

- (NSString *)toolTip
{
    return [_itemButton toolTip];
}

- (void)setToolTip:(NSString *)toolTip
{
    [_itemButton setToolTip:toolTip];
}

- (BOOL)highlightMode
{
    return _highlights;
}

- (void)setHighlightMode:(BOOL)highlightMode
{
    _highlights = highlightMode;
}

- (void)popUpStatusItemMenu:(NSMenu *)menu
{
    if (menu == nil || _owner == nil) {
        return;
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:SBStatusItemPopUpMenuNotification
                                                        object:self
                                                      userInfo:@{SBStatusItemMenuKey: menu}];
}

/* For a custom view: the bar's own background is already under it, so
   only a highlighted item needs drawing, and the theme draws it the way it
   draws a highlighted title of the menu bar. */
- (void)drawStatusBarBackgroundInRect:(NSRect)rect withHighlight:(BOOL)highlight
{
    if (!highlight) {
        return;
    }
    NSMenuItemCell *cell = [[NSMenuItemCell alloc] init];
    [cell setMenuItem:[[NSMenuItem alloc] initWithTitle:@"" action:NULL keyEquivalent:@""]];
    [cell setHighlighted:YES];
    [[GSTheme theme] drawBorderAndBackgroundForMenuItemCell:cell withFrame:rect
                                                     inView:[NSView focusView]
                                                      state:GSThemeSelectedState
                                               isHorizontal:YES];
}

@end

@implementation SBStatusBarButton

- (void)setTitle:(NSString *)title
{
    [super setTitle:title];
    [_item buttonChanged];
}

- (void)setAttributedTitle:(NSAttributedString *)title
{
    [super setAttributedTitle:title];
    [_item buttonChanged];
}

- (void)setImage:(NSImage *)image
{
    [super setImage:image];
    [_item buttonChanged];
}

- (void)setAlternateImage:(NSImage *)image
{
    [super setAlternateImage:image];
    [_item buttonChanged];
}

- (void)setEnabled:(BOOL)enabled
{
    [super setEnabled:enabled];
    [_item buttonChanged];
}

- (void)setAppearsDisabled:(BOOL)flag
{
    [super setAppearsDisabled:flag];
    [_item buttonChanged];
}

- (void)setToolTip:(NSString *)toolTip
{
    [super setToolTip:toolTip];
    [_item buttonChanged];
}

- (void)setHidden:(BOOL)hidden
{
    [super setHidden:hidden];
    [_item buttonChanged];
}

@end
