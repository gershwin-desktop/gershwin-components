/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBXFocus.h"
#import "MenuProcessLiveness.h"
#include <X11/Xatom.h>
#include <X11/Xutil.h>
#include <limits.h>
#include <stdlib.h>
#include <unistd.h>
#if defined(__FreeBSD__) || defined(__NetBSD__)
#include <sys/param.h>
#include <sys/types.h>
#include <sys/sysctl.h>
#endif

/* Properties longer than this are not read: a program could set any size
   (Q448). */
static const long MBXPropertyLimit = 1024;

static Atom A(Display *display, const char *name)
{
    return XInternAtom(display, name, False);
}

/* The items of a 32-bit property of type type, at most limit; *count is
   set.  The caller frees with XFree. */
static unsigned long *Property32(Display *display, Window window, Atom property, Atom type,
                                 long limit, unsigned long *count)
{
    Atom actualType;
    int format;
    unsigned long after;
    unsigned char *data = NULL;
    *count = 0;
    if (XGetWindowProperty(display, window, property, 0, limit, False, type, &actualType,
                           &format, count, &after, &data) != Success || data == NULL) {
        return NULL;
    }
    if (format != 32 || *count == 0) {
        XFree(data);
        *count = 0;
        return NULL;
    }
    return (unsigned long *)data;
}

static unsigned long Cardinal(Display *display, Window window, const char *name, Atom type)
{
    unsigned long count;
    unsigned long *value = Property32(display, window, A(display, name), type, 1, &count);
    unsigned long result = value != NULL ? value[0] : 0;
    if (value != NULL) {
        XFree(value);
    }
    return result;
}

static BOOL HasAtom(Display *display, Window window, const char *property,
                    const char *const *names, int n)
{
    unsigned long count;
    unsigned long *atoms = Property32(display, window, A(display, property), XA_ATOM,
                                      MBXPropertyLimit, &count);
    BOOL found = NO;
    for (unsigned long i = 0; atoms != NULL && i < count && !found; i++) {
        for (int j = 0; j < n; j++) {
            if (atoms[i] == A(display, names[j])) {
                found = YES;
                break;
            }
        }
    }
    if (atoms != NULL) {
        XFree(atoms);
    }
    return found;
}

static BOOL HasProperty(Display *display, Window window, const char *name)
{
    Atom atom = XInternAtom(display, name, True);
    if (atom == None) {
        return NO;
    }
    Atom type;
    int format;
    unsigned long count, after;
    unsigned char *data = NULL;
    BOOL has = NO;
    if (XGetWindowProperty(display, window, atom, 0, 1, False, AnyPropertyType, &type, &format,
                           &count, &after, &data) == Success) {
        has = (type != None);
    }
    if (data != NULL) {
        XFree(data);
    }
    return has;
}

static NSString *Title(Display *display, Window window)
{
    Atom type;
    int format;
    unsigned long count, after;
    unsigned char *data = NULL;
    NSString *title = nil;
    if (XGetWindowProperty(display, window, A(display, "_NET_WM_NAME"), 0, MBXPropertyLimit,
                           False, A(display, "UTF8_STRING"), &type, &format, &count, &after,
                           &data) == Success && data != NULL) {
        if (format == 8 && count > 0) {
            title = [[NSString alloc] initWithBytes:data length:count
                                           encoding:NSUTF8StringEncoding];
        }
        XFree(data);
    }
    if ([title length] == 0) {
        XTextProperty name;
        if (XGetWMName(display, window, &name) != 0) {
            if (name.value != NULL && name.format == 8 && name.nitems > 0) {
                title = [[NSString alloc] initWithBytes:name.value length:name.nitems
                                               encoding:NSUTF8StringEncoding];
            }
            if (name.value != NULL) {
                XFree(name.value);
            }
        }
    }
    return title;
}

static NSString *ReadLink(NSString *path)
{
    char buffer[PATH_MAX];
    ssize_t length = readlink([path fileSystemRepresentation], buffer, sizeof(buffer) - 1);
    if (length <= 0) {
        return nil;
    }
    buffer[length] = '\0';
    NSString *link = [NSString stringWithUTF8String:buffer];
    if ([link hasSuffix:@" (deleted)"]) {
        link = [link substringToIndex:[link length] - 10];
    }
    return link;
}

/* The executable of a process of this computer, from the kernel. */
static NSString *Executable(pid_t pid)
{
#if defined(__FreeBSD__) || defined(__NetBSD__)
#if defined(__NetBSD__)
    int mib[4] = { CTL_KERN, KERN_PROC_ARGS, (int)pid, KERN_PROC_PATHNAME };
#else
    int mib[4] = { CTL_KERN, KERN_PROC, KERN_PROC_PATHNAME, (int)pid };
#endif
    char path[PATH_MAX];
    size_t length = sizeof(path);
    if (sysctl(mib, 4, path, &length, NULL, 0) == 0 && length > 1) {
        return [NSString stringWithUTF8String:path];
    }
#endif
    NSString *link = ReadLink([NSString stringWithFormat:@"/proc/%d/exe", (int)pid]);
    if (link == nil) {
        link = ReadLink([NSString stringWithFormat:@"/proc/%d/file", (int)pid]);
    }
    return link;
}

