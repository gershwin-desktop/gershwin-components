/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


#import "MenuUtils.h"
#import "MenuProcessLiveness.h"
#import <X11/Xlib.h>
#import <X11/Xutil.h>
#import <X11/Xatom.h>
#import <dispatch/dispatch.h>
#ifdef __GLIBC__
#import <malloc.h>
#endif

@interface MenuUtils (Private)
+ (NSString *)_getApplicationNameForWindow:(unsigned long)windowId display:(Display *)display;
+ (NSString *)_normalizeAppName:(NSString *)title;
@end

@implementation MenuUtils

static Display *_sharedDisplay = NULL;
static dispatch_once_t _sharedDisplayOnce;

+ (Display *)sharedDisplay
{
    dispatch_once(&_sharedDisplayOnce, ^{
        _sharedDisplay = XOpenDisplay(NULL);
        if (!_sharedDisplay) {
            NSDebugLLog(@"gwcomp", @"MenuUtils: Failed to open shared X11 display");
        }
    });
    return _sharedDisplay;
}

+ (void)cleanup
{
    if (_sharedDisplay) {
        XCloseDisplay(_sharedDisplay);
        _sharedDisplay = NULL;
    }
    if (_probeDisplay) {
        XCloseDisplay(_probeDisplay);
        _probeDisplay = NULL;
    }
}

+ (void)releaseFreedHeapMemory
{
#ifdef __GLIBC__
    /* glibc gives memory back only from the top of the heap.  After a burst
       of short-lived allocations the freed pages below a surviving object
       stay resident for the life of the process.  The allocators of the
       BSDs return such pages on their own. */
    malloc_trim(0);
#endif
}

/* The window checks used to open a connection per question, for safety
   across threads (see isWindowValid:).  On the main thread, where the
   watchdog, the switch context and the importers' sweeps ask, one private
   connection is kept: it is used by nothing else, so it needs no lock, and
   Xlib keeps its atoms, so a question no longer costs a connection setup
   and a round trip per atom.  Other threads still get a connection of
   their own. */
static Display *_probeDisplay = NULL;

+ (Display *)probeDisplay
{
    if (![NSThread isMainThread]) {
        return XOpenDisplay(NULL);
    }
    if (_probeDisplay == NULL) {
        _probeDisplay = XOpenDisplay(NULL);
    }
    return _probeDisplay;
}

+ (void)releaseProbeDisplay:(Display *)display
{
    if (display != NULL && display != _probeDisplay) {
        XCloseDisplay(display);
    }
}

+ (Display *)openDisplay
{
    return [self sharedDisplay];
}

+ (void)closeDisplay:(Display *)display
{
    // If we're using sharedDisplay, we don't close it until cleanup
}

+ (unsigned long)getActiveWindowFresh
{
    /* Not the shared display, so this can run from any thread - see
       probeDisplay. */
    Display *display = [self probeDisplay];
    if (!display) return 0;

    unsigned long activeWindow = 0;
    Atom atom = XInternAtom(display, "_NET_ACTIVE_WINDOW", False);
    Atom actualType;
    int actualFormat;
    unsigned long nitems, bytesAfter;
    unsigned char *prop = NULL;
    if (XGetWindowProperty(display, DefaultRootWindow(display), atom,
                          0, 1, False, XA_WINDOW,
                          &actualType, &actualFormat, &nitems, &bytesAfter,
                          &prop) == 0 && prop) {
        if (nitems > 0) {
            activeWindow = *(Window*)prop;
        }
        XFree(prop);
    }
    [self releaseProbeDisplay:display];
    return activeWindow;
}

// Internal helper that reuses an existing display connection
+ (NSString *)_getApplicationNameForWindow:(unsigned long)windowId display:(Display *)display
{
    if (!display || windowId == 0) return nil;

    // First validate that the window still exists before accessing properties
    XWindowAttributes attrs;
    /* XGetWindowAttributes, XGetClassHint and XGetWMName return a nonzero
       Status on success, not Success (0). */
    if (XGetWindowAttributes(display, (Window)windowId, &attrs) == 0) {
        // NSLog(@"MenuUtils: Window 0x%lx no longer exists, skipping name lookup", windowId);
        return nil;
    }

    // Try to get the application name from WM_CLASS first
    XClassHint classHint = {NULL, NULL};
    NSString *className = nil;

    if (XGetClassHint(display, (Window)windowId, &classHint) != 0) {
        if (classHint.res_class != NULL) {
            className = [NSString stringWithUTF8String:classHint.res_class];
        }
        /* XGetClassHint allocates res_class/res_name; each must be freed with
         * XFree individually.  XFreeStringList must NEVER be used here: it
         * also frees the list array itself, and this list is on the stack -
         * freeing it aborts the process ("invalid pointer"). */
        if (classHint.res_class != NULL) {
            XFree(classHint.res_class);
        }
        if (classHint.res_name != NULL) {
            XFree(classHint.res_name);
        }
    }

    if (className && [className length] > 0) {
        NSString *normalizedName = [className lowercaseString];
        if ([normalizedName isEqualToString:@"gimp"] ||
            [normalizedName hasPrefix:@"gimp-"]) {
            return @"GIMP";
        } else if ([normalizedName isEqualToString:@"inkscape"]) {
            return @"Inkscape";
        } else if ([normalizedName isEqualToString:@"libreoffice"]) {
            return @"LibreOffice";
        } else if ([normalizedName isEqualToString:@"systempreferences"]) {
            return @"System Preferences";
        } else if ([normalizedName isEqualToString:@"textedit"]) {
            return @"TextEdit";
        }
        return className;
    }

    // Fallback to _NET_WM_NAME (preferred for UTF-8)
    Atom netWmName = XInternAtom(display, "_NET_WM_NAME", False);
    Atom utf8String = XInternAtom(display, "UTF8_STRING", False);
    Atom actualType;
    int actualFormat;
    unsigned long nitems, bytesAfter;
    unsigned char *prop = NULL;

    if (XGetWindowProperty(display, (Window)windowId, netWmName,
                          0, 1024, False, utf8String,
                          &actualType, &actualFormat, &nitems, &bytesAfter,
                          &prop) == Success && prop) {
        NSString *title = [NSString stringWithUTF8String:(char *)prop];
        XFree(prop);
        if (title && [title length] > 0) {
            return [self _normalizeAppName:title];
        }
    }

    // Fallback to WM_NAME
    XTextProperty windowName;
    if (XGetWMName(display, (Window)windowId, &windowName) != 0) {
        NSString *title = nil;
        if (windowName.value) {
            title = [NSString stringWithUTF8String:(char *)windowName.value];
            XFree(windowName.value);
        }

        if (title && [title length] > 0) {
            return [self _normalizeAppName:title];
        }
    }
    
    return nil;
}

