/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBXThread.h"
#import "MBXFocus.h"
#import "MBXErrorTrap.h"
#include <X11/Xatom.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <unistd.h>

/* How far a dialog's owners are followed (Q044). */
static const int MBXOwnerDepth = 4;

/* At most this many further descriptors are waited on. */
enum { MBXDevicesMax = 16 };

/* Menu's crash handler gives a thread an alternate signal stack, so a stack
   overflow on it is reported (S38); weak, since tools and the other Menu
   that load this code have none. */
extern void MBCrashHandlerPrepareThread(void) __attribute__((weak));

@implementation MBFocusReport

- (instancetype)initWithWindow:(unsigned long)window record:(NSDictionary *)record
                        owners:(NSArray *)owners activeApplication:(pid_t)application
                keyboardWindow:(unsigned long)keyboard
{
    self = [super init];
    if (self) {
        _window = window;
        _record = [record copy];
        _owners = [owners copy] ?: @[];
        _activeApplication = application;
        _keyboardWindow = keyboard;
    }
    return self;
}

@end

static BOOL MakePipe(int fds[2])
{
    if (pipe(fds) != 0) {
        return NO;
    }
    for (int i = 0; i < 2; i++) {
        fcntl(fds[i], F_SETFL, fcntl(fds[i], F_GETFL) | O_NONBLOCK);
        fcntl(fds[i], F_SETFD, FD_CLOEXEC);
    }
    return YES;
}

static void DrainPipe(int fd)
{
    char buffer[64];
    while (read(fd, buffer, sizeof(buffer)) > 0) {
    }
}

@interface MBXThread () <RunLoopEvents>
@end

@implementation MBXThread
{
    __weak id<MBXThreadDelegate> _delegate;
    Display *_display;
    Window _root;
    Atom _activeWindowAtom;
    Atom _activeApplicationAtom;
    /* Wakes the X thread out of poll(). */
    int _wake[2];
    /* Wakes the main run loop. */
    int _toMain[2];
    NSMutableArray *_commands;
    NSMutableArray *_mainBlocks;
    NSCondition *_done;
    BOOL _stopping;
    BOOL _finished;
    /* A focus report was posted; signalled through _firstReport. */
    NSCondition *_firstReport;
    BOOL _reported;
    /* Only the X thread touches these. */
    BOOL _dirty;
    MBXFocusFilter _filter;
    /* _NET_ACTIVE_WINDOW as read, before the checks that may report it as
       none, and an active window waited for to become viewable. */
    Window _rawActive;
    Window _unviewableActive;
    NSMutableSet *_watched;
    /* The windows whose DestroyNotify was seen (S39). */
    NSMutableSet *_destroyed;
    /* Further descriptors the thread waits on (the power key's input
       devices); only the X thread touches them once it runs. */
    NSMutableArray *_devices;
    BOOL (^_deviceHandler)(int fd, short revents);
}

- (instancetype)initWithDelegate:(id<MBXThreadDelegate>)delegate
{
    self = [super init];
    if (self) {
        _delegate = delegate;
        _commands = [NSMutableArray array];
        _mainBlocks = [NSMutableArray array];
        _done = [[NSCondition alloc] init];
        _firstReport = [[NSCondition alloc] init];
        _watched = [NSMutableSet set];
        _destroyed = [NSMutableSet set];
        _wake[0] = _wake[1] = _toMain[0] = _toMain[1] = -1;
    }
    return self;
}

- (void)watchDescriptors:(NSArray *)descriptors
                 handler:(BOOL (^)(int fd, short revents))handler
{
    _devices = [descriptors mutableCopy];
    _deviceHandler = [handler copy];
}

- (NSArray *)mainModes
{
    return [self.runLoopModes count] > 0 ? self.runLoopModes : @[ NSDefaultRunLoopMode ];
}

- (BOOL)start
{
    _display = XOpenDisplay(NULL);
    if (_display == NULL) {
        return NO;
    }
    if (!MakePipe(_wake) || !MakePipe(_toMain)) {
        XCloseDisplay(_display);
        _display = NULL;
        return NO;
    }
    /* After the backend's connection, so its handler is the one chained. */
    MBXErrorTrapInstall(_display);
    _root = DefaultRootWindow(_display);
    _activeWindowAtom = XInternAtom(_display, "_NET_ACTIVE_WINDOW", False);
    _activeApplicationAtom = XInternAtom(_display, "_ACTIVE_APPLICATION", False);
    NSRunLoop *loop = [NSRunLoop currentRunLoop];
    for (NSString *mode in [self mainModes]) {
        [loop addEvent:(void *)(uintptr_t)_toMain[0] type:ET_RDESC watcher:self forMode:mode];
    }
    _dirty = YES;
    [NSThread detachNewThreadSelector:@selector(run) toTarget:self withObject:nil];
    return YES;
}