NSDictionary *MBXWindowRecord(Display *display, Window window)
{
    XWindowAttributes attrs;
    if (window == None || XGetWindowAttributes(display, window, &attrs) == 0) {
        return nil;
    }
    NSMutableDictionary *record = [NSMutableDictionary dictionary];
    record[@"window"] = @((unsigned long)window);
    pid_t pid = MenuProcessNamedByWindow((pid_t)Cardinal(display, window, "_NET_WM_PID",
                                                         XA_CARDINAL));
    record[@"pid"] = @((int)pid);

    XTextProperty machine;
    NSString *machineName = nil;
    if (XGetWMClientMachine(display, window, &machine) != 0) {
        if (machine.value != NULL) {
            machineName = [[NSString alloc] initWithBytes:machine.value length:machine.nitems
                                                 encoding:NSUTF8StringEncoding];
            XFree(machine.value);
        }
    }
    if ([machineName length] > 0) {
        record[@"machine"] = machineName;
    }

    /* Each string with XFree, never XFreeStringList (Q063). */
    XClassHint hint = { NULL, NULL };
    if (XGetClassHint(display, window, &hint) != 0) {
        if (hint.res_class != NULL) {
            record[@"class"] = [NSString stringWithUTF8String:hint.res_class];
            XFree(hint.res_class);
        }
        if (hint.res_name != NULL) {
            record[@"instance"] = [NSString stringWithUTF8String:hint.res_name];
            XFree(hint.res_name);
        }
    }

    Window owner = MBXTransientFor(display, window);
    record[@"transient"] = @(owner != 0);
    record[@"transientFor"] = @((unsigned long)owner);

    Atom *protocols = NULL;
    int protocolCount = 0;
    BOOL deletable = NO;
    if (XGetWMProtocols(display, window, &protocols, &protocolCount) != 0) {
        for (int i = 0; i < protocolCount; i++) {
            if (protocols[i] == A(display, "WM_DELETE_WINDOW")) {
                deletable = YES;
            }
        }
        XFree(protocols);
    }
    record[@"deletable"] = @(deletable);
    /* GNUstep programs hand Menu their menus themselves. */
    record[@"gnustep"] = @(HasProperty(display, window, "_GNUSTEP_WM_ATTR"));
    record[@"dialog"] = @(MBXIsDialogWindow(display, window));
    record[@"desktop"] = @(MBXIsDesktopWindow(display, window));
    NSString *title = Title(display, window);
    if ([title length] > 0) {
        record[@"title"] = title;
    }

    /* A process number of another computer names nothing here (Q280). */
    char host[256] = {0};
    BOOL local = (machineName == nil);
    if (!local && gethostname(host, sizeof(host) - 1) == 0) {
        local = [machineName isEqualToString:[NSString stringWithUTF8String:host]];
    }
    if (pid > 0 && local) {
        NSString *executable = Executable(pid);
        if ([executable length] > 0) {
            record[@"executable"] = executable;
        }
    }
    return record;
}

BOOL MBXWindowIsViewable(Display *display, Window window)
{
    XWindowAttributes attrs;
    return window != None && XGetWindowAttributes(display, window, &attrs) != 0
        && attrs.map_state == IsViewable;
}

BOOL MBXIsRealApplicationWindow(Display *display, Window window)
{
    XWindowAttributes attrs;
    if (window == None || XGetWindowAttributes(display, window, &attrs) == 0) {
        return NO;
    }
    if (attrs.map_state != IsViewable || attrs.override_redirect) {
        return NO;
    }
    /* Helper windows that look like normal top-level windows but that the
       window manager does not manage (Chromium's) are no program windows. */
    if (!HasProperty(display, window, "WM_STATE")
        && !HasProperty(display, window, "_GNUSTEP_WM_ATTR")) {
        return NO;
    }
    unsigned long count;
    unsigned long *types = Property32(display, window, A(display, "_NET_WM_WINDOW_TYPE"),
                                      XA_ATOM, 16, &count);
    if (types == NULL) {
        return YES;
    }
    Atom first = types[0];
    XFree(types);
    return first == A(display, "_NET_WM_WINDOW_TYPE_NORMAL")
        || first == A(display, "_NET_WM_WINDOW_TYPE_DIALOG")
        || first == A(display, "_NET_WM_WINDOW_TYPE_UTILITY");
}