+ (NSString *)_normalizeAppName:(NSString *)title
{
    if ([title containsString:@"GIMP"] || [title containsString:@"GNU Image Manipulation Program"]) {
        return @"GIMP";
    }
    if ([title containsString:@"System Preferences"]) {
        return @"System Preferences";
    }
    NSRange dashRange = [title rangeOfString:@" - " options:NSBackwardsSearch];
    if (dashRange.location != NSNotFound) {
        NSString *appName = [title substringFromIndex:dashRange.location + 3];
        if ([appName length] > 0) {
            return appName;
        }
    }
    return title;
}

+ (NSString *)getApplicationNameForWindow:(unsigned long)windowId
{
    // Validate window ID - 0 means no window
    if (windowId == 0) {
        NSDebugLLog(@"gwcomp", @"MenuUtils: Window ID is 0 (no active window), returning nil");
        return nil;
    }

    Display *display = [self openDisplay];
    if (!display) {
        return nil;
    }

    NSString *name = [self _getApplicationNameForWindow:windowId display:display];
    
    [self closeDisplay:display];
    return name;
}

+ (BOOL)isWindowValid:(unsigned long)windowId
{
    if (windowId == 0) return NO;

    /* Use a FRESH display connection: the shared display is touched from
     * several threads (WindowMonitor, watchdog, importers), and a
     * cross-thread interleave can make XGetWindowAttributes spuriously fail
     * on it for perfectly valid windows - which the menu watchdog then took
     * as "app closed" and cleared the menu (and the app's shortcuts).
     * probeDisplay is never shared between threads. */
    Display *display = [self probeDisplay];
    if (!display) {
        return NO;
    }
    
    /* XGetWindowAttributes returns a nonzero Status on success, not Success
     * (0), so comparing with Success called every live window gone. */
    XWindowAttributes attrs;
    BOOL ok = (XGetWindowAttributes(display, (Window)windowId, &attrs) != 0);
    [self releaseProbeDisplay:display];
    return ok;
}

+ (NSArray<NSNumber *> *)windowsNoLongerExisting:(NSArray<NSNumber *> *)windowIds
{
    NSMutableArray<NSNumber *> *gone = [NSMutableArray array];
    if ([windowIds count] == 0) return gone;

    /* Not the shared display, as in isWindowValid:, and one for all of them. */
    Display *display = [self probeDisplay];
    if (!display) return gone;
    for (NSNumber *windowId in windowIds) {
        XWindowAttributes attrs;
        if ([windowId unsignedLongValue] != 0
            && XGetWindowAttributes(display, (Window)[windowId unsignedLongValue], &attrs) == 0) {
            [gone addObject:windowId];
        }
    }
    [self releaseProbeDisplay:display];
    return gone;
}

+ (BOOL)isWindowMapped:(unsigned long)windowId
{
    if (windowId == 0) return NO;

    /* Not the shared display - see isWindowValid: for why it cannot be
     * trusted for these checks. */
    Display *display = [self probeDisplay];
    if (!display) {
        return NO;
    }
    BOOL mapped = [self isWindowMapped:windowId onDisplay:display];
    [self releaseProbeDisplay:display];
    return mapped;
}

+ (BOOL)isWindowMapped:(unsigned long)windowId onDisplay:(Display *)display
{
    if (windowId == 0 || !display) return NO;

    /* A failure means the window is gone: nonzero is success, see
     * isWindowValid:. IsViewable (not just IsMapped) because a window under
     * an unmapped ancestor is not visible either. */
    XWindowAttributes attrs;
    BOOL mapped = NO;
    if (XGetWindowAttributes(display, (Window)windowId, &attrs) != 0) {
        mapped = (attrs.map_state == IsViewable);
    }
    return mapped;
}

