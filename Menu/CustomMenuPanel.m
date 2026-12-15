/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


#import "CustomMenuPanel.h"
#import <GNUstepGUI/GSTheme.h>
#import <objc/runtime.h>

@implementation MenuGradientView

- (void)drawRect:(NSRect)dirtyRect
{
    // Draw exactly what the theme draws for a horizontal menu bar: the vertical
    // gradient from bright grey to mid grey plus the bright top line.
    [[GSTheme theme] drawMenuRect:[self bounds]
                           inView:self
                     isHorizontal:YES
                        itemCells:@[]];
}

/* The gradient is translucent, so painting it onto the bar's earlier
 * pixels instead of onto cleared ones makes it brighter and more opaque.
 * The theme's drawing clears first, but only within the view that draws:
 * when a view in the bar repaints part of itself, AppKit repaints just that
 * view, and whatever it lays over the old pixels stays as a lighter strip
 * until something repaints the whole bar.  So every repaint in the bar
 * starts here and covers the whole width: this view counts as opaque, which
 * makes it the one a view displaying itself starts from, and it widens any
 * repaint to its bounds, which includes the case of a subview alone needing
 * display.  The bar is one row; repainting all of it costs well under a
 * millisecond. */
- (BOOL)isOpaque
{
    return YES;
}

- (void)displayRectIgnoringOpacity:(NSRect)rect inContext:(NSGraphicsContext *)context
{
    (void)rect;
    [super displayRectIgnoringOpacity:[self bounds] inContext:context];
}

- (void)displayIfNeededInRectIgnoringOpacity:(NSRect)rect
{
    (void)rect;
    if ([self needsDisplay]) {
        [self displayRectIgnoringOpacity:[self bounds] inContext:nil];
    }
}

@end

@implementation CustomMenuPanel
@end

/* Menu shows the menus of every running application, and NSMenu keeps the
 * window device (an X window plus its backing pixmap) of each panel it ever
 * opened, although they are closed nearly all the time: about 240 KB of X
 * server memory per menu.  A one-shot panel gives the device up when it is
 * ordered out and makes a new one when it opens again, which costs no
 * measurable time per opening.  NSMenu creates its panels deferred and
 * never asks for one shot, so it is answered here.  NSMenuPanel is private
 * to libs-gui, hence the declaration. */
@interface NSMenuPanel : NSPanel
@end

@implementation NSMenuPanel (MenuOneShot)

- (BOOL)isOneShot
{
    return YES;
}

@end

@implementation CustomMenuView
@end

static IMP original_NSView_windowIMP = NULL;
static BOOL wrappingInProgress = NO;

static BOOL IsMainMenuBarWindow(NSWindow *window)
{
    if (window == nil) {
        return NO;
    }
    // The main menu bar window is titled "Menu" (see MenuController) and is
    // exactly the theme's menu bar height.  Dropdown popups and dialogs are
    // taller and have different titles, so they are never wrapped.
    if (![[window title] isEqualToString:@"Menu"]) {
        return NO;
    }
    if (fabs([window frame].size.height - [[GSTheme theme] menuBarHeight]) > 1.0) {
        return NO;
    }
    return YES;
}

/* Swizzled replacement for -[NSView window]. */
@interface NSView (MenuGradientHook)
- (NSWindow *)gw_menuGradientWindow;
@end

@implementation NSView (MenuGradientHook)

- (NSWindow *)gw_menuGradientWindow
{
    NSWindow *window = nil;
    if (original_NSView_windowIMP) {
        /* Only clang 19 and later know this group; older ones would warn
         * about the unknown name instead. */
        #pragma clang diagnostic push
#if defined(__has_warning)
#if __has_warning("-Wcast-function-type-mismatch")
        #pragma clang diagnostic ignored "-Wcast-function-type-mismatch"
#endif
#endif
        window = ((NSWindow * (*)(id, SEL))original_NSView_windowIMP)(self, @selector(window));
        #pragma clang diagnostic pop
    }

    // Only the main menu bar window gets the themed gradient background.  All
    // other windows (popup menus, dialogs, ...) keep standard theme rendering.
    if (!wrappingInProgress && window && IsMainMenuBarWindow(window)
        && ![[window contentView] isKindOfClass:[MenuGradientView class]])
    {
        wrappingInProgress = YES;
        @try {
            NSRect contentBounds = [[window contentView] bounds];
            MenuGradientView *gradientView = [[MenuGradientView alloc] initWithFrame:contentBounds];
            [gradientView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];

            NSView *contentView = [window contentView];
            [contentView setFrame:contentBounds];
            [contentView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];

            // Put the gradient view behind the existing content view.
            [contentView removeFromSuperview];
            [window setContentView:gradientView];
            [gradientView addSubview:contentView];

            NSDebugLLog(@"gwcomp", @"CustomMenuPanel: Applied menu bar gradient background to main menu window %@", window);
        } @finally {
            wrappingInProgress = NO;
        }
    }

    return window;
}

@end

void HookNSMenuPanelCreation(void)
{
    // Hook -[NSView window] so the first access from a view in the main menu bar
    // window wraps that window's content view with a MenuGradientView.  Only the
    // main menu bar window matches IsMainMenuBarWindow, so popup menus and
    // dialogs are left untouched.
    Class menuViewClass = NSClassFromString(@"NSMenuView");
    if (!menuViewClass) {
        NSDebugLLog(@"gwcomp", @"CustomMenuPanel: Warning: NSMenuView class not found for window hook");
        return;
    }

    Method originalWindowMethod = class_getInstanceMethod(menuViewClass, @selector(window));
    Method hookedWindowMethod = class_getInstanceMethod([NSView class], @selector(gw_menuGradientWindow));
    if (!originalWindowMethod || !hookedWindowMethod) {
        NSDebugLLog(@"gwcomp", @"CustomMenuPanel: Warning: could not find window methods for hook");
        return;
    }

    original_NSView_windowIMP = method_getImplementation(originalWindowMethod);
    method_exchangeImplementations(originalWindowMethod, hookedWindowMethod);
    NSDebugLLog(@"gwcomp", @"CustomMenuPanel: Installed main menu window gradient hook");
}
