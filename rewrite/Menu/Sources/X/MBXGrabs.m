/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBXGrabs.h"
#import "MBShortcutSet.h"
#import "MBXErrorTrap.h"
#import "MBXFocus.h"
#import <AppKit/NSEvent.h>
#include <X11/XKBlib.h>
#include <X11/keysym.h>
#include <X11/XF86keysym.h>

unichar MBTrackingCharacterForKey(unsigned long keysym, unsigned int state)
{
    if ((state & (ControlMask | Mod1Mask)) != 0) {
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

/* The masks of the modifier keys from the server's modifier map: the lock
   keys, Alt and Super, wherever this keyboard put them (Q251). */
static MBModifierMap ReadModifierMap(Display *display)
{
    static const unsigned int masks[8] = { ShiftMask, LockMask, ControlMask, Mod1Mask,
                                           Mod2Mask, Mod3Mask, Mod4Mask, Mod5Mask };
    MBModifierMap map = { 0, 0, 0, LockMask, 0 };
    KeyCode numLock = XKeysymToKeycode(display, XK_Num_Lock);
    KeyCode scrollLock = XKeysymToKeycode(display, XK_Scroll_Lock);
    XModifierKeymap *modmap = XGetModifierMapping(display);
    if (modmap == NULL) {
        return map;
    }
    for (int i = 0; i < 8 * modmap->max_keypermod; i++) {
        KeyCode code = modmap->modifiermap[i];
        unsigned int mask = masks[i / modmap->max_keypermod];
        if (code == 0) {
            continue;
        }
        KeySym sym = XkbKeycodeToKeysym(display, code, 0, 0);
        if (code == numLock) {
            map.numLock = mask;
        } else if (code == scrollLock) {
            map.scrollLock = mask;
        } else if ((sym == XK_Alt_L || sym == XK_Alt_R) && map.alt == 0) {
            map.alt = mask;
        } else if ((sym == XK_Super_L || sym == XK_Super_R) && map.command == 0) {
            map.command = mask;
        }
    }
    XFreeModifiermap(modmap);
    return map;
}

@implementation MBXGrabs
{
    __weak id<MBXGrabsDelegate> _delegate;
    void (^_post)(void (^)(void));
    Display *_display;
    Window _root;
    MBModifierMap _map;
    NSDictionary *_grabs;
    /* What the last change asked for, made again after a keyboard change. */
    NSArray *_menus;
    pid_t _windowlessPID;
    /* Desktop shortcuts reported as held by another program, once each. */
    NSMutableSet *_reported;
    /* Key events older than the keyboard ungrab belong to the closed menu. */
    unsigned long _ungrabSerial;
    /* The power key's keycode, grabbed by keysym with any modifier (Q255,
       Q256); 0 where the keyboard has none. */
    KeyCode _powerKey;
    /* The hardware keys asked for, and the keycodes grabbed for them
       (keycode -> keysym). */
    NSArray *_hardware;
    NSDictionary *_hardwareCodes;
}

- (instancetype)initWithDelegate:(id<MBXGrabsDelegate>)delegate
                            post:(void (^)(void (^block)(void)))post
{
    self = [super init];
    if (self) {
        _delegate = delegate;
        _post = [post copy];
        _grabs = @{};
        _reported = [NSMutableSet set];
    }
    return self;
}

- (NSDictionary *)grabs
{
    return _grabs;
}

- (void)attachDisplay:(Display *)display
{
    BOOL again = _display != NULL;
    if (again) {
        [self apply:@{}];
    }
    if (again && _powerKey != 0) {
        XUngrabKey(_display, _powerKey, AnyModifier, _root);
    }
    _display = display;
    _root = DefaultRootWindow(display);
    _map = ReadModifierMap(display);
    /* Press and release: a short press asks, a long one shuts down. */
    _powerKey = XKeysymToKeycode(display, XF86XK_PowerOff);
    if (_powerKey != 0) {
        XGrabKey(display, _powerKey, AnyModifier, _root, False, GrabModeAsync, GrabModeAsync);
        /* Another program holding it is no error of Menu's. */
        XSync(display, False);
        (void)MBXErrorTrapTake();
    }
    [self regrabHardwareKeys];
    if (again && _menus != nil) {
        [self grabMenus:_menus windowlessPID:_windowlessPID];
    }
}

- (void)grabHardwareKeys:(NSArray *)keysyms
{
    _hardware = [keysyms copy];
    [self regrabHardwareKeys];
}

/* Every keycode whose first keysym is asked for: a keyboard may carry one
   on several keys (play is on three in the evdev map), and the server
   names only one of them for a keysym. */
- (void)regrabHardwareKeys
{
    if (_display == NULL) {
        return;
    }
    for (NSNumber *code in _hardwareCodes) {
        XUngrabKey(_display, [code intValue], AnyModifier, _root);
    }
    NSMutableDictionary *codes = [NSMutableDictionary dictionary];
    int min = 0;
    int max = 0;
    XDisplayKeycodes(_display, &min, &max);
    for (int code = min; code <= max && [_hardware count] > 0; code++) {
        NSNumber *keysym = @(XkbKeycodeToKeysym(_display, (KeyCode)code, 0, 0));
        if ([_hardware containsObject:keysym]) {
            XGrabKey(_display, code, AnyModifier, _root, False, GrabModeAsync, GrabModeAsync);
            codes[@(code)] = keysym;
        }
    }
    /* A key another program holds stays that program's. */
    XSync(_display, False);
    (void)MBXErrorTrapTake();
    _hardwareCodes = codes;
}

/* The X grabs (grab key -> shortcut) of these shortcuts on this keyboard;
   of two shortcuts on the same X key the first keeps it. */
- (NSDictionary *)grabsFor:(NSArray *)shortcuts
{
    NSMutableDictionary *next = [NSMutableDictionary dictionary];
    for (MBShortcut *shortcut in shortcuts) {
        KeyCode code = XKeysymToKeycode(_display, (KeySym)shortcut.keysym);
        if (code == 0) {
            continue;
        }
        for (NSNumber *mask in MBXMasksForModifiers(shortcut.modifiers, _map)) {
            NSNumber *key = MBGrabKey(code, [mask unsignedIntValue]);
            if (next[key] == nil) {
                next[key] = shortcut;
            }
        }
    }
    return next;
}

- (void)ungrabKey:(NSNumber *)key
{
    unsigned int masks[8];
    int count = MBLockCombinations(MBGrabKeyMask(key), _map, masks);
    for (int i = 0; i < count; i++) {
        XUngrabKey(_display, (int)MBGrabKeyCode(key), masks[i], _root);
    }
}

/* Makes next the held grabs with as few requests as the diff needs: the
   ungrabs and the grabs of one change go out in order on this connection
   (Q249), one XSync collects the refusals (Q250). */
- (void)apply:(NSDictionary *)next
{
    NSArray *ungrab = nil;
    NSArray *grab = nil;
    MBGrabDiff(_grabs, next, &ungrab, &grab);
    for (NSNumber *key in ungrab) {
        [self ungrabKey:key];
    }
    if ([grab count] == 0) {
        _grabs = next;
        return;
    }
    NSMutableArray *ranges = [NSMutableArray array];
    MBXErrorTrapBeginRefusals();
    for (NSNumber *key in grab) {
        unsigned long first = NextRequest(_display);
        unsigned int masks[8];
        int count = MBLockCombinations(MBGrabKeyMask(key), _map, masks);
        for (int i = 0; i < count; i++) {
            XGrabKey(_display, (int)MBGrabKeyCode(key), masks[i], _root, False, GrabModeAsync,
                     GrabModeAsync);
        }
        [ranges addObject:@[ key, @(first), @(NextRequest(_display) - 1) ]];
    }
    XSync(_display, False);
    NSMutableDictionary *held = [next mutableCopy];
    NSMutableArray *refused = [NSMutableArray array];
    for (NSArray *range in ranges) {
        if (!MBXErrorTrapWasRefused([range[1] unsignedLongValue], [range[2] unsignedLongValue])) {
            continue;
        }
        /* Another program holds the key: the lock combinations that were
           granted are let go, so no half of it stays grabbed. */
        [self ungrabKey:range[0]];
        MBShortcut *shortcut = held[range[0]];
        [held removeObjectForKey:range[0]];
        NSString *combination = [NSString stringWithFormat:@"%lx|%lx", shortcut.keysym,
                                                           (unsigned long)shortcut.modifiers];
        if (shortcut.desktop && ![_reported containsObject:combination]) {
            [_reported addObject:combination];
            [refused addObject:shortcut];
        }
    }
    (void)MBXErrorTrapTake();
    _grabs = held;
    if ([refused count] > 0) {
        __weak id<MBXGrabsDelegate> delegate = _delegate;
        _post(^{
            [delegate grabsRefusedShortcuts:refused];
        });
    }
}

- (void)grabMenus:(NSArray *)menus windowlessPID:(pid_t)pid
{
    _menus = [menus copy];
    _windowlessPID = pid;
    if (_display == NULL) {
        return;
    }
    /* A program without a window in front gets no keys, unless one of its
       windows has the keyboard after all. */
    BOOL takeAll = NO;
    if (pid > 0) {
        Window keyboard = MBXKeyboardWindow(_display);
        NSDictionary *record = keyboard != None ? MBXWindowRecord(_display, keyboard) : nil;
        takeAll = [record[@"pid"] intValue] != (int)pid;
    }
    [self apply:[self grabsFor:MBShortcutsForMenus(menus, takeAll)]];
}

- (void)grabKeyboard
{
    if (_display == NULL || _keyboardGrabbed) {
        return;
    }
    int status = XGrabKeyboard(_display, _root, False, GrabModeAsync, GrabModeAsync, CurrentTime);
    if (status != GrabSuccess) {
        NSDebugLLog(@"MenuNext", @"MenuNext: keyboard grab refused (%d)", status);
        return;
    }
    _keyboardGrabbed = YES;
}

- (void)ungrabKeyboard
{
    if (_display == NULL || !_keyboardGrabbed) {
        return;
    }
    _keyboardGrabbed = NO;
    _ungrabSerial = NextRequest(_display);
    XUngrabKeyboard(_display, CurrentTime);
    XFlush(_display);
}

- (void)handleKeyEvent:(XKeyEvent *)event
{
    __weak id<MBXGrabsDelegate> delegate = _delegate;
    if (_powerKey != 0 && event->keycode == _powerKey) {
        BOOL pressed = event->type == KeyPress;
        _post(^{
            [delegate grabsPowerKeyPressed:pressed];
        });
        return;
    }
    NSNumber *hardware = _hardwareCodes[@(event->keycode)];
    if (hardware != nil) {
        /* The key's symbol at the pressed level when that is asked for
           too: play and pause share one key on some keyboards. */
        KeySym shifted = NoSymbol;
        unsigned int consumed = 0;
        XkbLookupKeySym(_display, (KeyCode)event->keycode, event->state, &consumed, &shifted);
        unsigned long keysym = [_hardware containsObject:@(shifted)] ? shifted
                                                                    : [hardware unsignedLongValue];
        if (event->type == KeyPress) {
            _post(^{
                [delegate grabsPressedHardwareKey:keysym];
            });
        }
        return;
    }
    if (event->type != KeyPress || event->serial < _ungrabSerial) {
        return;
    }
    if (_keyboardGrabbed) {
        unichar character = MBTrackingCharacterForKey(XLookupKeysym(event, 0), event->state);
        unsigned int keycode = event->keycode;
        if (character != 0) {
            _post(^{
                [delegate grabsReadMenuKey:character keycode:keycode];
            });
        }
        return;
    }
    MBShortcut *shortcut = _grabs[MBGrabKey(event->keycode, MBStripLocks(event->state, _map))];
    if (shortcut != nil) {
        _post(^{
            [delegate grabsChoseShortcut:shortcut];
        });
    }
}

@end
