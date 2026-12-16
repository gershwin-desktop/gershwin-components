/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The key grabs on a live X server (S4): a private Xvfb, MBXGrabs on a
   connection of its own as on the X thread, and keys typed through XTEST
   from a second connection.  A grabbed combination is reported once per
   press, with Caps Lock too; the same menus again send no request; a key
   no menu has any more is let go; a key another program holds is
   reported once and not held; the keyboard grab of an open menu hands
   over menu keys only; the power key reports press and release. */

#import <Foundation/Foundation.h>
#import <AppKit/NSEvent.h>
#include <X11/Xlib.h>
#include <X11/keysym.h>
#include <X11/XKBlib.h>
#include <X11/XF86keysym.h>
#include <X11/extensions/XTest.h>
#import "Testing.h"
#import "MBXGrabs.h"
#import "MBXErrorTrap.h"
#import "MBShortcutSet.h"
#import "MBMenuNode.h"
#import "MBTestXvfb.h"

@interface Recorder : NSObject <MBXGrabsDelegate>
{
@public
    NSMutableArray *chosen;
    NSMutableArray *menuKeys;
    NSMutableArray *power;
    NSMutableArray *refused;
    NSMutableArray *hardware;
}
- (void)reset;
@end

@implementation Recorder

- (instancetype)init
{
    self = [super init];
    if (self) {
        chosen = [NSMutableArray new];
        menuKeys = [NSMutableArray new];
        power = [NSMutableArray new];
        refused = [NSMutableArray new];
        hardware = [NSMutableArray new];
    }
    return self;
}

- (void)dealloc
{
    [chosen release];
    [menuKeys release];
    [power release];
    [refused release];
    [hardware release];
    [super dealloc];
}

- (void)reset
{
    [chosen removeAllObjects];
    [menuKeys removeAllObjects];
    [power removeAllObjects];
    [refused removeAllObjects];
    [hardware removeAllObjects];
}

- (void)grabsChoseShortcut:(MBShortcut *)shortcut
{
    [chosen addObject:shortcut];
}

- (void)grabsReadMenuKey:(unichar)character keycode:(unsigned int)keycode
{
    [menuKeys addObject:@(character)];
}

- (void)grabsPowerKeyPressed:(BOOL)pressed
{
    [power addObject:@(pressed)];
}

- (void)grabsRefusedShortcuts:(NSArray *)shortcuts
{
    [refused addObjectsFromArray:shortcuts];
}

- (void)grabsPressedHardwareKey:(unsigned long)keysym
{
    [hardware addObject:@(keysym)];
}

@end

static Display *Own;
static Display *Typist;
static MBXGrabs *Grabs;

static MBMenuNode *Item(NSString *title, NSString *key, BOOL viaMenu)
{
    MBMenuNode *node = [MBMenuNode itemWithTitle:title role:MBMenuRoleItem keyEquivalent:key
                                       modifiers:NSCommandKeyMask enabled:YES
                                           token:@{@"native": @YES, @"window": @0,
                                                   @"path": @[ title ]}];
    return viaMenu ? [node nodeWithSubmenuTitle:nil images:nil shortcutViaMenu:YES] : node;
}

static MBMenuNode *SystemMenu(BOOL withFind)
{
    NSMutableArray *items = [NSMutableArray array];
    [items addObject:[MBMenuNode itemWithTitle:@"Search..." role:MBMenuRoleItem
                                 keyEquivalent:@" " modifiers:NSCommandKeyMask enabled:YES
                                         token:@{@"command": @"search"}]];
    if (withFind) {
        [items addObject:[MBMenuNode itemWithTitle:@"Find Something" role:MBMenuRoleItem
                                     keyEquivalent:@"f" modifiers:NSCommandKeyMask enabled:YES
                                             token:@{@"command": @"find"}]];
    }
    return [MBMenuNode submenuWithTitle:@"System" role:MBMenuRoleSystemMenu children:items
                                  token:nil];
}