+ (BOOL)isRealApplicationWindow:(unsigned long)windowId onDisplay:(Display *)display
{
    if (windowId == 0 || !display) return NO;

    XWindowAttributes attrs;
    BOOL real = NO;
    /* A nonzero Status is success here, unlike most X calls. */
    if (XGetWindowAttributes(display, (Window)windowId, &attrs) != 0) {
        /* Mapped (window and ancestors) and not an override-redirect popup. */
        if (attrs.map_state == IsViewable && !attrs.override_redirect) {
            /* WM-managed, or a GNUstep window.  Chromium keeps internal helper
             * windows that look like normal toplevels (viewable, NORMAL type)
             * but are neither WM-managed nor GNUstep - they must not be treated
             * as app windows, otherwise the menu chases them and clears. */
            BOOL managed = NO;
            Atom wmStateAtom = XInternAtom(display, "WM_STATE", True);
            if (wmStateAtom != None) {
                Atom t2; int f2; unsigned long n2, b2; unsigned char *p2 = NULL;
                if (XGetWindowProperty(display, (Window)windowId, wmStateAtom, 0, 1,
                                       False, AnyPropertyType, &t2, &f2, &n2, &b2,
                                       &p2) == Success && p2) {
                    managed = YES;
                    XFree(p2);
                }
            }
            if (!managed) {
                Atom gsAtom = XInternAtom(display, "_GNUSTEP_WM_ATTR", True);
                if (gsAtom != None) {
                    Atom t3; int f3; unsigned long n3, b3; unsigned char *p3 = NULL;
                    if (XGetWindowProperty(display, (Window)windowId, gsAtom, 0, 1,
                                           False, AnyPropertyType, &t3, &f3, &n3, &b3,
                                           &p3) == Success && p3) {
                        managed = YES;
                        XFree(p3);
                    }
                }
            }
            if (managed) {
                /* _NET_WM_WINDOW_TYPE: accept normal/dialog/utility or absent. */
                Atom wmTypeAtom = XInternAtom(display, "_NET_WM_WINDOW_TYPE", True);
                Atom wmTypeNormal = XInternAtom(display, "_NET_WM_WINDOW_TYPE_NORMAL", False);
                Atom wmTypeDialog = XInternAtom(display, "_NET_WM_WINDOW_TYPE_DIALOG", False);
                Atom wmTypeUtility = XInternAtom(display, "_NET_WM_WINDOW_TYPE_UTILITY", False);
                BOOL typeOK = YES;
                if (wmTypeAtom != None) {
                    Atom actualType; int actualFormat;
                    unsigned long nItems, bytesAfter;
                    unsigned char *prop = NULL;
                    if (XGetWindowProperty(display, (Window)windowId, wmTypeAtom, 0, 16,
                                           False, XA_ATOM, &actualType, &actualFormat,
                                           &nItems, &bytesAfter, &prop) == Success) {
                        if (prop && nItems > 0) {
                            Atom first = ((Atom *)prop)[0];
                            typeOK = (first == wmTypeNormal || first == wmTypeDialog
                                      || first == wmTypeUtility);
                        }
                        if (prop) XFree(prop);
                    }
                }
                real = typeOK;
            }
        }
    }

    return real;
}

+ (BOOL)isDesktopWindow:(unsigned long)windowId
{
    if (windowId == 0) {
        return NO;
    }
    
    /* Not the shared display - see isWindowValid:. */
    Display *display = [self probeDisplay];
    if (!display) {
        return NO;
    }

    BOOL isDesktop = [self isDesktopWindow:windowId onDisplay:display];
    [self releaseProbeDisplay:display];
    return isDesktop;
}

+ (BOOL)isDesktopWindow:(unsigned long)windowId onDisplay:(Display *)display
{
    if (windowId == 0 || !display) {
        return NO;
    }

    // Check if window has _NET_WM_WINDOW_TYPE_DESKTOP
    Atom actualType;
    int actualFormat;
    unsigned long nitems, bytesAfter;
    unsigned char *prop = NULL;
    BOOL isDesktop = NO;
    
    Atom desktopTypeAtom = XInternAtom(display, "_NET_WM_WINDOW_TYPE_DESKTOP", False);
    Atom windowTypeAtom = XInternAtom(display, "_NET_WM_WINDOW_TYPE", False);
    
    if (XGetWindowProperty(display, (Window)windowId, windowTypeAtom,
                          0, (~0L), False, XA_ATOM,
                          &actualType, &actualFormat, &nitems, &bytesAfter,
                          &prop) == Success && prop) {
        Atom *types = (Atom *)prop;
        for (unsigned long i = 0; i < nitems; i++) {
            if (types[i] == desktopTypeAtom) {
                isDesktop = YES;
                break;
            }
        }
        XFree(prop);
    }

    return isDesktop;
}

+ (BOOL)isDialogWindow:(unsigned long)windowId
{
    if (windowId == 0) {
        return NO;
    }

    /* Not the shared display, to avoid contention with its other users
       (WindowMonitor, render path, etc.). */
    Display *display = [self probeDisplay];
    if (!display) {
        return NO;
    }
    BOOL isDialog = [self isDialogWindow:windowId onDisplay:display];
    [self releaseProbeDisplay:display];
    return isDialog;
}

