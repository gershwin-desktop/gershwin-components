/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The X system tray (XEmbed), as Wine's tray icons use it: the pure rules
   (dock messages, _XEMBED_INFO, the socket's place at either scale, the
   items' names, the background's pixels), then live on a private Xvfb a
   client of a connection of its own docking: the selection and MANAGER,
   the status item and its view, the window in a socket over the item's
   square on a stand-in bar with the bar's pixels behind it, hiding and
   showing by _XEMBED_INFO, the program ending, another tray taking the
   selection and the icons given back, and stopping. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MBXEmbedTray.h"
#import "MBXEmbedTrayModel.h"
#import "StatusBarHost.h"
#import "MBTestXvfb.h"
/* GSDisplayServer.h declares a few methods without a return type. */
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wmissing-method-return-type"
#import <GNUstepGUI/GSDisplayServer.h>
#pragma clang diagnostic pop
#include <X11/Xatom.h>
#include <X11/Xutil.h>
#include <math.h>

static BOOL Same(NSRect a, NSRect b)
{
    return NSEqualRects(a, b);
}

/* Lets the tray read what the client's connection sent. */
static void Settle(MBXEmbedTray *tray, Display *client)
{
    for (int i = 0; i < 10; i++) {
        XSync(client, False);
        [tray readEvents];
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                 beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
}

static Window ParentOf(Display *display, Window window)
{
    Window root = None;
    Window parent = None;
    Window *children = NULL;
    unsigned count = 0;
    if (!XQueryTree(display, window, &root, &parent, &children, &count)) {
        return None;
    }
    if (children != NULL) {
        XFree(children);
    }
    return parent;
}

static BOOL Showing(Display *display, Window window)
{
    XWindowAttributes attributes;
    return XGetWindowAttributes(display, window, &attributes)
        && attributes.map_state == IsViewable;
}

static NSRect GeometryOf(Display *display, Window window)
{
    Window root = None;
    int x = 0;
    int y = 0;
    unsigned width = 0;
    unsigned height = 0;
    unsigned border = 0;
    unsigned depth = 0;
    XGetGeometry(display, window, &root, &x, &y, &width, &height, &border, &depth);
    return NSMakeRect(x, y, width, height);
}

static void SetInfo(Display *display, Window window, unsigned long flags)
{
    unsigned long info[2] = {0, flags};
    XChangeProperty(display, window, XInternAtom(display, "_XEMBED_INFO", False),
                    XInternAtom(display, "_XEMBED_INFO", False), 32, PropModeReplace,
                    (unsigned char *)info, 2);
}

/* Asks the tray to dock the window, as a tray program does. */
static void RequestDock(Display *display, Window window)
{
    int screen = DefaultScreen(display);
    char name[64];
    snprintf(name, sizeof(name), "_NET_SYSTEM_TRAY_S%d", screen);
    Window manager = XGetSelectionOwner(display, XInternAtom(display, name, False));
    XEvent event;
    memset(&event, 0, sizeof(event));
    event.xclient.type = ClientMessage;
    event.xclient.window = manager;
    event.xclient.message_type = XInternAtom(display, "_NET_SYSTEM_TRAY_OPCODE", False);
    event.xclient.format = 32;
    event.xclient.data.l[0] = CurrentTime;
    event.xclient.data.l[1] = MBXEmbedTrayRequestDock;
    event.xclient.data.l[2] = (long)window;
    XSendEvent(display, manager, False, NoEventMask, &event);
    XSync(display, False);
}

/* An icon window as a tray program makes it, asked to dock. */
static Window MakeIcon(Display *display, const char *instance)
{
    int screen = DefaultScreen(display);
    Window window = XCreateSimpleWindow(display, RootWindow(display, screen), 0, 0, 22, 22, 0,
                                        0, WhitePixel(display, screen));
    XClassHint hint = {(char *)instance, (char *)"XEmbedTest"};
    XSetClassHint(display, window, &hint);
    SetInfo(display, window, 1);
    XSelectInput(display, window, StructureNotifyMask);
    RequestDock(display, window);
    return window;
}

/* Whether the client was told it is embedded, in that socket. */
static BOOL ToldEmbedded(Display *display, Window window, Window socket)
{
    Atom xembed = XInternAtom(display, "_XEMBED", False);
    XEvent event;
    while (XCheckTypedWindowEvent(display, window, ClientMessage, &event)) {
        if (event.xclient.message_type == xembed
            && event.xclient.data.l[1] == MBXEmbedEmbeddedNotify
            && (Window)event.xclient.data.l[3] == socket) {
            return YES;
        }
    }
    return NO;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    START_SET("the rules")
    long dock[5] = {0, MBXEmbedTrayRequestDock, 0x1234, 0, 0};
    long balloon[5] = {0, MBXEmbedTrayBeginMessage, 0x1234, 1000, 7};
    PASS(MBXEmbedDockedWindow(dock) == 0x1234, "a dock request names its window");
    PASS(MBXEmbedDockedWindow(balloon) == 0, "a balloon message docks nothing");
    unsigned long mapped[2] = {0, 1};
    unsigned long hidden[2] = {0, 0};
    PASS(MBXEmbedInfoShown(mapped, 2), "XEMBED_MAPPED shows the icon");
    PASS(!MBXEmbedInfoShown(hidden, 2), "without it the icon is hidden");
    PASS(MBXEmbedInfoShown(NULL, 0) && MBXEmbedInfoShown(mapped, 1),
         "a client without the property, or a short one, is shown");

    PASS(Same(MBXEmbedIconSquare(NSMakeRect(0, 0, 26, 22), 18), NSMakeRect(4, 2, 18, 18)),
         "the icon's square is centered in its item");
    PASS(Same(MBXEmbedIconSquare(NSMakeRect(10, 0, 27, 21), 18), NSMakeRect(14, 1, 18, 18)),
         "on whole points");
    PASS(Same(MBXEmbedSocketRect(NSMakeRect(900, 2, 18, 18), 22, 1), NSMakeRect(900, 2, 18, 18)),
         "at scale 1 the socket is the square, y from the top");
    PASS(Same(MBXEmbedSocketRect(NSMakeRect(900, 2, 18, 18), 22, 2), NSMakeRect(1800, 4, 36, 36)),
         "at scale 2 twice as far and large");
    PASS(Same(MBXEmbedSocketRect(NSMakeRect(1800, 4, 36, 36), 44, 1), NSMakeRect(1800, 4, 36, 36)),
         "base coordinates already in device pixels stay as they are");
    NSRect left = MBXEmbedSocketRect(NSMakeRect(10.3, 2, 17.4, 18), 22, 1.5);
    NSRect right = MBXEmbedSocketRect(NSMakeRect(27.7, 2, 17.4, 18), 22, 1.5);
    PASS(NSMaxX(left) == NSMinX(right), "neighbours meet without gap or overlap at scale 1.5");
    PASS(NSWidth(MBXEmbedSocketRect(NSMakeRect(5, 5, 0.1, 0.1), 22, 1)) >= 1,
         "a socket is never empty");

    PASS([MBXEmbedItemName(@"explorer.exe", @"Explorer.exe", @"x", @[]) isEqualToString:@"Tray explorer.exe"],
         "an icon is named after its program's instance name");
    PASS([MBXEmbedItemName(@"explorer.exe", nil, nil, @[ @"Tray explorer.exe" ])
             isEqualToString:@"Tray explorer.exe 2"],
         "a second one of the same program gets a number");
    PASS([MBXEmbedItemName(@"a", nil, nil, @[ @"Tray a", @"Tray a 2" ]) isEqualToString:@"Tray a 3"],
         "and a third the next");
    PASS([MBXEmbedItemName(@" ", @"Pidgin", nil, @[]) isEqualToString:@"Tray Pidgin"],
         "the class name stands in for an empty instance name");
    PASS([MBXEmbedItemName(nil, nil, @"Volume", @[]) isEqualToString:@"Tray Volume"],
         "then the title");
    PASS([MBXEmbedItemName(nil, nil, nil, @[]) isEqualToString:@"Tray icon"], "then a plain name");

    PASS(MBXEmbedPixel(0x12, 0x34, 0x56, 0xff0000, 0xff00, 0xff, 0) == 0x123456,
         "an 8-bit pixel of a 24-bit visual");
    PASS(MBXEmbedPixel(0x12, 0x34, 0x56, 0xff0000, 0xff00, 0xff, 0xff000000) == 0xff123456,
         "a 32-bit visual's alpha is opaque");
    PASS(MBXEmbedPixel(0xff, 0xff, 0xff, 0xf800, 0x7e0, 0x1f, 0) == 0xffff,
         "white in a 16-bit visual fills every channel");
    PASS(MBXEmbedPixel(0x00, 0x80, 0x00, 0xf800, 0x7e0, 0x1f, 0) == (32U << 5),
         "a channel is scaled to its width");
    uint8_t rgba[2 * 2 * 4] = {1, 2, 3, 255, 4, 5, 6, 255, 7, 8, 9, 255, 10, 11, 12, 255};
    NSData *source = [NSData dataWithBytes:rgba length:sizeof(rgba)];
    NSData *pixels = MBXEmbedBackgroundPixels(source, 2, 2, 3, 3, 0xff0000, 0xff00, 0xff, 0);
    const uint32_t *p = [pixels bytes];
    PASS([pixels length] == 9 * sizeof(uint32_t) && p[0] == 0x010203 && p[1] == 0x040506
             && p[3] == 0x070809 && p[4] == 0x0a0b0c,
         "the bar's pixels become the visual's, rows top first");
    PASS(p[2] == 0x040506 && p[6] == 0x070809 && p[8] == 0x0a0b0c,
         "a socket a pixel larger repeats the last column and row");
    PASS(MBXEmbedBackgroundPixels(source, 2, 2, 0, 3, 0xff0000, 0xff00, 0xff, 0) == nil
             && MBXEmbedBackgroundPixels(source, 3, 3, 2, 2, 0xff0000, 0xff00, 0xff, 0) == nil,
         "nothing for an empty socket or too few bytes");
    END_SET("the rules")

    pid_t xvfb = MBTestXvfbStart();
    if (xvfb == 0) {
        printf("SKIP: t_XEmbedTray's live sets need Xvfb\n");
        [pool release];
        return 0;
    }
    [NSApplication sharedApplication];
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults removePersistentDomainForName:[[NSProcessInfo processInfo] processName]];
    Display *client = XOpenDisplay(NULL);
    int screen = DefaultScreen(client);
    Window rootWindow = RootWindow(client, screen);
    char selectionName[64];
    snprintf(selectionName, sizeof(selectionName), "_NET_SYSTEM_TRAY_S%d", screen);
    Atom selection = XInternAtom(client, selectionName, False);
    XSelectInput(client, rootWindow, StructureNotifyMask);
    XSync(client, False);
    MBXEmbedTray *tray = [[MBXEmbedTray alloc] init];
    NSStatusBar *bar = [NSStatusBar systemStatusBar];

    /* A stand-in bar: the item's view goes into it as the strip puts it. */
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 600, 400, 22)
                                                   styleMask:NSBorderlessWindowMask
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    [window orderFront:nil];
    NSView *strip = [[[NSView alloc] initWithFrame:NSMakeRect(300, 0, 100, 22)] autorelease];
    [[window contentView] addSubview:strip];

    START_SET("taking the selection")
    PASS([tray start], "the tray takes the selection");
    PASS([tray ownsSelection], "and says so");
    Window owner = XGetSelectionOwner(client, selection);
    PASS(owner != None, "the selection has an owner");
    BOOL told = NO;
    XEvent event;
    XSync(client, False);
    while (XCheckTypedWindowEvent(client, rootWindow, ClientMessage, &event)) {
        told = told || (event.xclient.message_type == XInternAtom(client, "MANAGER", False)
                        && (Atom)event.xclient.data.l[1] == selection
                        && (Window)event.xclient.data.l[2] == owner);
    }
    PASS(told, "the clients were told a tray is there (MANAGER)");
    Atom type = None;
    int format = 0;
    unsigned long count = 0;
    unsigned long after = 0;
    unsigned char *data = NULL;
    XGetWindowProperty(client, owner, XInternAtom(client, "_NET_SYSTEM_TRAY_ORIENTATION", False),
                       0, 1, False, XA_CARDINAL, &type, &format, &count, &after, &data);
    PASS(count == 1 && data != NULL && *(long *)data == 0, "the icons go in a row");
    if (data != NULL) {
        XFree(data);
    }
    END_SET("taking the selection")

    Window icon = MakeIcon(client, "xembed-test");
    Settle(tray, client);
    NSStatusItem *item = [[tray statusItems] count] == 1 ? [[tray statusItems] objectAtIndex:0] : nil;
    Window socket = (Window)[tray socketWindowOf:item];

    NSView *view = nil;

    START_SET("docking")
    PASS(item != nil, "a dock request makes a status item");
    PASS([SBStatusBarItems(bar) containsObject:item], "of the system status bar");
    PASS([[item autosaveName] isEqualToString:@"Tray xembed-test"], "named after the program");
    PASS([item view] != nil && [item length] == NSVariableStatusItemLength,
         "with a view as wide as it asks for");
    NSMenu *measureMenu = [[[NSMenu alloc] initWithTitle:@""] autorelease];
    NSMenuItem *measureEntry = [[[NSMenuItem alloc] initWithTitle:@"" action:NULL keyEquivalent:@""] autorelease];
    CGFloat side = MAX(16.0, [bar thickness] - 4.0);
    [measureEntry setImage:[[[NSImage alloc] initWithSize:NSMakeSize(side, side)] autorelease]];
    [measureMenu addItem:measureEntry];
    NSMenuView *measure = [[[NSMenuView alloc] initWithFrame:NSMakeRect(0, 0, 1000, 30)] autorelease];
    [measure setHorizontal:YES];
    [measure setMenu:measureMenu];
    [measure sizeToFit];
    PASS(NSWidth([[item view] frame]) == ceil(NSWidth([measure rectOfItemAtIndex:0]))
             && NSWidth([[item view] frame]) > side,
         "as wide as the theme makes an item showing only an icon: the bar's spacing");
    [measure setMenu:nil];
    PASS([tray clientWindowOf:item] == icon, "holding the docked window");
    PASS(ParentOf(client, icon) == socket && socket != None, "which sits in the tray's socket");
    PASS(ToldEmbedded(client, icon, socket), "and was told so (XEMBED_EMBEDDED_NOTIFY)");
    PASS(!Showing(client, socket), "nothing shows before the item is on the bar");
    RequestDock(client, icon);
    Settle(tray, client);
    PASS([[tray statusItems] count] == 1, "a window docked again is still one item");
    END_SET("docking")

    START_SET("on the bar")
    view = [item view];
    [view setFrame:NSMakeRect(10, 0, 26, 22)];
    [strip addSubview:view];
    [window display];
    Settle(tray, client);
    Window barWindow = (Window)(uintptr_t)[GSServerForWindow(window) windowDevice:(int)[window windowNumber]];
    PASS(ParentOf(client, socket) == barWindow, "the socket is in the bar's window");
    CGFloat scale = NSHeight(GeometryOf(client, barWindow)) / 22.0;
    NSRect expected = MBXEmbedSocketRect(NSMakeRect(314, 2, 18, 18), 22, 1.0);
    expected = NSMakeRect(NSMinX(expected) * scale, NSMinY(expected) * scale,
                          NSWidth(expected) * scale, NSHeight(expected) * scale);
    PASS(Same(GeometryOf(client, socket), expected), "over the item's square");
    PASS(Showing(client, socket) && Showing(client, icon), "showing the program's window");
    NSRect inside = GeometryOf(client, icon);
    PASS(NSMinX(inside) == 0 && NSMinY(inside) == 0 && NSWidth(inside) == NSWidth(expected)
             && NSHeight(inside) == NSHeight(expected),
         "which fills the socket");
    XResizeWindow(client, icon, 50, 50);
    Settle(tray, client);
    PASS(NSWidth(GeometryOf(client, icon)) == NSWidth(expected),
         "a program that sizes its window gets the socket's size back");
    [view setFrame:NSMakeRect(40, 0, 26, 22)];
    [window display];
    Settle(tray, client);
    PASS(NSMinX(GeometryOf(client, socket)) == NSMinX(expected) + 30 * scale,
         "the socket follows the item when it moves");

    /* The socket's background is the bar's: a window of ParentRelative
       background shows it. */
    XSetWindowBackgroundPixmap(client, icon, ParentRelative);
    XClearWindow(client, icon);
    XSync(client, False);
    XImage *shot = XGetImage(client, icon, 2, 2, 1, 1, AllPlanes, ZPixmap);
    unsigned long white = WhitePixel(client, screen);
    PASS(shot != NULL && XGetPixel(shot, 0, 0) != white,
         "the socket's background is what the bar drew there");
    if (shot != NULL) {
        XDestroyImage(shot);
    }

    [view removeFromSuperview];
    [strip addSubview:view];
    Settle(tray, client);
    PASS(Showing(client, socket), "taken off and put back in one pass, it stays (no blink)");
    [view removeFromSuperview];
    Settle(tray, client);
    PASS(!Showing(client, socket), "off the bar (folded away), the socket goes");
    [strip addSubview:view];
    [window display];
    Settle(tray, client);
    PASS(Showing(client, socket), "and comes back with the item");
    END_SET("on the bar")

    START_SET("hiding and showing")
    SetInfo(client, icon, 0);
    Settle(tray, client);
    PASS([item length] == 0.0, "a program that hides its icon takes no room");
    PASS(!Showing(client, socket) && !Showing(client, icon), "and nothing of it shows");
    SetInfo(client, icon, 1);
    [window display];
    Settle(tray, client);
    PASS([item length] == NSVariableStatusItemLength, "shown again, it has its room back");
    PASS(Showing(client, socket) && Showing(client, icon), "and shows");
    END_SET("hiding and showing")

    START_SET("the program ends")
    XDestroyWindow(client, icon);
    Settle(tray, client);
    PASS([[tray statusItems] count] == 0, "its item leaves the bar");
    PASS(![SBStatusBarItems(bar) containsObject:item], "and the status bar");
    PASS([view superview] == nil, "its view off the strip");
    XWindowAttributes gone;
    PASS(!XGetWindowAttributes(client, socket, &gone), "the socket is gone too");
    END_SET("the program ends")

    START_SET("another tray takes over")
    Window kept = MakeIcon(client, "xembed-kept");
    Settle(tray, client);
    PASS([[tray statusItems] count] == 1, "an icon is docked");
    Window other = XCreateSimpleWindow(client, rootWindow, 0, 0, 1, 1, 0, 0, 0);
    XSetSelectionOwner(client, selection, other, CurrentTime);
    Settle(tray, client);
    PASS(![tray ownsSelection], "the tray knows it lost the selection");
    PASS([[tray statusItems] count] == 0, "its icons leave the bar");
    PASS(ParentOf(client, kept) == rootWindow && !Showing(client, kept),
         "and go back to the root, hidden, for the other tray");
    MakeIcon(client, "xembed-late");
    Settle(tray, client);
    PASS([[tray statusItems] count] == 0, "a dock request for the other tray is not taken");
    XSetSelectionOwner(client, selection, None, CurrentTime);
    XDestroyWindow(client, other);
    XSync(client, False);
    END_SET("another tray takes over")

    START_SET("stopping")
    [tray stop];
    MBXEmbedTray *again = [[MBXEmbedTray alloc] init];
    PASS([again start], "a tray started again takes the selection");
    Window last = MakeIcon(client, "xembed-last");
    Settle(again, client);
    PASS([[again statusItems] count] == 1, "and docks");
    [again stop];
    XSync(client, False);
    PASS(XGetSelectionOwner(client, selection) == None, "stopped, it gives up the selection");
    PASS(ParentOf(client, last) == rootWindow && !Showing(client, last),
         "and its icons go back to the root, hidden");
    PASS(![SBStatusBarItems(bar) containsObject:[[again statusItems] lastObject]]
             && [[again statusItems] count] == 0,
         "and leave the bar");
    [again release];
    END_SET("stopping")

    [tray release];
    [window close];
    XCloseDisplay(client);
    MBTestXvfbStop(xvfb);
    [pool release];
    return 0;
}