- (void)stop
{
    if (_display == NULL) {
        return;
    }
    [_done lock];
    _stopping = YES;
    [_done unlock];
    (void)write(_wake[1], "s", 1);
    [_done lock];
    while (!_finished) {
        [_done wait];
    }
    [_done unlock];
    NSRunLoop *loop = [NSRunLoop currentRunLoop];
    for (NSString *mode in [self mainModes]) {
        [loop removeEvent:(void *)(uintptr_t)_toMain[0] type:ET_RDESC forMode:mode all:YES];
    }
    for (int i = 0; i < 2; i++) {
        close(_wake[i]);
        close(_toMain[i]);
    }
    _display = NULL;
}

- (void)perform:(void (^)(Display *display))command
{
    @synchronized (_commands) {
        [_commands addObject:[command copy]];
    }
    (void)write(_wake[1], "c", 1);
}

- (void)postToMain:(void (^)(void))block
{
    BOOL first;
    @synchronized (_mainBlocks) {
        first = [_mainBlocks count] == 0;
        [_mainBlocks addObject:[block copy]];
    }
    if (first) {
        (void)write(_toMain[1], "e", 1);
    }
}

- (void)runMainBlocks
{
    DrainPipe(_toMain[0]);
    NSArray *blocks;
    @synchronized (_mainBlocks) {
        blocks = [_mainBlocks copy];
        [_mainBlocks removeAllObjects];
    }
    for (void (^block)(void) in blocks) {
        block();
    }
}

/* The main run loop found the pipe readable. */
- (void)receivedEvent:(void *)data type:(RunLoopEventType)type extra:(void *)extra
              forMode:(NSString *)mode
{
    (void)data;
    (void)type;
    (void)extra;
    (void)mode;
    [self runMainBlocks];
}

- (BOOL)deliverFirstReportWithin:(NSTimeInterval)seconds
{
    if (_display == NULL) {
        return NO;
    }
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    [_firstReport lock];
    while (!_reported && [_firstReport waitUntilDate:end]) {
    }
    BOOL reported = _reported;
    [_firstReport unlock];
    if (reported) {
        /* The report is queued before the flag is set. */
        [self runMainBlocks];
    }
    return reported;
}

#pragma mark - The X thread

- (void)watch:(Window)window
{
    if (window == None || [_watched containsObject:@(window)]) {
        return;
    }
    XSelectInput(_display, window, StructureNotifyMask);
    [_watched addObject:@(window)];
}

- (void)reportGone:(Window)window
{
    id<MBXThreadDelegate> delegate = _delegate;
    [self postToMain:^{
        [delegate xThreadReportedWindowGone:window];
    }];
}

- (void)handleEvent:(XEvent *)event
{
    switch (event->type) {
        case PropertyNotify:
            if (event->xproperty.window == _root
                && (event->xproperty.atom == _activeWindowAtom
                    || event->xproperty.atom == _activeApplicationAtom)) {
                _dirty = YES;
            }
            break;
        case DestroyNotify: {
            Window window = event->xdestroywindow.window;
            MBXNoteDestroyed(_destroyed, window);
            if ([_watched containsObject:@(window)]) {
                [_watched removeObject:@(window)];
                [self reportGone:window];
            }
            if (window == _rawActive) {
                _dirty = YES;
            }
            break;
        }
        case UnmapNotify: {
            Window window = event->xunmap.window;
            if (window == _rawActive) {
                /* A minimized active window keeps its menus; what the
                   window manager makes active next decides. */
                _dirty = YES;
            } else if ([_watched containsObject:@(window)]) {
                [self reportGone:window];
            }
            break;
        }
        case MapNotify:
            if (event->xmap.window == _unviewableActive) {
                _dirty = YES;
            }
            break;
        case KeyPress:
        case KeyRelease:
            [_keyHandler handleKeyEvent:&event->xkey];
            break;
        case MappingNotify:
            /* Every client gets it: keycodes and modifier keys moved, so
               the grabs are made again. */
            XRefreshKeyboardMapping(&event->xmapping);
            if (event->xmapping.request != MappingPointer) {
                [_keyHandler attachDisplay:_display];
            }
            break;
        default:
            if (_otherEvents != nil) {
                _otherEvents(event);
            }
            break;
    }
}

/* The active window and program after the queue was drained: a burst of
   reports collapses into this one look without a timer (Q002, Q048). */