+ (BOOL)isDialogWindow:(unsigned long)windowId onDisplay:(Display *)display
{
    // Detects dialog/transient windows where the app menu should stay on the owner app.
    if (windowId == 0 || !display) {
        return NO;
    }
    
    Atom actualType;
    int actualFormat;
    unsigned long nitems, bytesAfter;
    unsigned char *prop = NULL;
    BOOL isDialog = NO;
    
    // Dialog/transient window type atoms
    Atom dialogTypeAtom = XInternAtom(display, "_NET_WM_WINDOW_TYPE_DIALOG", False);
    Atom utilityTypeAtom = XInternAtom(display, "_NET_WM_WINDOW_TYPE_UTILITY", False);
    Atom splashTypeAtom = XInternAtom(display, "_NET_WM_WINDOW_TYPE_SPLASH", False);
    Atom toolbarTypeAtom = XInternAtom(display, "_NET_WM_WINDOW_TYPE_TOOLBAR", False);
    Atom menuTypeAtom = XInternAtom(display, "_NET_WM_WINDOW_TYPE_MENU", False);
    Atom windowTypeAtom = XInternAtom(display, "_NET_WM_WINDOW_TYPE", False);
    Atom transientForAtom = XInternAtom(display, "WM_TRANSIENT_FOR", False);
    Atom netWmStateAtom = XInternAtom(display, "_NET_WM_STATE", False);
    Atom netWmStateModalAtom = XInternAtom(display, "_NET_WM_STATE_MODAL", False);
    
    // Check _NET_WM_WINDOW_TYPE for known transient/dialog classes.
    if (XGetWindowProperty(display, (Window)windowId, windowTypeAtom,
                          0, (~0L), False, XA_ATOM,
                          &actualType, &actualFormat, &nitems, &bytesAfter,
                          &prop) == Success && prop) {
        Atom *types = (Atom *)prop;
        for (unsigned long i = 0; i < nitems; i++) {
            if (types[i] == dialogTypeAtom ||
                types[i] == utilityTypeAtom ||
                types[i] == splashTypeAtom ||
                types[i] == toolbarTypeAtom ||
                types[i] == menuTypeAtom) {
                isDialog = YES;
                break;
            }
        }
        XFree(prop);
    }

    // WM_TRANSIENT_FOR is a strong signal for dialogs/help/about windows.
    if (!isDialog) {
        Window transientOwner = 0;
        if (XGetWindowProperty(display, (Window)windowId, transientForAtom,
                               0, 1, False, XA_WINDOW,
                               &actualType, &actualFormat, &nitems, &bytesAfter,
                               &prop) == Success && prop) {
            if (nitems >= 1) {
                transientOwner = *((Window *)prop);
            }
            XFree(prop);
            if (transientOwner != 0) {
                isDialog = YES;
            }
        }
    }

    // Some WMs annotate modal state via _NET_WM_STATE_MODAL.
    if (!isDialog) {
        if (XGetWindowProperty(display, (Window)windowId, netWmStateAtom,
                               0, (~0L), False, XA_ATOM,
                               &actualType, &actualFormat, &nitems, &bytesAfter,
                               &prop) == Success && prop) {
            Atom *states = (Atom *)prop;
            for (unsigned long i = 0; i < nitems; i++) {
                if (states[i] == netWmStateModalAtom) {
                    isDialog = YES;
                    break;
                }
            }
            XFree(prop);
        }
    }
    
    // Fallback heuristic using WM_CLASS for help/about/preferences style windows.
    if (!isDialog) {
        Atom wmClassAtom = XInternAtom(display, "WM_CLASS", False);
        if (XGetWindowProperty(display, (Window)windowId, wmClassAtom,
                              0, 256, False, XA_STRING,
                              &actualType, &actualFormat, &nitems, &bytesAfter,
                              &prop) == Success && prop) {
            NSString *classText = [[NSString alloc] initWithBytes:prop
                                                            length:nitems
                                                          encoding:NSISOLatin1StringEncoding];
            NSString *lowerClass = [classText lowercaseString];
            if ([lowerClass rangeOfString:@"dialog"].location != NSNotFound ||
                [lowerClass rangeOfString:@"about"].location != NSNotFound ||
                [lowerClass rangeOfString:@"help"].location != NSNotFound ||
                [lowerClass rangeOfString:@"preferences"].location != NSNotFound ||
                [lowerClass rangeOfString:@"settings"].location != NSNotFound ||
                [lowerClass rangeOfString:@"warning"].location != NSNotFound ||
                [lowerClass rangeOfString:@"error"].location != NSNotFound) {
                isDialog = YES;
            }
            XFree(prop);
        }
    }
    
    return isDialog;
}

+ (NSArray *)getAllWindows
{
    Display *display = [self openDisplay];
    if (!display) {
        return [NSArray array];
    }
    
    Window root = DefaultRootWindow(display);
    Window parent, *children = NULL;
    unsigned int nchildren = 0;
    
    NSMutableArray *windows = [NSMutableArray array];
    
    /* XQueryTree and XGetWindowAttributes return a nonzero Status on success;
       comparing it with Success (0) skipped the scan and leaked the child
       list Xlib allocated on every healthy call. */
    if (XQueryTree(display, root, &root, &parent, &children, &nchildren) != 0) {
        for (unsigned int i = 0; i < nchildren; i++) {
            XWindowAttributes attrs;
            if (XGetWindowAttributes(display, children[i], &attrs) != 0) {
                /* Skip override-redirect windows: dropdown menus, popups and
                 * tooltips are transient, churn constantly while being
                 * opened/closed, and are never menu-bar or menu-service hosts.
                 * Not querying them avoids both wasted work and the stale-XID
                 * races that produce BadWindow errors. */
                if (attrs.map_state == IsViewable && attrs.class == InputOutput
                    && !attrs.override_redirect) {
                    [windows addObject:[NSNumber numberWithUnsignedLong:children[i]]];
                }
            }
        }
        XFree(children);
    }
    
    [self closeDisplay:display]; // Fixed leak
    return windows;
}

