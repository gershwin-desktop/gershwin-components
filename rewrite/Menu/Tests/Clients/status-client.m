/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A GNUstep program with status items of its own, standing in for any
 * program that calls [[NSStatusBar systemStatusBar] statusItemWithLength:]
 * (PLAN "Status items" part 4).  The items reach Menu only when the program
 * loads StatusItems.bundle (GSAppKitUserBundles), so check-status-client.sh
 * starts it with that default.  What happens in the program is printed on
 * stdout, one line each, so a test sees what reached it.
 *
 *   status-client stand    an item "stand" with a menu: First, a separator,
 *                          More > Deep; prints "chosen First" and
 *                          "chosen Deep", "menu-opened" when Menu opens it
 *   status-client plain    an item "plain" with an action only; prints
 *                          "clicked"
 */

#import <AppKit/AppKit.h>

@interface StandIn : NSObject
@end

@implementation StandIn
- (void)clicked:(id)sender
{
    printf("clicked\n");
}
- (void)first:(id)sender
{
    printf("chosen First\n");
}
- (void)deep:(id)sender
{
    printf("chosen Deep\n");
}
- (void)menuWillOpen:(NSMenu *)menu
{
    printf("menu-opened\n");
}
@end

int main(int argc, char **argv)
{
    @autoreleasepool {
        setvbuf(stdout, NULL, _IOLBF, 0);
        NSString *which = argc > 1 ? [NSString stringWithUTF8String:argv[1]] : @"stand";
        [NSApplication sharedApplication];
        NSStatusBar *bar = [NSStatusBar systemStatusBar];
        if (bar == nil) {
            printf("no status bar\n");
            return 3;
        }
        StandIn *standIn = [[StandIn alloc] init];
        NSStatusItem *item = [bar statusItemWithLength:NSVariableStatusItemLength];
        /* The current member: sent without the header, as a program built
           against the plain toolkit would; the bundle answers it. */
        [(id)item setAutosaveName:which];
        [item setTitle:[which isEqualToString:@"stand"] ? @"Stand" : @"Plain"];
        if ([which isEqualToString:@"stand"]) {
            NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
            [menu setAutoenablesItems:NO];
            [menu setDelegate:standIn];
            NSMenuItem *first = (NSMenuItem *)[menu addItemWithTitle:@"First" action:@selector(first:)
                                         keyEquivalent:@""];
            [first setTarget:standIn];
            [menu addItem:[NSMenuItem separatorItem]];
            NSMenuItem *more = (NSMenuItem *)[menu addItemWithTitle:@"More" action:NULL keyEquivalent:@""];
            NSMenu *sub = [[NSMenu alloc] initWithTitle:@"More"];
            [sub setAutoenablesItems:NO];
            NSMenuItem *deep = (NSMenuItem *)[sub addItemWithTitle:@"Deep" action:@selector(deep:)
                                       keyEquivalent:@""];
            [deep setTarget:standIn];
            [menu setSubmenu:sub forItem:more];
            [item setMenu:menu];
        } else {
            [item setTarget:standIn];
            [item setAction:@selector(clicked:)];
        }
        printf("ready\n");
        [NSApp run];
    }
    return 0;
}