BOOL MBXIsDialogWindow(Display *display, Window window)
{
    static const char *const types[] = {
        "_NET_WM_WINDOW_TYPE_DIALOG", "_NET_WM_WINDOW_TYPE_UTILITY",
        "_NET_WM_WINDOW_TYPE_SPLASH", "_NET_WM_WINDOW_TYPE_TOOLBAR",
        "_NET_WM_WINDOW_TYPE_MENU"
    };
    static const char *const modal[] = { "_NET_WM_STATE_MODAL" };
    if (window == None) {
        return NO;
    }
    if (HasAtom(display, window, "_NET_WM_WINDOW_TYPE", types, 5)) {
        return YES;
    }
    Window owner = None;
    if (XGetTransientForHint(display, window, &owner) != 0 && owner != None) {
        return YES;
    }
    if (HasAtom(display, window, "_NET_WM_STATE", modal, 1)) {
        return YES;
    }
    /* Some programs mark their help, about and settings windows only by
       their class. */
    XClassHint hint = { NULL, NULL };
    BOOL named = NO;
    if (XGetClassHint(display, window, &hint) != 0) {
        NSString *classText = [[NSString stringWithFormat:@"%s %s",
                                   hint.res_name ? hint.res_name : "",
                                   hint.res_class ? hint.res_class : ""] lowercaseString];
        for (NSString *word in @[ @"dialog", @"about", @"help", @"preferences", @"settings",
                                  @"warning", @"error" ]) {
            if ([classText rangeOfString:word].location != NSNotFound) {
                named = YES;
                break;
            }
        }
        if (hint.res_name != NULL) {
            XFree(hint.res_name);
        }
        if (hint.res_class != NULL) {
            XFree(hint.res_class);
        }
    }
    return named;
}

BOOL MBXIsDesktopWindow(Display *display, Window window)
{
    static const char *const desktop[] = { "_NET_WM_WINDOW_TYPE_DESKTOP" };
    return window != None && HasAtom(display, window, "_NET_WM_WINDOW_TYPE", desktop, 1);
}

Window MBXFindDesktopWindow(Display *display)
{
    Window root, parent, *children = NULL;
    unsigned int count = 0;
    Window found = 0;
    if (XQueryTree(display, DefaultRootWindow(display), &root, &parent, &children,
                   &count) == 0) {
        return 0;
    }
    for (unsigned int i = 0; i < count && found == 0; i++) {
        if (MBXIsDesktopWindow(display, children[i])) {
            found = children[i];
        }
    }
    if (children != NULL) {
        XFree(children);
    }
    return found;
}

NSArray *MBXTopLevelWindows(Display *display)
{
    Window root, parent, *children = NULL;
    unsigned int count = 0;
    NSMutableArray *windows = [NSMutableArray array];
    if (XQueryTree(display, DefaultRootWindow(display), &root, &parent, &children,
                   &count) == 0) {
        return windows;
    }
    for (unsigned int i = 0; i < count; i++) {
        XWindowAttributes attrs;
        if (XGetWindowAttributes(display, children[i], &attrs) != 0
            && attrs.map_state == IsViewable && attrs.class == InputOutput
            && !attrs.override_redirect) {
            [windows addObject:@((unsigned long)children[i])];
        }
    }
    if (children != NULL) {
        XFree(children);
    }
    return windows;
}

Window MBXTransientFor(Display *display, Window window)
{
    Window owner = None;
    if (window == None || XGetTransientForHint(display, window, &owner) == 0) {
        return 0;
    }
    /* Some toolkits name the root for a dialog of the whole program. */
    for (int i = 0; i < ScreenCount(display); i++) {
        if (owner == RootWindow(display, i)) {
            return 0;
        }
    }
    return owner;
}

Window MBXActiveWindow(Display *display)
{
    return (Window)Cardinal(display, DefaultRootWindow(display), "_NET_ACTIVE_WINDOW",
                            XA_WINDOW);
}

pid_t MBXActiveApplication(Display *display)
{
    return (pid_t)Cardinal(display, DefaultRootWindow(display), "_ACTIVE_APPLICATION",
                           XA_CARDINAL);
}

Window MBXKeyboardWindow(Display *display)
{
    Window focus = None;
    int revert = 0;
    XGetInputFocus(display, &focus, &revert);
    if (focus == None || focus == PointerRoot) {
        return 0;
    }
    return focus;
}

NSArray *MBXClientList(Display *display)
{
    unsigned long count;
    unsigned long *list = Property32(display, DefaultRootWindow(display),
                                     A(display, "_NET_CLIENT_LIST"), XA_WINDOW, 4096, &count);
    NSMutableArray *windows = [NSMutableArray array];
    for (unsigned long i = 0; list != NULL && i < count; i++) {
        [windows addObject:@(list[i])];
    }
    if (list != NULL) {
        XFree(list);
    }
    return windows;
}

BOOL MBXFocusFilterPasses(MBXFocusFilter *filter, unsigned long window, pid_t application)
{
    if (filter->started && filter->window == window && filter->application == application) {
        return NO;
    }
    filter->started = YES;
    filter->window = window;
    filter->application = application;
    return YES;
}

const NSUInteger MBXDestroyedLimit = 512;

void MBXNoteDestroyed(NSMutableSet *destroyed, unsigned long window)
{
    if (window == 0) {
        return;
    }
    if ([destroyed count] >= MBXDestroyedLimit) {
        [destroyed removeAllObjects];
    }
    [destroyed addObject:@(window)];
}

BOOL MBXActiveWindowStands(NSMutableSet *destroyed, unsigned long window, BOOL readable)
{
    if (window == 0) {
        return NO;
    }
    if (readable) {
        [destroyed removeObject:@(window)];
        return YES;
    }
    return ![destroyed containsObject:@(window)];
}