+ (NSDictionary *)getAllVisibleWindowApplications
{
    Display *display = [self openDisplay];
    if (!display) {
        return [NSDictionary dictionary];
    }
    
    Window root = DefaultRootWindow(display);
    NSMutableDictionary *windowApps = [NSMutableDictionary dictionary];
    
    // Use _NET_CLIENT_LIST to get all managed windows across the whole tree
    Atom clientListAtom = XInternAtom(display, "_NET_CLIENT_LIST", False);
    Atom actualType;
    int actualFormat;
    unsigned long nitems, bytesAfter;
    unsigned char *prop = NULL;
    
    // Read up to 1024 windows
    if (XGetWindowProperty(display, root, clientListAtom, 0, 1024, False, XA_WINDOW,
                          &actualType, &actualFormat, &nitems, &bytesAfter, &prop) == 0 && prop) {
        Window *winList = (Window *)prop;
        for (unsigned long i = 0; i < nitems; i++) {
            Window w = winList[i];
            XWindowAttributes attrs;
            if (XGetWindowAttributes(display, w, &attrs)) {
                if (attrs.map_state == IsViewable) {
                    NSNumber *key = [NSNumber numberWithUnsignedLong:w];
                    NSString *appName = [self _getApplicationNameForWindow:w display:display];
                    if (appName && [appName length] > 0) {
                        [windowApps setObject:appName forKey:key];
                    }
                }
            }
        }
        XFree(prop);
    } else {
        // Fallback to XQueryTree if _NET_CLIENT_LIST is not available
        Window parent, *children;
        unsigned int nchildren;
        if (XQueryTree(display, root, &root, &parent, &children, &nchildren)) {
            for (unsigned int i = 0; i < nchildren; i++) {
                XWindowAttributes attrs;
                if (XGetWindowAttributes(display, children[i], &attrs)) {
                    if (attrs.map_state == IsViewable) {
                        NSNumber *key = [NSNumber numberWithUnsignedLong:children[i]];
                        NSString *appName = [self _getApplicationNameForWindow:children[i] display:display];
                        if (appName && [appName length] > 0) {
                            [windowApps setObject:appName forKey:key];
                        }
                    }
                }
            }
            if (children) XFree(children);
        }
    }
    
    [self closeDisplay:display];
    return windowApps;
}

+ (unsigned long)findDesktopWindow
{
    Display *display = [self openDisplay];
    if (!display) {
        return 0;
    }
    
    Window root = DefaultRootWindow(display);
    Window parent, *children = NULL;
    unsigned int nchildren = 0;
    unsigned long desktopWindow = 0;
    
    // Atoms for checks
    Atom desktopTypeAtom = XInternAtom(display, "_NET_WM_WINDOW_TYPE_DESKTOP", False);
    Atom windowTypeAtom = XInternAtom(display, "_NET_WM_WINDOW_TYPE", False);
    
    /* Nonzero Status means success, see getAllWindows. */
    if (XQueryTree(display, root, &root, &parent, &children, &nchildren) != 0) {
        for (unsigned int i = 0; i < nchildren; i++) {
            Window w = children[i];
            
            // Check properties
            Atom actualType;
            int actualFormat;
            unsigned long nitems, bytesAfter;
            unsigned char *prop = NULL;
            
            if (XGetWindowProperty(display, w, windowTypeAtom,
                                  0, (~0L), False, XA_ATOM,
                                  &actualType, &actualFormat, &nitems, &bytesAfter,
                                  &prop) == Success && prop) {
                Atom *types = (Atom *)prop;
                for (unsigned long j = 0; j < nitems; j++) {
                    if (types[j] == desktopTypeAtom) {
                        desktopWindow = w;
                        break;
                    }
                }
                XFree(prop);
                
                if (desktopWindow != 0) {
                    break;
                }
            }
        }
        XFree(children);
    }
    
    [self closeDisplay:display];
    return desktopWindow;
}

+ (pid_t)getWindowPID:(unsigned long)windowId
{
    if (windowId == 0) return 0;

    Display *display = [self openDisplay];
    if (!display) return 0;

    Atom pidAtom = XInternAtom(display, "_NET_WM_PID", False);
    if (pidAtom == None) {
        [self closeDisplay:display];
        return 0;
    }

    Atom actualType;
    int actualFormat;
    unsigned long nitems, bytesAfter;
    unsigned char *prop = NULL;
    pid_t pid = 0;

    if (XGetWindowProperty(display, (Window)windowId, pidAtom,
                          0, 1, False, XA_CARDINAL,
                          &actualType, &actualFormat, &nitems, &bytesAfter,
                          &prop) == Success && prop) {
        if (nitems >= 1) {
            unsigned long val = *((unsigned long *)prop);
            pid = (pid_t)val;
        }
        XFree(prop);
    }

    [self closeDisplay:display];
    return MenuProcessNamedByWindow(pid);
}

#pragma mark - Gershwin root-window active-application properties

+ (pid_t)getActiveApplicationPID
{
    Display *display = [self sharedDisplay];
    if (!display) return 0;

    Atom atom = XInternAtom(display, "_ACTIVE_APPLICATION", False);
    if (atom == None) return 0;

    Atom actualType;
    int actualFormat;
    unsigned long nitems, bytesAfter;
    unsigned char *prop = NULL;
    pid_t pid = 0;

    if (XGetWindowProperty(display, DefaultRootWindow(display), atom,
                           0, 1, False, XA_CARDINAL,
                           &actualType, &actualFormat, &nitems, &bytesAfter,
                           &prop) == Success && prop) {
        if (nitems >= 1 && actualFormat == 32) {
            unsigned int *value = (unsigned int *)prop;
            pid = (pid_t)*value;
        }
        XFree(prop);
    }
    return pid;
}

