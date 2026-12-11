/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuTrackingKeyboard.h"
#import "MenuRunLoopModes.h"

#import <AppKit/AppKit.h>
#import <X11/Xlib.h>
#import <X11/keysym.h>

unichar MenuTrackingCharacterForKey(unsigned long keysym, unsigned int modifierState)
{
    /* Mod1 is the Command key. */
    if ((modifierState & (ControlMask | Mod1Mask)) != 0) {
        return 0;
    }
    switch (keysym) {
        case XK_Escape:
            return 0x1B;
        case XK_Return:
        case XK_KP_Enter:
            return '\r';
        case XK_space:
            return ' ';
        case XK_Up:
        case XK_KP_Up:
            return NSUpArrowFunctionKey;
        case XK_Down:
        case XK_KP_Down:
            return NSDownArrowFunctionKey;
        case XK_Left:
        case XK_KP_Left:
            return NSLeftArrowFunctionKey;
        case XK_Right:
        case XK_KP_Right:
            return NSRightArrowFunctionKey;
        default:
            return 0;
    }
}

@interface MenuTrackingKeyboard () <RunLoopEvents>
@end

@implementation MenuTrackingKeyboard
{
    /* A connection of our own, apart from GNUstep's, which drops the keys,
       and from the shared display, which other threads use. */
    Display *_display;
    BOOL _grabbed;
    BOOL _watching;
    /* Return or Space went to the menu since the grab began. */
    BOOL _choosingByKey;
}

+ (instancetype)sharedKeyboard
{
    static MenuTrackingKeyboard *shared = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        shared = [[MenuTrackingKeyboard alloc] init];
    });
    return shared;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        /* A chosen item's action may open a window that needs the keyboard,
           such as a confirmation, so the grab ends before any action runs. */
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(menuWillSendAction:)
                                                     name:NSMenuWillSendActionNotification
                                                   object:nil];
    }
    return self;
}

- (void)menuWillSendAction:(NSNotification *)note
{
    BOOL chosenByKey = _grabbed && _choosingByKey;
    [self endTracking];
    if (!chosenByKey) {
        return;
    }
    /* The theme carries out an item chosen with Return but leaves the menu
       bar's tracking loop running, which ends only with a button release.
       Until it ends, the chosen app does not act on the item (it caught up
       on Select All only after the next click) and the title stays
       highlighted.  With no title highlighted the release chooses nothing. */
    NSMenu *root = [note object];
    while ([root supermenu] != nil) {
        root = [root supermenu];
    }
    id representation = [root menuRepresentation];
    if ([representation isKindOfClass:[NSMenuView class]]) {
        [(NSMenuView *)representation setHighlightedItemIndex:-1];
    }
    NSEvent *release = [NSEvent mouseEventWithType:NSLeftMouseUp
                                          location:NSZeroPoint
                                     modifierFlags:0
                                         timestamp:[NSDate timeIntervalSinceReferenceDate]
                                      windowNumber:0
                                           context:nil
                                       eventNumber:0
                                        clickCount:1
                                          pressure:0.0];
    [NSApp postEvent:release atStart:NO];
}

- (void)beginTracking
{
    if (_grabbed) {
        return;
    }
    if (!_display) {
        _display = XOpenDisplay(NULL);
        if (!_display) {
            return;
        }
    }
    int status = XGrabKeyboard(_display, DefaultRootWindow(_display), False,
                               GrabModeAsync, GrabModeAsync, CurrentTime);
    if (status != GrabSuccess) {
        /* Another program holds the keyboard; the menu works without it. */
        NSDebugLLog(@"gwcomp", @"MenuTrackingKeyboard: keyboard grab refused (%d)", status);
        return;
    }
    _grabbed = YES;

    if (!_watching) {
        NSRunLoop *loop = [NSRunLoop currentRunLoop];
        void *fd = (void *)(intptr_t)ConnectionNumber(_display);
        for (NSRunLoopMode mode in MenuRunLoopModes()) {
            [loop addEvent:fd type:ET_RDESC watcher:self forMode:mode];
        }
        _watching = YES;
    }
    /* The grab's round trip may already have queued key events. */
    [self readKeys];
}

- (void)endTracking
{
    if (!_grabbed) {
        return;
    }
    _grabbed = NO;
    _choosingByKey = NO;
    XUngrabKeyboard(_display, CurrentTime);
    XFlush(_display);
    /* Drop what arrived before the ungrab took effect. */
    [self readKeys];
}

- (void)readKeys
{
    while (XPending(_display) > 0) {
        XEvent event;
        XNextEvent(_display, &event);
        if (!_grabbed || event.type != KeyPress) {
            continue;
        }
        KeySym keysym = XLookupKeysym(&event.xkey, 0);
        unichar character = MenuTrackingCharacterForKey(keysym, event.xkey.state);
        if (character == 0) {
            continue;
        }
        /* The theme's menu tracking reads key events from the queue while a
           menu is open and routes them to the deepest open menu. */
        if (character == '\r' || character == ' ') {
            _choosingByKey = YES;
        }
        NSString *characters = [NSString stringWithCharacters:&character length:1];
        NSEvent *key = [NSEvent keyEventWithType:NSKeyDown
                                        location:NSZeroPoint
                                   modifierFlags:0
                                       timestamp:[NSDate timeIntervalSinceReferenceDate]
                                    windowNumber:0
                                         context:nil
                                      characters:characters
                     charactersIgnoringModifiers:characters
                                       isARepeat:NO
                                         keyCode:event.xkey.keycode];
        [NSApp postEvent:key atStart:NO];
    }
}

- (void)receivedEvent:(void *)data
                 type:(RunLoopEventType)type
                extra:(void *)extra
              forMode:(NSString *)mode
{
    (void)data;
    (void)type;
    (void)extra;
    (void)mode;
    [self readKeys];
}

@end
