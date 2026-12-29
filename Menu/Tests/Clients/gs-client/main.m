/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A stand-in GNUstep program for the scenario suite.  It exports its menu the
 * way every GNUstep program does (the desktop's behaviors bundle pushes the
 * main menu to Menu), and each quirk of such programs sits behind a
 * switch, given as a user default on the command line:
 *
 *   -windowless YES        closes its only window at start and keeps running
 *   -infoSubmenu YES       puts the program's entries in an Info submenu
 *   -noQuit YES            has no Quit item
 *   -fileFirst YES         the first menu is File and holds Quit
 *   -changeMenuAfter S     after S seconds renames an item and disables
 *                          another one
 *   -twoWindows YES        shows two windows
 *   -slowMenuMs N          blocks the main loop for N ms whenever its menu
 *                          items are validated, which is what happens when
 *                          Menu asks for the menu
 *   -crashAfterMs N        exits abruptly (no cleanup, no goodbye to
 *                          Menu) N ms after start, the way a crash does
 *
 * Every item it carries out prints "chosen TITLE" on its standard output,
 * so a scenario can tell what reached the program (a click, a key in an
 * open menu, a key equivalent).
 *
 * See README.md for what each one reproduces. */

#import <AppKit/AppKit.h>

#include <stdlib.h>
#include <unistd.h>

static NSTimeInterval gSlowMs = 0;
static NSTimeInterval gLastSlow = 0;

@interface StandIn : NSObject <NSApplicationDelegate>
@property (nonatomic, strong) NSMenuItem *renamed;
@property (nonatomic, strong) NSMenuItem *disabled;
@property (nonatomic, assign) BOOL disabledNow;
@property (nonatomic, strong) NSMutableArray *windows;
@end

@implementation StandIn

- (void)noop:(id)sender
{
    if ([sender isKindOfClass:[NSMenuItem class]]) {
        printf("chosen %s\n", [[sender title] UTF8String]);
        fflush(stdout);
    }
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
    if (gSlowMs > 0) {
        NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
        /* One stall per validation pass, not one per item. */
        if (now - gLastSlow > gSlowMs / 1000.0 + 0.3) {
            usleep((useconds_t)(gSlowMs * 1000.0));
            gLastSlow = [NSDate timeIntervalSinceReferenceDate];
        }
    }
    if (item == self.disabled) {
        return !self.disabledNow;
    }
    return YES;
}

- (NSMenuItem *)itemWithTitle:(NSString *)title key:(NSString *)key
{
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title
                                                  action:@selector(noop:)
                                           keyEquivalent:key];
    [item setTarget:self];
    return item;
}

- (NSMenuItem *)quitItem
{
    NSString *name = [[NSProcessInfo processInfo] processName];
    NSMenuItem *quit = [[NSMenuItem alloc]
        initWithTitle:[NSString stringWithFormat:@"Quit %@", name]
               action:@selector(terminate:)
        keyEquivalent:@"q"];
    return quit;
}