+ (NSArray *)getMenuApps
{
    Display *display = [self sharedDisplay];
    if (!display) return @[];

    Atom atom = XInternAtom(display, "_MENU_APPLICATIONS", False);
    if (atom == None) return @[];

    Atom actualType;
    int actualFormat;
    unsigned long nitems, bytesAfter;
    unsigned char *prop = NULL;
    NSMutableArray *result = [NSMutableArray array];

    if (XGetWindowProperty(display, DefaultRootWindow(display), atom,
                           0, 4096, False, XA_CARDINAL,
                           &actualType, &actualFormat, &nitems, &bytesAfter,
                           &prop) == Success && prop) {
        if (actualFormat == 32) {
            // XGetWindowProperty returns format-32 data as an array of long
            long *values = (long *)prop;
            for (unsigned long i = 0; i < nitems; i++) {
                [result addObject:@(values[i])];
            }
        }
        XFree(prop);
    }
    return result;
}

+ (void)setMenuApps:(NSArray *)pids
{
    Display *display = [self sharedDisplay];
    if (!display) return;

    Atom atom = XInternAtom(display, "_MENU_APPLICATIONS", False);
    if (atom == None) return;

    NSUInteger count = [pids count];
    long *values = NULL;
    if (count > 0) {
        // XChangeProperty with format 32 copies an array of long
        values = (long *)calloc(count, sizeof(long));
        if (!values) return;
        for (NSUInteger i = 0; i < count; i++) {
            id obj = [pids objectAtIndex:i];
            values[i] = (long)[obj longValue];
        }
    }
    XChangeProperty(display, DefaultRootWindow(display), atom, XA_CARDINAL, 32,
                    PropModeReplace, (const unsigned char *)values, (int)count);
    if (values) free(values);
    XFlush(display);
}
        
+ (NSString *)getWindowProperty:(unsigned long)windowId atomName:(NSString *)atomName
{
    Display *display = [self openDisplay];
    if (!display) {
        return nil;
    }

    Atom atom = XInternAtom(display, [atomName UTF8String], False);
    if (atom == None) {
        [self closeDisplay:display];
        return nil;
    }

    Atom actualType;
    int actualFormat;
    unsigned long nitems, bytesAfter;
    unsigned char *prop = NULL;

    if (XGetWindowProperty(display, (Window)windowId, atom,
                          0, 1024, False, AnyPropertyType,
                          &actualType, &actualFormat, &nitems, &bytesAfter,
                          &prop) == Success && prop) {

        NSString *result = nil;
        if (actualType == XA_STRING || actualFormat == 8) {
            result = [NSString stringWithUTF8String:(char *)prop];
        }

        XFree(prop);
        [self closeDisplay:display];
        return result;
    }

    [self closeDisplay:display];
    return nil;
}

+ (NSString*)getWindowMenuService:(unsigned long)windowId
{
    return [self getWindowProperty:windowId atomName:@"_KDE_NET_WM_APPMENU_SERVICE_NAME"];
}

+ (NSString*)getWindowMenuPath:(unsigned long)windowId
{
    return [self getWindowProperty:windowId atomName:@"_KDE_NET_WM_APPMENU_OBJECT_PATH"];
}

+ (BOOL)setWindowMenuService:(NSString*)service path:(NSString*)path forWindow:(unsigned long)windowId
{
    Display *display = [self openDisplay];
    if (!display) {
        return NO;
    }
    
    BOOL success = YES;
    
    // Set the service name property
    if (service) {
        Atom serviceAtom = XInternAtom(display, "_KDE_NET_WM_APPMENU_SERVICE_NAME", False);
        const char *serviceStr = [service UTF8String];
        int result = XChangeProperty(display, (Window)windowId, serviceAtom, XA_STRING, 8,
                                   PropModeReplace, (unsigned char*)serviceStr, strlen(serviceStr));
        if (result != Success) {
            NSDebugLLog(@"gwcomp", @"MenuUtils: Failed to set service property for window %lu", windowId);
            success = NO;
        } else {
            NSDebugLLog(@"gwcomp", @"MenuUtils: Set _KDE_NET_WM_APPMENU_SERVICE_NAME=%@ for window %lu", service, windowId);
        }
    }
    
    // Set the object path property
    if (path) {
        Atom pathAtom = XInternAtom(display, "_KDE_NET_WM_APPMENU_OBJECT_PATH", False);
        const char *pathStr = [path UTF8String];
        int result = XChangeProperty(display, (Window)windowId, pathAtom, XA_STRING, 8,
                                   PropModeReplace, (unsigned char*)pathStr, strlen(pathStr));
        if (result != Success) {
            NSDebugLLog(@"gwcomp", @"MenuUtils: Failed to set path property for window %lu", windowId);
            success = NO;
        } else {
            NSDebugLLog(@"gwcomp", @"MenuUtils: Set _KDE_NET_WM_APPMENU_OBJECT_PATH=%@ for window %lu", path, windowId);
        }
    }
    
    XFlush(display);
    [self closeDisplay:display];
    return success;
}

