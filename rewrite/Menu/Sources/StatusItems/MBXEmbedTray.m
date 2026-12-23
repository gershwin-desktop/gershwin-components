/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBXEmbedTray.h"
#import "MBXEmbedTrayModel.h"
#import "StatusBarHost.h"
/* GSDisplayServer.h declares a few methods without a return type. */
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wmissing-method-return-type"
#import <GNUstepGUI/GSDisplayServer.h>
#pragma clang diagnostic pop
#include <X11/Xatom.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>

@class MBXEmbedIconView;

/* One docked icon: the program's window, the socket it sits in, and its
   status item. */
@interface MBXEmbedIcon : NSObject
@property (nonatomic, assign) Window client;
@property (nonatomic, assign) Window socket;
/* The window the socket sits in now (the root until the item's view is
   on the bar). */
@property (nonatomic, assign) Window parent;
@property (nonatomic, assign) BOOL socketMapped;
@property (nonatomic, assign) NSRect socketRect;
/* What the program asked for (_XEMBED_INFO). */
@property (nonatomic, assign) BOOL shown;
@property (nonatomic, strong) NSStatusItem *statusItem;
@property (nonatomic, strong) MBXEmbedIconView *view;
/* The bar's pixels under the socket that its background was made of. */
@property (nonatomic, strong) NSData *background;
@end

@implementation MBXEmbedIcon
@end

@interface MBXEmbedTray ()
- (void)iconViewChanged:(MBXEmbedIconView *)view;
- (void)iconViewDrew:(MBXEmbedIconView *)view;
@end

/* The item's view: room for the icon on the bar.  It draws nothing; the
   program's window over it does. */
@interface MBXEmbedIconView : NSView
@property (nonatomic, weak) MBXEmbedTray *tray;
@property (nonatomic, weak) MBXEmbedIcon *icon;
@end

@implementation MBXEmbedIconView

- (BOOL)isOpaque
{
    return NO;
}

/* The bar draws here whenever the item moved or the bar's look changed:
   the socket follows then, with what was drawn under it. */
- (void)drawRect:(NSRect)dirtyRect
{
    [_tray iconViewDrew:self];
}

- (void)viewDidMoveToWindow
{
    [super viewDidMoveToWindow];
    [_tray iconViewChanged:self];
}

- (void)setFrame:(NSRect)frame
{
    [super setFrame:frame];
    [_tray iconViewChanged:self];
}

@end

@interface MBXEmbedTray () <RunLoopEvents>
@end

@implementation MBXEmbedTray
{
    Display *_display;
    Window _root;
    Window _owner;
    Atom _selection;
    Atom _opcode;
    Atom _manager;
    Atom _xembed;
    Atom _xembedInfo;
    Time _ownedSince;
    /* Icons by client window, and their order of docking. */
    NSMutableDictionary *_icons;
    NSMutableArray *_order;
    BOOL _readScheduled;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        _runLoopModes = @[ NSDefaultRunLoopMode ];
        _icons = [NSMutableDictionary dictionary];
        _order = [NSMutableArray array];
    }
    return self;
}

- (void)dealloc
{
    [self stop];
}

#pragma mark - The selection

/* A timestamp of the server's, for the selection: the time of a property
   change on the owner window (ICCCM: never CurrentTime). */
- (Time)serverTime
{
    XChangeProperty(_display, _owner, XA_WM_CLASS, XA_STRING, 8, PropModeAppend, NULL, 0);
    XEvent event;
    XWindowEvent(_display, _owner, PropertyChangeMask, &event);
    return event.xproperty.time;
}