static NSArray *ProgramMenus(void)
{
    MBMenuNode *file = [MBMenuNode submenuWithTitle:@"File" role:MBMenuRoleSubmenu
                                           children:@[ Item(@"New", @"n", YES),
                                                       Item(@"Open...", @"o", NO) ]
                                              token:nil];
    return @[ SystemMenu(NO), file ];
}

/* Hands what the server sent to the grabs, as the X thread does. */
static void Pump(void)
{
    XSync(Typist, False);
    XSync(Own, False);
    for (int round = 0; round < 5; round++) {
        while (XPending(Own) > 0) {
            XEvent event;
            XNextEvent(Own, &event);
            if (event.type == KeyPress || event.type == KeyRelease) {
                [Grabs handleKeyEvent:&event.xkey];
            }
        }
        usleep(20000);
        XSync(Own, False);
    }
}

static void Fake(KeySym keysym, Bool down)
{
    KeyCode code = XKeysymToKeycode(Typist, keysym);
    if (code != 0) {
        XTestFakeKeyEvent(Typist, code, down, CurrentTime);
    }
}

/* Types keysym with the modifier keys held (NoSymbol for none). */
static void Type(KeySym modifier, KeySym keysym)
{
    if (modifier != NoSymbol) {
        Fake(modifier, True);
    }
    Fake(keysym, True);
    Fake(keysym, False);
    if (modifier != NoSymbol) {
        Fake(modifier, False);
    }
    Pump();
}