+ (BOOL)windowIndicatesMenuSupport:(unsigned long)windowId
{
    if (windowId == 0) return NO;

    // Canonical/KDE-style: app stores BOTH its D-Bus service name AND the object path.
    // A service name alone is not enough - the window may simply be inheriting the
    // property from its parent process.
    if ([self getWindowMenuService:windowId] != nil &&
        [self getWindowMenuPath:windowId] != nil) return YES;

    // GTK apps advertise via BOTH _GTK_UNIQUE_BUS_NAME and _GTK_MENUBAR_OBJECT_PATH.
    // Transient/child windows (dialogs, file choosers) often carry _GTK_UNIQUE_BUS_NAME
    // from the parent process but do NOT set _GTK_MENUBAR_OBJECT_PATH because they
    // don't export their own menu.  Requiring both prevents a false-positive that
    // would cause a needless 2-second wait on every dialog focus change.
    if ([self getWindowProperty:windowId atomName:@"_GTK_UNIQUE_BUS_NAME"] != nil &&
        [self getWindowProperty:windowId atomName:@"_GTK_MENUBAR_OBJECT_PATH"] != nil) return YES;

    // GNUstep apps are identified by _GNUSTEP_WM_ATTR on the window
    if ([self getWindowProperty:windowId atomName:@"_GNUSTEP_WM_ATTR"] != nil) return YES;

    return NO;
}

+ (void)mergeNetSupportedAtoms:(const Atom *)atoms
                         count:(unsigned long)count
                         onRoot:(Window)root
                       display:(Display *)display
{
    Atom supportedAtom = XInternAtom(display, "_NET_SUPPORTED", False);
    if (supportedAtom == None || atoms == NULL || count == 0) {
        return;
    }

    // Read what the window manager already advertised: _NET_SUPPORTED belongs to
    // the WM, and a plain PropModeReplace here would drop the entries it relies
    // on (e.g. the _WINDOW_BIRTH_ANIMATION / _WINDOW_CLOSE_ANIMATION protocol),
    // silently disabling features for other clients.
    Atom actualType = None;
    int actualFormat = 0;
    unsigned long numItems = 0, bytesAfter = 0;
    unsigned char *propData = NULL;
    if (XGetWindowProperty(display, root, supportedAtom, 0, ~0L, False,
                           XA_ATOM, &actualType, &actualFormat, &numItems,
                           &bytesAfter, &propData) != Success) {
        return;
    }
    if (propData == NULL || numItems == 0) {
        // Property absent or empty: publish our atoms (creates the list).
        if (propData) XFree(propData);
        XChangeProperty(display, root, supportedAtom, XA_ATOM, 32,
                        PropModeReplace, (unsigned char *)atoms, count);
        return;
    }

    if (actualFormat != 32) {
        /* The list exists but is not atom-shaped; leave it untouched rather
           than destroying whatever the window manager stored there. */
        if (propData) XFree(propData);
        NSDebugLLog(@"gwcomp", @"MenuUtils: _NET_SUPPORTED has unexpected format %d - not merging", actualFormat);
        return;
    }

    /* Pathologically long list: append ours without reading/merging the
       whole thing.  PropModeAppend never removes existing entries, so the
       WM's list survives intact (the previous REPLACE here dropped the WM's
       entire list - the exact disaster the surrounding comments warn
       about). */
    if (numItems > 4096) {
        XFree(propData);
        XChangeProperty(display, root, supportedAtom, XA_ATOM, 32,
                        PropModeAppend, (unsigned char *)atoms, count);
        return;
    }

    Atom *existing = (Atom *)propData;
    NSUInteger maxTotal = numItems + count;
    Atom *merged = (Atom *)malloc(maxTotal * sizeof(Atom));
    if (!merged) {
        XFree(propData);
        return;
    }
    NSUInteger total = 0;
    for (unsigned long i = 0; i < numItems; i++) {
        merged[total++] = existing[i];
    }
    for (unsigned long i = 0; i < count; i++) {
        BOOL alreadyThere = NO;
        for (unsigned long j = 0; j < numItems; j++) {
            if (existing[j] == atoms[i]) { alreadyThere = YES; break; }
        }
        if (!alreadyThere) {
            merged[total++] = atoms[i];
        }
    }
    XFree(propData);

    XChangeProperty(display, root, supportedAtom, XA_ATOM, 32,
                    PropModeReplace, (unsigned char *)merged, total);
    free(merged);
}

/* The global-menu atoms Menu publishes into the WM-owned _NET_SUPPORTED
   list.  Clients (Chromium/Chrome among them) consult these before
   exporting their global menus. */
static char *globalMenuAtomNames[] = {
    "_NET_WM_WINDOW_TYPE",
    "_NET_WM_WINDOW_TYPE_NORMAL",
    "_NET_ACTIVE_WINDOW",
    "_KDE_NET_WM_APPMENU_SERVICE_NAME",
    "_KDE_NET_WM_APPMENU_OBJECT_PATH",
    "_GTK_MENUBAR_OBJECT_PATH",
    "_GTK_APPLICATION_OBJECT_PATH",
    "_GTK_WINDOW_OBJECT_PATH",
    "_GTK_APP_MENU_OBJECT_PATH"
};
#define GLOBAL_MENU_ATOM_COUNT \
    (sizeof(globalMenuAtomNames) / sizeof(globalMenuAtomNames[0]))

+ (void)mergeDefaultGlobalMenuAtomsOnRoot:(Window)root
                                  display:(Display *)display
{
    Atom atoms[GLOBAL_MENU_ATOM_COUNT];
    XInternAtoms(display, globalMenuAtomNames, GLOBAL_MENU_ATOM_COUNT, False, atoms);
    [self mergeNetSupportedAtoms:atoms
                           count:GLOBAL_MENU_ATOM_COUNT
                          onRoot:root
                         display:display];
}