- (BOOL)start
{
    if (_display != NULL) {
        return _ownsSelection;
    }
    _display = XOpenDisplay(NULL);
    if (_display == NULL) {
        return NO;
    }
    int screen = DefaultScreen(_display);
    _root = RootWindow(_display, screen);
    char name[64];
    snprintf(name, sizeof(name), "_NET_SYSTEM_TRAY_S%d", screen);
    _selection = XInternAtom(_display, name, False);
    _opcode = XInternAtom(_display, "_NET_SYSTEM_TRAY_OPCODE", False);
    _manager = XInternAtom(_display, "MANAGER", False);
    _xembed = XInternAtom(_display, "_XEMBED", False);
    _xembedInfo = XInternAtom(_display, "_XEMBED_INFO", False);

    _owner = XCreateSimpleWindow(_display, _root, -1, -1, 1, 1, 0, 0, 0);
    XSelectInput(_display, _owner, PropertyChangeMask | StructureNotifyMask);
    /* The icons go in a row, drawn in the screen's own visual. */
    long orientation = 0;
    XChangeProperty(_display, _owner, XInternAtom(_display, "_NET_SYSTEM_TRAY_ORIENTATION", False),
                    XA_CARDINAL, 32, PropModeReplace, (unsigned char *)&orientation, 1);
    long visual = (long)XVisualIDFromVisual(DefaultVisual(_display, screen));
    XChangeProperty(_display, _owner, XInternAtom(_display, "_NET_SYSTEM_TRAY_VISUAL", False),
                    XA_VISUALID, 32, PropModeReplace, (unsigned char *)&visual, 1);

    _ownedSince = [self serverTime];
    XSetSelectionOwner(_display, _selection, _owner, _ownedSince);
    _ownsSelection = XGetSelectionOwner(_display, _selection) == _owner;
    if (_ownsSelection) {
        XEvent event;
        memset(&event, 0, sizeof(event));
        event.xclient.type = ClientMessage;
        event.xclient.window = _root;
        event.xclient.message_type = _manager;
        event.xclient.format = 32;
        event.xclient.data.l[0] = (long)_ownedSince;
        event.xclient.data.l[1] = (long)_selection;
        event.xclient.data.l[2] = (long)_owner;
        XSendEvent(_display, _root, False, StructureNotifyMask, &event);
    }
    XFlush(_display);

    NSRunLoop *loop = [NSRunLoop currentRunLoop];
    for (NSString *mode in _runLoopModes) {
        [loop addEvent:(void *)(uintptr_t)ConnectionNumber(_display) type:ET_RDESC watcher:self
               forMode:mode];
    }
    [self readEvents];
    return _ownsSelection;
}

- (void)stop
{
    if (_display == NULL) {
        return;
    }
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    for (NSNumber *key in [_order copy]) {
        [self undock:_icons[key] giveBack:YES];
    }
    if (_ownsSelection) {
        XSetSelectionOwner(_display, _selection, None, _ownedSince);
        _ownsSelection = NO;
    }
    XDestroyWindow(_display, _owner);
    XSync(_display, False);
    NSRunLoop *loop = [NSRunLoop currentRunLoop];
    for (NSString *mode in _runLoopModes) {
        [loop removeEvent:(void *)(uintptr_t)ConnectionNumber(_display) type:ET_RDESC
                  forMode:mode all:YES];
    }
    XCloseDisplay(_display);
    _display = NULL;
}

/* Another tray took the selection: its clients go to it, so ours are
   given back to the root for it to dock. */
- (void)lostSelection
{
    _ownsSelection = NO;
    for (NSNumber *key in [_order copy]) {
        [self undock:_icons[key] giveBack:YES];
    }
}

#pragma mark - Reading the connection

- (void)receivedEvent:(void *)data type:(RunLoopEventType)type extra:(void *)extra
              forMode:(NSString *)mode
{
    [self readEvents];
}

- (void)readEvents
{
    _readScheduled = NO;
    if (_display == NULL) {
        return;
    }
    while (_display != NULL && XPending(_display) > 0) {
        XEvent event;
        XNextEvent(_display, &event);
        [self handleEvent:&event];
    }
}

/* A request that waited for its reply may have queued events behind it,
   which the run loop no longer sees on the descriptor. */
- (void)readQueuedEventsSoon
{
    if (_display != NULL && XQLength(_display) > 0 && !_readScheduled) {
        _readScheduled = YES;
        [self performSelector:@selector(readEvents) withObject:nil afterDelay:0.0
                      inModes:_runLoopModes];
    }
}

- (MBXEmbedIcon *)iconOfClient:(Window)window
{
    return _icons[@((unsigned long)window)];
}