static void ToggleCapsLock(void)
{
    Fake(XK_Caps_Lock, True);
    Fake(XK_Caps_Lock, False);
    Pump();
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    pid_t xvfb = MBTestXvfbStart();
    if (xvfb == 0) {
        printf("SKIP: no Xvfb for the key grabs\n");
        [pool release];
        return 0;
    }
    Own = XOpenDisplay(NULL);
    Typist = XOpenDisplay(NULL);
    int event, error, major, minor;
    if (Own == NULL || Typist == NULL
        || !XTestQueryExtension(Typist, &event, &error, &major, &minor)) {
        printf("SKIP: no XTEST on the private server\n");
        MBTestXvfbStop(xvfb);
        [pool release];
        return 0;
    }
    MBXErrorTrapInstall(Own);
    Recorder *recorder = [[Recorder new] autorelease];
    Grabs = [[MBXGrabs alloc] initWithDelegate:recorder post:^(void (^block)(void)) {
        block();
    }];
    [Grabs attachDisplay:Own];

    START_SET("grab, press, ungrab")
        [Grabs grabMenus:ProgramMenus() windowlessPID:0];
        PASS([Grabs.grabs count] == 4,
             "Search and New, each as Super and as Alt (Q243); Open waits for shortcutViaMenu");
        Type(XK_Super_L, XK_space);
        PASS([recorder->chosen count] == 1, "Super-Space is reported once, press and release");
        MBShortcut *search = [recorder->chosen firstObject];
        PASS_EQUAL(search.node.title, @"Search...", "as the system menu's Search");
        PASS(search.desktop, "a desktop shortcut");
        [recorder reset];

        Type(XK_Alt_L, XK_n);
        PASS([recorder->chosen count] == 1 && !((MBShortcut *)recorder->chosen[0]).desktop,
             "Alt-N chooses the program's New");
        [recorder reset];

        ToggleCapsLock();
        Type(XK_Alt_L, XK_n);
        ToggleCapsLock();
        PASS([recorder->chosen count] == 1, "with Caps Lock on as well (Q251)");
        [recorder reset];

        Type(NoSymbol, XK_n);
        Type(XK_Alt_L, XK_o);
        PASS([recorder->chosen count] == 0, "a bare key and an item not grabbed reach nothing");

        /* The keys typed from the other connection make Xlib fetch the
           keyboard map again at its next lookup; that request is Xlib's,
           not a grab, so it goes out before counting. */
        XKeysymToKeycode(Own, XK_n);
        unsigned long before = NextRequest(Own);
        [Grabs grabMenus:ProgramMenus() windowlessPID:0];
        PASS(NextRequest(Own) == before, "the same menus again send no request (Q247)");

        [Grabs grabMenus:@[ SystemMenu(NO) ] windowlessPID:0];
        PASS([Grabs.grabs count] == 2, "a menu gone takes its grabs along");
        [recorder reset];
        Type(XK_Alt_L, XK_n);
        PASS([recorder->chosen count] == 0, "Alt-N is let go");
        Type(XK_Alt_L, XK_space);
        PASS([recorder->chosen count] == 1, "Search stays");
        [recorder reset];
    END_SET("grab, press, ungrab")

    START_SET("a program without a window gets all its keys")
        /* No window manager here: no window of the program's has the
           keyboard (Q223, Q224). */
        [Grabs grabMenus:ProgramMenus() windowlessPID:getpid() + 100000];
        PASS([Grabs.grabs count] == 6, "Open is grabbed too");
        Type(XK_Super_L, XK_o);
        PASS([recorder->chosen count] == 1
             && [((MBShortcut *)recorder->chosen[0]).node.title isEqualToString:@"Open..."],
             "and Super-O chooses it");
        [recorder reset];
    END_SET("a program without a window gets all its keys")

    START_SET("a key another program holds")
        [Grabs grabMenus:@[] windowlessPID:0];
        PASS([Grabs.grabs count] == 0, "no menus, no grabs");
        Window root = DefaultRootWindow(Typist);
        KeyCode f = XKeysymToKeycode(Typist, XK_f);
        XGrabKey(Typist, f, Mod4Mask, root, False, GrabModeAsync, GrabModeAsync);
        XSync(Typist, False);
        [Grabs grabMenus:@[ SystemMenu(YES) ] windowlessPID:0];
        PASS([recorder->refused count] == 1, "the held combination is reported (Q228)");
        PASS_EQUAL(((MBShortcut *)[recorder->refused firstObject]).node.title, @"Find Something",
                   "by its item");
        PASS([Grabs.grabs count] == 3, "and not held; its Alt half and Search are");
        [Grabs grabMenus:@[] windowlessPID:0];
        [Grabs grabMenus:@[ SystemMenu(YES) ] windowlessPID:0];
        PASS([recorder->refused count] == 1, "refused again, it is not reported twice");
        XUngrabKey(Typist, f, Mod4Mask, root);
        XSync(Typist, False);
        [Grabs grabMenus:@[ SystemMenu(NO) ] windowlessPID:0];
        [recorder reset];
    END_SET("a key another program holds")

    START_SET("the keyboard of an open menu")
        [Grabs grabMenus:ProgramMenus() windowlessPID:0];
        [Grabs grabKeyboard];
        PASS(Grabs.keyboardGrabbed, "the keyboard is Menu's while a menu is open (Q240)");
        Type(NoSymbol, XK_Down);
        PASS([recorder->menuKeys count] == 1
             && [recorder->menuKeys[0] unsignedIntValue] == NSDownArrowFunctionKey,
             "Down goes to the menu once");
        Type(NoSymbol, XK_z);
        Type(XK_Alt_L, XK_n);
        PASS([recorder->menuKeys count] == 1 && [recorder->chosen count] == 0,
             "typing and shortcuts are swallowed meanwhile");
        [Grabs ungrabKeyboard];
        PASS(!Grabs.keyboardGrabbed, "let go when the menu closes");
        Type(XK_Alt_L, XK_n);
        PASS([recorder->chosen count] == 1 && [recorder->menuKeys count] == 1,
             "then shortcuts work again");
        [recorder reset];
    END_SET("the keyboard of an open menu")

    START_SET("the power key")
        if (XKeysymToKeycode(Typist, XF86XK_PowerOff) == 0) {
            printf("SKIP: the private server's keyboard has no power key\n");
        } else {
            Fake(XF86XK_PowerOff, True);
            Pump();
            Fake(XF86XK_PowerOff, False);
            Pump();
            PASS([recorder->power count] == 2 && [recorder->power[0] boolValue]
                 && ![recorder->power[1] boolValue],
                 "press and release are reported (Q256)");
            [recorder reset];
            Fake(XK_Shift_L, True);
            Fake(XF86XK_PowerOff, True);
            Fake(XF86XK_PowerOff, False);
            Fake(XK_Shift_L, False);
            Pump();
            PASS([recorder->power count] == 2, "with any modifier held (Q255)");
        }
    END_SET("the power key")

    START_SET("the media keys")
        [Grabs grabHardwareKeys:@[ @(XF86XK_AudioPlay), @(XF86XK_AudioRaiseVolume) ]];
        /* Every key whose first keysym is play: the evdev map has three. */
        int min = 0;
        int max = 0;
        XDisplayKeycodes(Typist, &min, &max);
        int plays = 0;
        for (int code = min; code <= max; code++) {
            if (XkbKeycodeToKeysym(Typist, (KeyCode)code, 0, 0) == XF86XK_AudioPlay) {
                XTestFakeKeyEvent(Typist, (unsigned int)code, True, CurrentTime);
                XTestFakeKeyEvent(Typist, (unsigned int)code, False, CurrentTime);
                plays++;
            }
        }
        Pump();
        PASS(plays > 0 && (int)[recorder->hardware count] == plays,
             "play is reported from every key that carries it, once per press");
        PASS([[recorder->hardware lastObject] unsignedLongValue] == XF86XK_AudioPlay,
             "by its keysym");
        [recorder reset];
        [Grabs grabHardwareKeys:@[ @(XF86XK_AudioPlay), @(XF86XK_AudioPause),
                                   @(XF86XK_AudioRaiseVolume) ]];
        KeyCode play = XKeysymToKeycode(Typist, XF86XK_AudioPlay);
        if (XkbKeycodeToKeysym(Typist, play, 0, 1) == XF86XK_AudioPause) {
            Type(XK_Shift_L, XF86XK_AudioPlay);
            PASS([[recorder->hardware lastObject] unsignedLongValue] == XF86XK_AudioPause,
                 "pause where it shares the key with play, at its level");
            [recorder reset];
        }
        Type(XK_Control_L, XF86XK_AudioRaiseVolume);
        PASS([recorder->hardware count] == 1, "with a modifier held");
        [recorder reset];
        [Grabs grabKeyboard];
        Type(NoSymbol, XF86XK_AudioRaiseVolume);
        [Grabs ungrabKeyboard];
        PASS([recorder->hardware count] == 1 && [recorder->menuKeys count] == 0,
             "and while a menu is open, not as a menu key");
        [recorder reset];
        Type(NoSymbol, XF86XK_AudioLowerVolume);
        PASS([recorder->hardware count] == 0, "a key not asked for is not grabbed");
        [Grabs attachDisplay:Own];
        Type(NoSymbol, XF86XK_AudioRaiseVolume);
        PASS([recorder->hardware count] == 1, "after a new keyboard as well");
        [Grabs grabHardwareKeys:@[]];
        [recorder reset];
        Type(NoSymbol, XF86XK_AudioRaiseVolume);
        PASS([recorder->hardware count] == 0, "and let go when no longer asked for");
        [recorder reset];
    END_SET("the media keys")

    START_SET("a new keyboard")
        [Grabs grabMenus:ProgramMenus() windowlessPID:0];
        [Grabs attachDisplay:Own];
        PASS([Grabs.grabs count] == 4, "the grabs are made again after a mapping change");
        [recorder reset];
        Type(XK_Alt_L, XK_n);
        PASS([recorder->chosen count] == 1, "and work");
    END_SET("a new keyboard")

    [Grabs release];
    XCloseDisplay(Typist);
    XCloseDisplay(Own);
    MBTestXvfbStop(xvfb);
    [pool release];
    return 0;
}