+ (void)announceGlobalMenuAtomsOnRoot:(Window)root
                              display:(Display *)display
{
    Atom atoms[GLOBAL_MENU_ATOM_COUNT];
    XInternAtoms(display, globalMenuAtomNames, GLOBAL_MENU_ATOM_COUNT, False, atoms);
    [self mergeNetSupportedAtoms:atoms
                           count:GLOBAL_MENU_ATOM_COUNT
                          onRoot:root
                         display:display];

    // Chrome looks for _UNITY_SUPPORTED; Unity advertises the full list of
    // supported hints there, not just one atom.
    XChangeProperty(display, root, XInternAtom(display, "_UNITY_SUPPORTED", False),
                    XA_ATOM, 32, PropModeReplace, (unsigned char *)atoms,
                    GLOBAL_MENU_ATOM_COUNT);
}

/* Re-merge the global-menu atoms when the WM-owned _NET_SUPPORTED list was
   rewritten without them (e.g. by a window-manager property-reassertion
   timer).  Returns YES when a write was needed. */
+ (BOOL)reassertGlobalMenuAtomsOnRootIfNeeded
{
    Display *display = [self sharedDisplay];
    if (!display) {
        return NO;
    }

    Window root = DefaultRootWindow(display);
    Atom supportedAtom = XInternAtom(display, "_NET_SUPPORTED", False);
    Atom marker = XInternAtom(display, "_KDE_NET_WM_APPMENU_SERVICE_NAME", False);
    BOOL missing = YES;

    Atom actualType;
    int actualFormat;
    unsigned long numItems = 0, bytesAfter = 0;
    unsigned char *propData = NULL;
    if (XGetWindowProperty(display, root, supportedAtom, 0, 8192, False, XA_ATOM,
                           &actualType, &actualFormat, &numItems, &bytesAfter,
                           &propData) == Success && propData) {
        Atom *existing = (Atom *)propData;
        for (unsigned long i = 0; i < numItems; i++) {
            if (existing[i] == marker) {
                missing = NO;
                break;
            }
        }
        XFree(propData);
    }

    if (missing) {
        [self mergeDefaultGlobalMenuAtomsOnRoot:root display:display];
        XFlush(display);
        NSDebugLLog(@"gwcomp", @"MenuUtils: re-merged global-menu atoms into _NET_SUPPORTED");
    }
    return missing;
}

+ (BOOL)advertiseGlobalMenuSupport
{
    Display *display = [self openDisplay];
    if (!display) {
        return NO;
    }
    
    Window root = DefaultRootWindow(display);
    BOOL success = YES;

    /* Menu deliberately does NOT write _NET_SUPPORTING_WM_CHECK: that
       property identifies the window manager, which Menu is not.  Claiming
       WM identity here (a dummy window) used to trip the window manager's
       defensive root-property reassertion timer, whose 5-second
       XCB_PROP_MODE_REPLACE of _NET_SUPPORTED wiped our merged global-menu
       atoms.  The WM reasserts the check property itself; clients that care
       about global menus consult the AppMenu registrar on D-Bus instead. */

    // Advertise our global-menu atoms by merging them into the WM-owned
    // _NET_SUPPORTED property, never replacing it.
    [self mergeDefaultGlobalMenuAtomsOnRoot:root display:display];
    NSDebugLLog(@"gwcomp", @"MenuUtils: Merged global menu atoms into _NET_SUPPORTED");
    
    // Set KDE-specific property to indicate global menu support
    Atom kdeMenuAtom = XInternAtom(display, "_KDE_GLOBAL_MENU_AVAILABLE", False);
    if (kdeMenuAtom != None) {
        unsigned long value = 1;
        XChangeProperty(display, root, kdeMenuAtom, XA_CARDINAL, 32,
                       PropModeReplace, (unsigned char*)&value, 1);
        
        NSDebugLLog(@"gwcomp", @"MenuUtils: Set _KDE_GLOBAL_MENU_AVAILABLE=1 on root window");
    }
    
    // Set Unity-specific property for Ubuntu compatibility
    Atom unityMenuAtom = XInternAtom(display, "_UNITY_GLOBAL_MENU", False);
    if (unityMenuAtom != None) {
        unsigned long value = 1;
        XChangeProperty(display, root, unityMenuAtom, XA_CARDINAL, 32,
                       PropModeReplace, (unsigned char*)&value, 1);
        
        NSDebugLLog(@"gwcomp", @"MenuUtils: Set _UNITY_GLOBAL_MENU=1 on root window");
    }
    
    XFlush(display);
    XSync(display, False);
    
    [self closeDisplay:display];
    return success;
}

+ (void)removeGlobalMenuSupport
{
    Display *display = [self openDisplay];
    if (!display) {
        return;
    }
    
    // Remove the global menu properties
    Window root = DefaultRootWindow(display);
    
    Atom kdeMenuAtom = XInternAtom(display, "_KDE_GLOBAL_MENU_AVAILABLE", False);
    if (kdeMenuAtom != None) {
        XDeleteProperty(display, root, kdeMenuAtom);
    }
    
    Atom unityMenuAtom = XInternAtom(display, "_UNITY_GLOBAL_MENU", False);
    if (unityMenuAtom != None) {
        XDeleteProperty(display, root, unityMenuAtom);
    }
    
    XFlush(display);
    [self closeDisplay:display];
    
    NSDebugLLog(@"gwcomp", @"MenuUtils: Removed global menu support properties from root window");
}

@end