- (void)handleEvent:(XEvent *)event
{
    switch (event->type) {
    case ClientMessage:
        if (event->xclient.window == _owner && event->xclient.message_type == _opcode
            && event->xclient.format == 32 && _ownsSelection) {
            Window window = (Window)MBXEmbedDockedWindow(event->xclient.data.l);
            if (window != None) {
                [self dock:window];
            }
        }
        break;
    case SelectionClear:
        if (event->xselectionclear.selection == _selection
            && event->xselectionclear.window == _owner) {
            [self lostSelection];
        }
        break;
    case DestroyNotify: {
        MBXEmbedIcon *icon = [self iconOfClient:event->xdestroywindow.window];
        if (icon != nil) {
            [self undock:icon giveBack:NO];
        }
        break;
    }
    case ReparentNotify: {
        /* The program took its window out of the socket itself. */
        MBXEmbedIcon *icon = [self iconOfClient:event->xreparent.window];
        if (icon != nil && event->xreparent.parent != icon.socket) {
            [self undock:icon giveBack:NO];
        }
        break;
    }
    case PropertyNotify: {
        MBXEmbedIcon *icon = [self iconOfClient:event->xproperty.window];
        if (icon != nil && event->xproperty.atom == _xembedInfo) {
            [self readInfoOf:icon];
        }
        break;
    }
    case ConfigureNotify: {
        /* A program that sizes its window itself is given the socket's
           size back, once per change it makes. */
        MBXEmbedIcon *icon = [self iconOfClient:event->xconfigure.window];
        if (icon != nil && event->xconfigure.window == icon.client
            && (event->xconfigure.x != 0 || event->xconfigure.y != 0
                || event->xconfigure.width != (int)NSWidth(icon.socketRect)
                || event->xconfigure.height != (int)NSHeight(icon.socketRect))) {
            XMoveResizeWindow(_display, icon.client, 0, 0, (unsigned)NSWidth(icon.socketRect),
                              (unsigned)NSHeight(icon.socketRect));
            XFlush(_display);
        }
        break;
    }
    default:
        break;
    }
}

#pragma mark - Docking

- (BOOL)readShownOf:(Window)window
{
    Atom type = None;
    int format = 0;
    unsigned long count = 0;
    unsigned long after = 0;
    unsigned char *data = NULL;
    BOOL shown = YES;
    if (XGetWindowProperty(_display, window, _xembedInfo, 0, 2, False, AnyPropertyType, &type,
                           &format, &count, &after, &data) == Success
        && data != NULL && format == 32) {
        shown = MBXEmbedInfoShown((unsigned long *)data, count);
    }
    if (data != NULL) {
        XFree(data);
    }
    return shown;
}

- (void)readInfoOf:(MBXEmbedIcon *)icon
{
    BOOL shown = [self readShownOf:icon.client];
    if (shown == icon.shown) {
        return;
    }
    icon.shown = shown;
    if (shown) {
        XMapWindow(_display, icon.client);
    } else {
        XUnmapWindow(_display, icon.client);
    }
    /* A hidden icon takes no room; its saved visibility stays the
       person's. */
    [icon.statusItem setLength:shown ? NSVariableStatusItemLength : 0.0];
    [self place:icon];
}

- (NSString *)nameForClient:(Window)window
{
    NSString *instance = nil;
    NSString *className = nil;
    NSString *title = nil;
    XClassHint hint = {NULL, NULL};
    if (XGetClassHint(_display, window, &hint)) {
        instance = hint.res_name != NULL ? [NSString stringWithUTF8String:hint.res_name] : nil;
        className = hint.res_class != NULL ? [NSString stringWithUTF8String:hint.res_class] : nil;
        XFree(hint.res_name);
        XFree(hint.res_class);
    }
    char *text = NULL;
    if (XFetchName(_display, window, &text) && text != NULL) {
        title = [NSString stringWithUTF8String:text];
        XFree(text);
    }
    NSMutableArray *taken = [NSMutableArray array];
    for (NSStatusItem *item in SBStatusBarItems([NSStatusBar systemStatusBar])) {
        [taken addObject:SBStatusItemSavedName(item)];
    }
    return MBXEmbedItemName(instance, className, title, taken);
}

/* The icon's side on the bar in points: as the tray's other icons. */
- (CGFloat)iconSide
{
    return MAX(16.0, [[NSStatusBar systemStatusBar] thickness] - 4.0);
}

/* How wide the item is: as wide as the theme makes an item of the bar
   that shows only an icon of that side, so a tray icon has the room and
   the spacing of the bar's other icons.  A view item is as wide as its
   view, as on any status bar; the room is the view's. */
- (CGFloat)itemWidthForSide:(CGFloat)side
{
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
    NSMenuItem *entry = [[NSMenuItem alloc] initWithTitle:@"" action:NULL keyEquivalent:@""];
    [entry setImage:[[NSImage alloc] initWithSize:NSMakeSize(side, side)]];
    [menu addItem:entry];
    NSMenuView *measure = [[NSMenuView alloc] initWithFrame:NSMakeRect(0, 0, 1000, side + 4.0)];
    [measure setHorizontal:YES];
    [measure setMenu:menu];
    [measure sizeToFit];
    CGFloat width = NSWidth([measure rectOfItemAtIndex:0]);
    [measure setMenu:nil];
    return MAX(side, ceil(width));
}

