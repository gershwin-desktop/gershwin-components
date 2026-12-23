/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Tells the delegate of a submenu when the submenu opens (menuWillOpen:)
   and closes (menuDidClose:).  GNUstep declares both and calls neither; it
   only calls menuNeedsUpdate:, at every opening and again on each pass of
   the event loop, which is too often to ask a program for its menu.  A
   delegate that implements menuNeedsUpdate: relies on that and is left
   alone.

   A file of its own, so that a test can load the very swizzle Menu runs
   with. */

#import <AppKit/AppKit.h>
#import <objc/runtime.h>

/* Set on a menu whose delegate was told that it opens, until it closes: a
   menu may be closed more than once, or without having been opened here. */
static char kToldOpenKey;

static void ExchangeMethods(Class class, SEL original, SEL replacement)
{
    method_exchangeImplementations(class_getInstanceMethod(class, original),
                                   class_getInstanceMethod(class, replacement));
}

@interface NSMenuView (GWMenuOpening)
@end

@implementation NSMenuView (GWMenuOpening)

+ (void)load
{
    ExchangeMethods(self, @selector(attachSubmenuForItemAtIndex:),
                    @selector(gw_attachSubmenuForItemAtIndex:));
}

- (void)gw_attachSubmenuForItemAtIndex:(NSInteger)index
{
    if (index >= 0 && index < [[self menu] numberOfItems]) {
        NSMenu *submenu = [[[self menu] itemAtIndex:index] submenu];
        id delegate = [submenu delegate];
        if ([delegate respondsToSelector:@selector(menuWillOpen:)]
            && ![delegate respondsToSelector:@selector(menuNeedsUpdate:)]) {
            objc_setAssociatedObject(submenu, &kToldOpenKey, @YES,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [delegate menuWillOpen:submenu];
        }
    }
    [self gw_attachSubmenuForItemAtIndex:index];
}

@end

@interface NSMenu (GWMenuOpening)
@end

@implementation NSMenu (GWMenuOpening)

+ (void)load
{
    ExchangeMethods(self, @selector(close), @selector(gw_close));
    ExchangeMethods(self, @selector(closeTransient), @selector(gw_closeTransient));
}

- (void)gw_tellDelegateClosed
{
    if (objc_getAssociatedObject(self, &kToldOpenKey) == nil) {
        return;
    }
    objc_setAssociatedObject(self, &kToldOpenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if ([[self delegate] respondsToSelector:@selector(menuDidClose:)]) {
        [[self delegate] menuDidClose:self];
    }
}

- (void)gw_close
{
    [self gw_close];
    [self gw_tellDelegateClosed];
}

- (void)gw_closeTransient
{
    [self gw_closeTransient];
    [self gw_tellDelegateClosed];
}

@end
