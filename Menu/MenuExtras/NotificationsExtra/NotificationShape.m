/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "NotificationShape.h"

#import <GNUstepGUI/GSDisplayServer.h>
#include <X11/Xatom.h>
#include <X11/Xlib.h>

enum { MoveTo = 0, LineTo = 1, CurveTo = 2, Close = 3 };

static int32_t Fixed(double value)
{
    return (int32_t)lround(value * 65536.0);
}

@implementation GWNotificationShape

/* Each point is the fraction of the width, pixels, the fraction of the
   height, pixels; y grows downwards. */
+ (NSData *)roundedRectPathWithRadius:(CGFloat)radius
{
    const double r = radius;
    const double k = 0.5522847498 * r;   /* quarter circle control distance */
    int32_t v[] = {
        1,
        MoveTo, 0, Fixed(r), 0, 0,
        LineTo, Fixed(1), Fixed(-r), 0, 0,
        CurveTo, Fixed(1), Fixed(-r + k), 0, 0,
                 Fixed(1), 0, 0, Fixed(r - k),
                 Fixed(1), 0, 0, Fixed(r),
        LineTo, Fixed(1), 0, Fixed(1), Fixed(-r),
        CurveTo, Fixed(1), 0, Fixed(1), Fixed(-r + k),
                 Fixed(1), Fixed(-r + k), Fixed(1), 0,
                 Fixed(1), Fixed(-r), Fixed(1), 0,
        LineTo, 0, Fixed(r), Fixed(1), 0,
        CurveTo, 0, Fixed(r - k), Fixed(1), 0,
                 0, 0, Fixed(1), Fixed(-r + k),
                 0, 0, Fixed(1), Fixed(-r),
        LineTo, 0, 0, 0, Fixed(r),
        CurveTo, 0, 0, 0, Fixed(r - k),
                 0, Fixed(r - k), 0, 0,
                 0, Fixed(r), 0, 0,
        Close
    };
    return [NSData dataWithBytes:v length:sizeof(v)];
}

static BOOL WindowManagerSupports(Display *display, Atom atom)
{
    Atom supported = XInternAtom(display, "_NET_SUPPORTED", False);
    Atom type = None;
    int format = 0;
    unsigned long count = 0, remaining = 0;
    unsigned char *data = NULL;
    BOOL found = NO;
    if (XGetWindowProperty(display, DefaultRootWindow(display), supported, 0, 65536, False, XA_ATOM,
                           &type, &format, &count, &remaining, &data) == Success && data != NULL) {
        const Atom *atoms = (const Atom *)data;
        for (unsigned long i = 0; i < count && !found; i++) {
            found = atoms[i] == atom;
        }
        XFree(data);
    }
    return found;
}

+ (void)roundCornersOfWindow:(NSWindow *)window radius:(CGFloat)radius
{
    GSDisplayServer *server = GSServerForWindow(window);
    Display *display = (Display *)[server serverDevice];
    Window xid = (Window)(uintptr_t)[server windowDevice:[window windowNumber]];
    if (display == NULL || xid == 0) {
        [NSException raise:NSInternalInconsistencyException format:@"no X11 window for %@", window];
    }
    Atom pathAtom = XInternAtom(display, "_WM_SHAPE_PATH", False);
    if (!WindowManagerSupports(display, pathAtom)) {
        return;
    }

    /* The outline is in device pixels. */
    NSRect points = [[window contentView] bounds];
    NSRect pixels = [[window contentView] convertRect:points toView:nil];
    CGFloat scale = NSWidth(points) > 0 ? NSWidth(pixels) / NSWidth(points) : 1.0;
    NSData *path = [self roundedRectPathWithRadius:round(radius * scale)];

    NSUInteger count = [path length] / sizeof(int32_t);
    const int32_t *values = [path bytes];
    /* Xlib takes 32-bit property items as longs. */
    long items[count];
    for (NSUInteger i = 0; i < count; i++) {
        items[i] = values[i];
    }
    XChangeProperty(display, xid, pathAtom, XA_INTEGER, 32, PropModeReplace,
                    (unsigned char *)items, (int)count);
    XFlush(display);
}

@end