- (void)dock:(Window)window
{
    if ([self iconOfClient:window] != nil) {
        return;
    }
    XWindowAttributes attributes;
    if (!XGetWindowAttributes(_display, window, &attributes)) {
        /* Gone before it could be docked. */
        return;
    }
    XSelectInput(_display, window, StructureNotifyMask | PropertyChangeMask);

    MBXEmbedIcon *icon = [[MBXEmbedIcon alloc] init];
    icon.client = window;
    icon.shown = [self readShownOf:window];
    /* The socket waits at the root, unmapped, until the item's view is on
       the bar; it is in the screen's visual, as the tray told the
       clients. */
    XSetWindowAttributes set;
    memset(&set, 0, sizeof(set));
    set.override_redirect = True;
    set.background_pixmap = None;
    icon.socket = XCreateWindow(_display, _root, 0, 0, 1, 1, 0, CopyFromParent, InputOutput,
                                CopyFromParent, CWOverrideRedirect | CWBackPixmap, &set);
    icon.parent = _root;
    icon.socketRect = NSMakeRect(0, 0, 1, 1);
    /* Given back to the root if Menu ends without doing so itself. */
    XAddToSaveSet(_display, window);
    XReparentWindow(_display, window, icon.socket, 0, 0);
    if (icon.shown) {
        XMapWindow(_display, window);
    }
    XEvent notify;
    memset(&notify, 0, sizeof(notify));
    notify.xclient.type = ClientMessage;
    notify.xclient.window = window;
    notify.xclient.message_type = _xembed;
    notify.xclient.format = 32;
    notify.xclient.data.l[0] = CurrentTime;
    notify.xclient.data.l[1] = MBXEmbedEmbeddedNotify;
    notify.xclient.data.l[3] = (long)icon.socket;
    notify.xclient.data.l[4] = MBXEmbedProtocolVersion;
    XSendEvent(_display, window, False, NoEventMask, &notify);
    XFlush(_display);

    NSStatusItem *item = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
    /* Named before anything else, so its saved place and visibility are
       found at once. */
    [item setAutosaveName:[self nameForClient:window]];
    [item setTarget:self];
    [item setAction:@selector(iconChosen:)];
    if (!icon.shown) {
        [item setLength:0.0];
    }
    CGFloat side = [self iconSide];
    MBXEmbedIconView *view = [[MBXEmbedIconView alloc]
        initWithFrame:NSMakeRect(0, 0, [self itemWidthForSide:side], side)];
    view.icon = icon;
    view.tray = self;
    icon.view = view;
    icon.statusItem = item;
    _icons[@((unsigned long)window)] = icon;
    [_order addObject:@((unsigned long)window)];
    [item setView:view];
    [self readQueuedEventsSoon];
}

/* giveBack: the window still lives, and goes back to the root, hidden,
   for the next tray to dock (another tray took over, or Menu quits). */
- (void)undock:(MBXEmbedIcon *)icon giveBack:(BOOL)giveBack
{
    if (icon == nil) {
        return;
    }
    NSNumber *key = @((unsigned long)icon.client);
    [_icons removeObjectForKey:key];
    [_order removeObject:key];
    if (giveBack) {
        XSelectInput(_display, icon.client, NoEventMask);
        XUnmapWindow(_display, icon.client);
        XReparentWindow(_display, icon.client, _root, 0, 0);
        XRemoveFromSaveSet(_display, icon.client);
    }
    XDestroyWindow(_display, icon.socket);
    XFlush(_display);
    icon.view.icon = nil;
    icon.view.tray = nil;
    [icon.view removeFromSuperview];
    [[NSStatusBar systemStatusBar] removeStatusItem:icon.statusItem];
    icon.statusItem = nil;
    icon.view = nil;
}

#pragma mark - The socket on the bar

- (Window)xWindowOf:(NSWindow *)window
{
    GSDisplayServer *server = GSServerForWindow(window);
    int number = (int)[window windowNumber];
    if (server == nil || number <= 0) {
        return None;
    }
    return (Window)(uintptr_t)[server windowDevice:number];
}

/* Puts the socket over the item's square, or takes it off the bar when
   the item is not shown there. */