- (void)evaluate
{
    Display *dpy = _display;
    Window active = MBXActiveWindow(dpy);
    pid_t application = MBXActiveApplication(dpy);
    _rawActive = active;
    _unviewableActive = None;
    if (active != None) {
        XWindowAttributes attrs;
        BOOL readable = XGetWindowAttributes(dpy, active, &attrs) != 0;
        if (!readable) {
            /* The server sends an event before the reply to a later
               request, so the window's DestroyNotify, if it was destroyed,
               is in Xlib's queue now: handled first, it is known (S39). */
            while (XQLength(dpy) > 0) {
                XEvent event;
                XNextEvent(dpy, &event);
                [self handleEvent:&event];
            }
        }
        if (!MBXActiveWindowStands(_destroyed, active, readable)) {
            /* Destroyed, though the window manager has not said so yet:
               no decision until it names the next one (S39). */
            active = None;
        } else if (readable) {
            if (attrs.map_state != IsViewable) {
                /* Named active before it is mapped: looked at again when it
                   is (Q055). */
                XSelectInput(dpy, active, StructureNotifyMask);
                [_watched addObject:@(active)];
                _unviewableActive = active;
                active = None;
            } else if (!MBXIsDesktopWindow(dpy, active)
                       && !MBXIsRealApplicationWindow(dpy, active)) {
                active = None;
            }
        }
        /* Attributes that cannot be read (the window manager reparents
           it): the window manager's word is trusted (Q057). */
    }
    if (!MBXFocusFilterPasses(&_filter, active, application)) {
        return;
    }
    NSDictionary *record = nil;
    NSMutableArray *owners = [NSMutableArray array];
    if (active != None) {
        [self watch:active];
        record = MBXWindowRecord(dpy, active);
        if (record == nil) {
            record = @{@"window": @((unsigned long)active), @"pid": @0};
        }
        Window current = active;
        for (int depth = 0; depth < MBXOwnerDepth; depth++) {
            Window owner = MBXTransientFor(dpy, current);
            /* A loop of owners ends the walk (Q043). */
            if (owner == 0 || owner == current || owner == active) {
                break;
            }
            NSDictionary *ownerRecord = MBXWindowRecord(dpy, owner);
            if (ownerRecord == nil) {
                break;
            }
            [owners addObject:ownerRecord];
            current = owner;
        }
    }
    MBFocusReport *report = [[MBFocusReport alloc] initWithWindow:active record:record
                                                            owners:owners
                                                 activeApplication:application
                                                    keyboardWindow:MBXKeyboardWindow(dpy)];
    (void)MBXErrorTrapTake();
    id<MBXThreadDelegate> delegate = _delegate;
    [self postToMain:^{
        [delegate xThreadReportedFocus:report];
    }];
    [_firstReport lock];
    _reported = YES;
    [_firstReport broadcast];
    [_firstReport unlock];
}

- (void)runCommands
{
    NSArray *commands;
    @synchronized (_commands) {
        commands = [_commands copy];
        [_commands removeAllObjects];
    }
    for (void (^command)(Display *) in commands) {
        command(_display);
    }
}

- (BOOL)isStopping
{
    [_done lock];
    BOOL stopping = _stopping;
    [_done unlock];
    return stopping;
}

- (void)run
{
    if (MBCrashHandlerPrepareThread != NULL) {
        MBCrashHandlerPrepareThread();
    }
    @autoreleasepool {
        XSelectInput(_display, _root, PropertyChangeMask);
        [_keyHandler attachDisplay:_display];
    }
    int fd = ConnectionNumber(_display);
    while (![self isStopping]) {
        /* One pool per pass: the thread never leaves its loop (Q052). */
        @autoreleasepool {
            [self runCommands];
            while (XPending(_display) > 0) {
                XEvent event;
                XNextEvent(_display, &event);
                [self handleEvent:&event];
            }
            if (_dirty) {
                _dirty = NO;
                [self evaluate];
                continue;
            }
            XFlush(_display);
            /* Events Xlib read during the last requests are already in
               its queue, where poll() would not see them (Q257). */
            if (XPending(_display) > 0) {
                continue;
            }
            struct pollfd fds[2 + MBXDevicesMax];
            nfds_t count = 2;
            fds[0] = (struct pollfd){ fd, POLLIN, 0 };
            fds[1] = (struct pollfd){ _wake[0], POLLIN, 0 };
            for (NSNumber *device in _devices) {
                if (count < 2 + MBXDevicesMax) {
                    fds[count++] = (struct pollfd){ [device intValue], POLLIN, 0 };
                }
            }
            if (poll(fds, count, -1) < 0 && errno != EINTR) {
                break;
            }
            if (fds[1].revents & POLLIN) {
                DrainPipe(_wake[0]);
            }
            for (nfds_t i = 2; i < count; i++) {
                /* A device that went away is dropped by its handler. */
                if (fds[i].revents != 0 && !_deviceHandler(fds[i].fd, fds[i].revents)) {
                    [_devices removeObject:@(fds[i].fd)];
                }
            }
        }
    }
    XCloseDisplay(_display);
    [_done lock];
    _finished = YES;
    [_done signal];
    [_done unlock];
}

@end