- (void)buildMenu
{
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSString *name = [[NSProcessInfo processInfo] processName];
    NSMenu *main = [[NSMenu alloc] initWithTitle:name];

    NSMenu *info = [[NSMenu alloc] initWithTitle:@"Info"];
    [info addItem:[self itemWithTitle:@"Info Panel..." key:@""]];
    [info addItem:[self itemWithTitle:@"Preferences..." key:@","]];

    NSMenu *file = [[NSMenu alloc] initWithTitle:@"File"];
    [file addItem:[self itemWithTitle:@"New" key:@"n"]];
    [file addItem:[self itemWithTitle:@"Open..." key:@"o"]];
    self.renamed = [self itemWithTitle:@"Save" key:@"s"];
    [file addItem:self.renamed];
    self.disabled = [self itemWithTitle:@"Revert" key:@""];
    [file addItem:self.disabled];

    NSMenu *edit = [[NSMenu alloc] initWithTitle:@"Edit"];
    [edit addItem:[self itemWithTitle:@"Cut" key:@"x"]];
    [edit addItem:[self itemWithTitle:@"Copy" key:@"c"]];
    [edit addItem:[self itemWithTitle:@"Paste" key:@"v"]];

    BOOL noQuit = [d boolForKey:@"noQuit"];
    if ([d boolForKey:@"fileFirst"]) {
        /* GIMP style: no application menu, Quit sits in File. */
        if (!noQuit) {
            [file addItem:[NSMenuItem separatorItem]];
            [file addItem:[self quitItem]];
        }
        [[main addItemWithTitle:@"File" action:NULL keyEquivalent:@""] setSubmenu:file];
        [[main addItemWithTitle:@"Edit" action:NULL keyEquivalent:@""] setSubmenu:edit];
    } else {
        if ([d boolForKey:@"infoSubmenu"]) {
            [[main addItemWithTitle:@"Info" action:NULL keyEquivalent:@""] setSubmenu:info];
        } else {
            [main addItem:[self itemWithTitle:@"About" key:@""]];
        }
        [[main addItemWithTitle:@"File" action:NULL keyEquivalent:@""] setSubmenu:file];
        [[main addItemWithTitle:@"Edit" action:NULL keyEquivalent:@""] setSubmenu:edit];
        if (!noQuit) {
            [main addItem:[self quitItem]];
        }
    }
    [NSApp setMainMenu:main];
}

- (NSWindow *)makeWindowTitled:(NSString *)title at:(NSPoint)origin
{
    NSWindow *w = [[NSWindow alloc]
        initWithContentRect:NSMakeRect(origin.x, origin.y, 320, 200)
                  styleMask:(NSTitledWindowMask | NSClosableWindowMask | NSResizableWindowMask)
                    backing:NSBackingStoreBuffered
                      defer:NO];
    [w setTitle:title];
    [w setReleasedWhenClosed:NO];
    [self.windows addObject:w];
    return w;
}

- (void)applicationDidFinishLaunching:(NSNotification *)note
{
    (void)note;
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    self.windows = [NSMutableArray array];
    [self buildMenu];

    NSWindow *first = [self makeWindowTitled:@"Stand-in one" at:NSMakePoint(100, 300)];
    [first makeKeyAndOrderFront:nil];
    if ([d boolForKey:@"twoWindows"]) {
        [[self makeWindowTitled:@"Stand-in two" at:NSMakePoint(480, 300)] orderFront:nil];
    }
    [NSApp activateIgnoringOtherApps:YES];
    if ([d boolForKey:@"windowless"]) {
        /* Later than the first display, so the window was announced and
           the program then really has none. */
        [self performSelector:@selector(closeAll) withObject:nil afterDelay:1.0];
    }
    double after = [d doubleForKey:@"changeMenuAfter"];
    if (after > 0) {
        [self performSelector:@selector(changeMenu) withObject:nil afterDelay:after];
    }
    double crash = [d doubleForKey:@"crashAfterMs"];
    if (crash > 0) {
        /* Armed after launch settled; fires on a timer of its own so it
           lands in the middle of whatever push is running. */
        [self performSelector:@selector(crash) withObject:nil afterDelay:crash / 1000.0];
    }
    gSlowMs = [d doubleForKey:@"slowMenuMs"];
}

- (void)closeAll
{
    for (NSWindow *w in self.windows) {
        [w close];
    }
}

- (void)changeMenu
{
    [self.renamed setTitle:@"Save As Changed"];
    self.disabledNow = YES;
    [NSApp setMainMenu:[NSApp mainMenu]];
    [[NSApp mainMenu] update];
}

- (void)crash
{
    _exit(7);
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)app
{
    (void)app;
    return NO;
}

@end

int main(int argc, const char *argv[])
{
    (void)argc;
    (void)argv;
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        StandIn *delegate = [[StandIn alloc] init];
        [app setDelegate:delegate];
        [app run];
    }
    return 0;
}