- (void)place:(MBXEmbedIcon *)icon
{
    if (_display == NULL || icon == nil) {
        return;
    }
    MBXEmbedIconView *view = icon.view;
    NSWindow *window = [view window];
    Window parent = window != nil ? [self xWindowOf:window] : None;
    NSRect square = MBXEmbedIconSquare([view bounds], [self iconSide]);
    BOOL onBar = parent != None && icon.shown && !NSIsEmptyRect([view visibleRect])
        && NSWidth([view bounds]) >= NSWidth(square);
    if (!onBar) {
        if (icon.socketMapped) {
            XUnmapWindow(_display, icon.socket);
            icon.socketMapped = NO;
            XFlush(_display);
        }
        return;
    }
    /* The window's base coordinates are points or device pixels as the
       toolkit keeps them; the X window's height tells which. */
    NSView *content = [window contentView];
    CGFloat baseHeight = NSHeight([content convertRect:[content bounds] toView:nil]);
    Window root = None;
    int x = 0;
    int y = 0;
    unsigned width = 0;
    unsigned height = 0;
    unsigned border = 0;
    unsigned depth = 0;
    if (baseHeight <= 0.0
        || !XGetGeometry(_display, parent, &root, &x, &y, &width, &height, &border, &depth)) {
        return;
    }
    NSRect rect = MBXEmbedSocketRect([view convertRect:square toView:nil], baseHeight,
                                     (CGFloat)height / baseHeight);
    if (parent != icon.parent) {
        XReparentWindow(_display, icon.socket, parent, (int)NSMinX(rect), (int)NSMinY(rect));
        icon.parent = parent;
        icon.socketRect = NSZeroRect;
    }
    if (!NSEqualRects(rect, icon.socketRect)) {
        BOOL resized = !NSEqualSizes(rect.size, icon.socketRect.size);
        icon.socketRect = rect;
        XMoveResizeWindow(_display, icon.socket, (int)NSMinX(rect), (int)NSMinY(rect),
                          (unsigned)NSWidth(rect), (unsigned)NSHeight(rect));
        if (resized) {
            XMoveResizeWindow(_display, icon.client, 0, 0, (unsigned)NSWidth(rect),
                              (unsigned)NSHeight(rect));
        }
    }
    if (!icon.socketMapped) {
        XMapRaised(_display, icon.socket);
        icon.socketMapped = YES;
    }
    XFlush(_display);
}

/* The view left the bar: the strip is built again by taking its views
   off and putting them back in the same pass, so the socket is taken off
   only if the view is still away after it, and an icon never blinks. */
- (void)iconViewChanged:(MBXEmbedIconView *)view
{
    MBXEmbedIcon *icon = view.icon;
    if (icon == nil) {
        return;
    }
    if ([view window] == nil) {
        [self performSelector:@selector(placeLater:) withObject:icon afterDelay:0.0
                      inModes:_runLoopModes];
        return;
    }
    [self place:icon];
}

- (void)placeLater:(MBXEmbedIcon *)icon
{
    if (icon.view != nil) {
        [self place:icon];
    }
}

/* Called while the view is focused, after the bar drew under it. */
- (void)iconViewDrew:(MBXEmbedIconView *)view
{
    MBXEmbedIcon *icon = view.icon;
    if (icon == nil || _display == NULL) {
        return;
    }
    [self place:icon];
    if (!icon.socketMapped) {
        return;
    }
    NSRect square = MBXEmbedIconSquare([view bounds], [self iconSide]);
    NSDictionary *read = [[NSGraphicsContext currentContext] GSReadRect:square];
    NSData *rgba = read[@"Data"];
    NSSize size = [read[@"Size"] sizeValue];
    if (rgba == nil || [rgba isEqualToData:icon.background]) {
        return;
    }
    icon.background = rgba;
    [self setBackgroundOf:icon from:rgba width:(NSUInteger)size.width
                   height:(NSUInteger)size.height];
}

/* The socket's background becomes what the bar shows under it; an icon
   drawn on its parent's background (ParentRelative) is drawn again on
   it. */
- (void)setBackgroundOf:(MBXEmbedIcon *)icon from:(NSData *)rgba width:(NSUInteger)sourceWidth
                 height:(NSUInteger)sourceHeight
{
    int screen = DefaultScreen(_display);
    Visual *visual = DefaultVisual(_display, screen);
    int depth = DefaultDepth(_display, screen);
    if (visual->class != TrueColor || (depth != 24 && depth != 32)) {
        return;
    }
    NSUInteger width = (NSUInteger)NSWidth(icon.socketRect);
    NSUInteger height = (NSUInteger)NSHeight(icon.socketRect);
    unsigned long alpha = depth == 32
        ? ~(visual->red_mask | visual->green_mask | visual->blue_mask) & 0xffffffffUL : 0;
    NSData *pixels = MBXEmbedBackgroundPixels(rgba, sourceWidth, sourceHeight, width, height,
                                              visual->red_mask, visual->green_mask,
                                              visual->blue_mask, alpha);
    if (pixels == nil) {
        return;
    }
    XImage *image = XCreateImage(_display, visual, (unsigned)depth, ZPixmap, 0, NULL,
                                 (unsigned)width, (unsigned)height, 32, 0);
    if (image == NULL) {
        return;
    }
    /* XImage pixels are written one by one: the server's byte order and
       row padding are Xlib's to know. */
    image->data = malloc((size_t)image->bytes_per_line * height);
    if (image->data == NULL) {
        XDestroyImage(image);
        return;
    }
    const uint32_t *values = [pixels bytes];
    for (NSUInteger y = 0; y < height; y++) {
        for (NSUInteger x = 0; x < width; x++) {
            XPutPixel(image, (int)x, (int)y, values[y * width + x]);
        }
    }
    Pixmap pixmap = XCreatePixmap(_display, icon.socket, (unsigned)width, (unsigned)height,
                                  (unsigned)depth);
    GC gc = XCreateGC(_display, pixmap, 0, NULL);
    XPutImage(_display, pixmap, gc, image, 0, 0, 0, 0, (unsigned)width, (unsigned)height);
    XFreeGC(_display, gc);
    XDestroyImage(image);
    XSetWindowBackgroundPixmap(_display, icon.socket, pixmap);
    XFreePixmap(_display, pixmap);
    XClearWindow(_display, icon.socket);
    XClearArea(_display, icon.client, 0, 0, 0, 0, True);
    XFlush(_display);
}

#pragma mark - Choosing an icon

/* Chosen from the overflow menu, or clicked beside its icon: the
   program gets a click of the left button on its icon. */
- (void)iconChosen:(id)sender
{
    NSStatusItem *item = [sender isKindOfClass:[NSStatusItem class]] ? sender : nil;
    for (NSNumber *key in _order) {
        MBXEmbedIcon *icon = _icons[key];
        if (item == nil || icon.statusItem == item) {
            [self click:icon];
            return;
        }
    }
}

- (void)click:(MBXEmbedIcon *)icon
{
    int x = (int)NSWidth(icon.socketRect) / 2;
    int y = (int)NSHeight(icon.socketRect) / 2;
    int rootX = 0;
    int rootY = 0;
    Window child = None;
    XTranslateCoordinates(_display, icon.client, _root, x, y, &rootX, &rootY, &child);
    for (int type = ButtonPress; type <= ButtonRelease; type++) {
        XEvent event;
        memset(&event, 0, sizeof(event));
        event.xbutton.type = type;
        event.xbutton.window = icon.client;
        event.xbutton.root = _root;
        event.xbutton.subwindow = None;
        event.xbutton.time = CurrentTime;
        event.xbutton.x = x;
        event.xbutton.y = y;
        event.xbutton.x_root = rootX;
        event.xbutton.y_root = rootY;
        event.xbutton.button = Button1;
        event.xbutton.state = type == ButtonRelease ? Button1Mask : 0;
        event.xbutton.same_screen = True;
        XSendEvent(_display, icon.client, True,
                   type == ButtonPress ? ButtonPressMask : ButtonReleaseMask, &event);
    }
    XFlush(_display);
    [self readQueuedEventsSoon];
}

#pragma mark - What is docked

- (NSArray *)statusItems
{
    NSMutableArray *items = [NSMutableArray array];
    for (NSNumber *key in _order) {
        [items addObject:[_icons[key] statusItem]];
    }
    return items;
}

- (MBXEmbedIcon *)iconOfItem:(NSStatusItem *)item
{
    for (NSNumber *key in _order) {
        if ([_icons[key] statusItem] == item) {
            return _icons[key];
        }
    }
    return nil;
}

- (unsigned long)clientWindowOf:(NSStatusItem *)item
{
    return [self iconOfItem:item].client;
}

- (unsigned long)socketWindowOf:(NSStatusItem *)item
{
    return [self iconOfItem:item].socket;
}

@end
