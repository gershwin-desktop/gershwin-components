/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The status items host against a stand-in bar: the Clock bundle
   loaded once, its item on the strip with its menu hanging off it, the
   strip built again without the "already has supermenu" trap (Q372),
   widths as the items ask, hidden and zero-length items left out (Q373),
   order kept by the saved places, overflow (Q374), nothing rebuilt while
   a strip menu tracks (Q378), the session's own list, a click's action,
   the inspector's report, the Clock in German, the move of the settings
   earlier releases saved, the highlight's image (Q363), the menu delegate told of opening and
   closing, Command-drag moving an item, springing back and removing it
   (with its slide, Q386), the session's list hiding items without saving,
   and the Menu pane's choice (Q377).  Starts a private Xvfb (the toolkit needs a
   display for its menus). */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MBStatusItemsHost.h"
#import "StatusBarHost.h"
#import "MBTestXvfb.h"
#import "MBTestLanguage.h"

/* Lays the strip out as the bar does: the strip is asked for its width in
   a bar of barWidth with one title. */
@interface StubBar : NSObject
{
@public
    CGFloat barWidth;
    CGFloat lastWidth;
    NSView<MBBarTrailingView> *trailing;
}
@end

@implementation StubBar
- (void)setTrailingView:(NSView<MBBarTrailingView> *)view
{
    trailing = view;
    [trailing setFrame:NSMakeRect(0, 0, 0, 22)];
}
- (void)layoutTrailingView
{
    lastWidth = [trailing trailingWidthForBarWidth:barWidth titleWidths:@[ @100 ]];
    [trailing setFrame:NSMakeRect(barWidth - 8 - lastWidth, 0, lastWidth, 22)];
}
@end

@interface Clicks : NSObject
{
@public
    NSUInteger count;
}
@end

@implementation Clicks
- (void)clicked:(id)sender
{
    count++;
}
@end

/* The strip's own menu view answers where an item rests apart from where
   its slide has got it. */
@interface NSMenuView (Resting)
- (NSRect)restingRectOfItemAtIndex:(NSInteger)index;
@end

@interface MenuWatcher : NSObject
{
@public
    NSUInteger opened;
    NSUInteger closed;
}
@end

@implementation MenuWatcher
- (void)menuWillOpen:(NSMenu *)menu
{
    opened++;
}
- (void)menuDidClose:(NSMenu *)menu
{
    closed++;
}
@end

static NSEvent *Mouse(NSEventType type, NSView *view, NSPoint at, NSUInteger flags)
{
    return [NSEvent mouseEventWithType:type location:[view convertPoint:at toView:nil]
                         modifierFlags:flags timestamp:0 windowNumber:0 context:nil
                           eventNumber:0 clickCount:1 pressure:1.0];
}

/* Command-drags the entry at index of the strip to the point to. */
static void CommandDrag(NSMenuView *view, NSInteger index, NSPoint to)
{
    NSRect rect = [view rectOfItemAtIndex:index];
    [NSApp postEvent:Mouse(NSLeftMouseUp, view, to, NSCommandKeyMask) atStart:NO];
    [view mouseDown:Mouse(NSLeftMouseDown, view, NSMakePoint(NSMidX(rect), 10), NSCommandKeyMask)];
}

static NSMenuView *StripView(MBStatusItemsHost *host)
{
    for (NSView *view in [[host strip] subviews]) {
        if ([view isKindOfClass:[NSMenuView class]]) {
            return (NSMenuView *)view;
        }
    }
    return nil;
}

static NSArray *Entries(MBStatusItemsHost *host)
{
    return [[StripView(host) menu] itemArray];
}

static NSMenuItem *EntryFor(MBStatusItemsHost *host, NSStatusItem *item)
{
    for (NSMenuItem *entry in Entries(host)) {
        if ([entry representedObject] == item) {
            return entry;
        }
    }
    return nil;
}

static BOOL IsTime(NSString *text)
{
    return [text length] == 5 && [text characterAtIndex:2] == ':';
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    pid_t xvfb = MBTestXvfbStart();
    if (xvfb == 0) {
        printf("SKIP: t_StatusItemsHost needs Xvfb\n");
        [pool release];
        return 0;
    }
    [NSApplication sharedApplication];
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults removePersistentDomainForName:[[NSProcessInfo processInfo] processName]];
    StubBar *bar = [[StubBar new] autorelease];
    bar->barWidth = 1024;
    MBStatusItemsHost *host = [[MBStatusItemsHost alloc] initWithBar:(MBBarController *)bar];
    NSStatusBar *statusBar = [NSStatusBar systemStatusBar];

    START_SET("an empty strip")
    [host layoutNow];
    PASS(bar->trailing == [host strip], "the host puts its strip at the bar's end");
    PASS(bar->lastWidth == 0.0, "with no items it takes no room");
    END_SET("an empty strip")

    START_SET("the Clock bundle")
    NSString *path = [[[[NSFileManager defaultManager] currentDirectoryPath]
        stringByAppendingPathComponent:@"../../StatusItems/Clock/Clock.bundle"]
        stringByStandardizingPath];
    /* Loaded in German, as a session with that language starts it; the
       rest of the test reads no strings of the Clock. */
    MBTestUseLanguage(@"German", nil);
    PASS([host loadBundleAtPath:path], "the Clock bundle loads");
    PASS(![host loadBundleAtPath:path], "one bundle per identifier (Q383)");
    PASS(![host loadBundleAtPath:@"/nonexistent/None.bundle"], "a missing bundle loads nothing");
    NSArray *items = SBStatusBarItems(statusBar);
    NSStatusItem *clock = [items count] == 1 ? [items objectAtIndex:0] : nil;
    PASS(clock != nil, "its principal class made one status item");
    PASS([[clock autosaveName] isEqualToString:@"io.github.gershwin-desktop.statusitem.clock"],
         "named after the bundle");
    PASS(IsTime([[clock button] title]), "showing the time");
    PASS(([clock behavior] & NSStatusItemBehaviorRemovalAllowed) != 0,
         "Menu's own items may be taken off the bar by the person");
    PASS([clock length] > 0.0, "at a fixed width, so the bar does not move each minute");
    [host layoutNow];
    NSMenuItem *entry = EntryFor(host, clock);
    PASS(entry != nil && [[entry title] isEqualToString:[[clock button] title]],
         "the strip shows the clock's time");
    PASS([entry submenu] == [clock menu] && [clock menu] != nil,
         "with the clock's menu as its dropdown");
    NSRect rect = [StripView(host) rectOfItemAtIndex:[[StripView(host) menu] indexOfItem:entry]];
    PASS(fabs(NSWidth(rect) - [clock length]) < 0.5, "as wide as the item asks");
    PASS(bar->lastWidth >= [clock length], "the strip takes the room it needs from the bar");
    [[clock button] setTitle:@"12:00"];
    BOOL raised = NO;
    @try {
        [host layoutNow];
        [host layoutNow];
    } @catch (NSException *exception) {
        raised = YES;
    }
    PASS(!raised, "built again, its menu moves to the new strip (Q372)");
    PASS([[EntryFor(host, clock) title] isEqualToString:@"12:00"]
         && [EntryFor(host, clock) submenu] == [clock menu], "showing the change");
    NSMenu *menu = [clock menu];
    NSMenuItem *world = [menu itemAtIndex:2];
    PASS([[world title] isEqualToString:@"Weltzeituhr"]
         && [[[menu itemAtIndex:[menu numberOfItems] - 1] title]
                isEqualToString:@"Einstellungen für Datum und Uhrzeit öffnen..."]
         && [[[clock button] toolTip] isEqualToString:@"Datum und Uhrzeit"],
         "in German: World Clock, the pane and the tool tip");
    [(id)[[world submenu] delegate] menuNeedsUpdate:[world submenu]];
    BOOL tokio = NO;
    for (NSMenuItem *row in [[world submenu] itemArray]) {
        tokio = tokio || [[row title] hasPrefix:@"Tokio "];
    }
    PASS(tokio, "and the world clock's cities");
    /* A date formatter loads the locale's calendar data (about 3 MB
       resident), so the Clock makes it when its menu first opens. */
    NSMenuItem *date = [menu itemAtIndex:0];
    [(id)[menu delegate] menuNeedsUpdate:menu];
    PASS([[date title] length] == 0,
         "no date while the menu was only built or updated, not opened");
    [(id)[menu delegate] menuWillOpen:menu];
    NSString *year = [NSString stringWithFormat:@"%ld",
        (long)[[NSCalendarDate calendarDate] yearOfCommonEra]];
    PASS([[date title] rangeOfString:year].location != NSNotFound,
         "the full date once it opens");
    [(id)[menu delegate] menuDidClose:menu];
    MBTestUseLanguage(@"English", [NSBundle bundleWithPath:path]);
    END_SET("the Clock bundle")

    START_SET("order, visibility and width")
    NSStatusItem *clock = [SBStatusBarItems(statusBar) objectAtIndex:0];
    NSStatusItem *alpha = [statusBar statusItemWithLength:60.0];
    [alpha setAutosaveName:@"org.example.alpha"];
    [[alpha button] setTitle:@"Alpha"];
    [host layoutNow];
    NSArray *entries = Entries(host);
    PASS([entries count] == 2 && [[entries objectAtIndex:0] representedObject] == alpha,
         "a new item appears left of the others");
    PASS(SBStatusItemSavedPosition(alpha) != nil
         && [SBStatusItemSavedPosition(alpha) integerValue] < [SBStatusItemSavedPosition(clock) integerValue],
         "and its place is saved, so the order holds at the next start");
    PASS(fabs(NSWidth([StripView(host) rectOfItemAtIndex:0]) - 60.0) < 0.5,
         "a fixed length is the item's whole width");
    [alpha setVisible:NO];
    [host layoutNow];
    PASS(EntryFor(host, alpha) == nil, "a hidden item leaves the strip");
    NSDictionary *report = nil;
    for (NSDictionary *one in [host inspectorItems]) {
        if ([one[@"identifier"] isEqualToString:@"org.example.alpha"]) {
            report = one;
        }
    }
    PASS([report[@"hidden"] boolValue], "and the inspector says so");
    [alpha setVisible:YES];
    [host layoutNow];
    PASS([[Entries(host) objectAtIndex:0] representedObject] == alpha,
         "and comes back at its place (Q373)");
    [alpha setLength:0.0];
    [host layoutNow];
    PASS(EntryFor(host, alpha) == nil, "an item of zero length takes no room");
    [alpha setLength:60.0];
    END_SET("order, visibility and width")

    START_SET("a click")
    NSStatusItem *alpha = [SBStatusBarItems(statusBar) objectAtIndex:1];
    Clicks *clicks = [[Clicks new] autorelease];
    [[alpha button] setTarget:clicks];
    [[alpha button] setAction:@selector(clicked:)];
    [host layoutNow];
    NSMenuItem *entry = EntryFor(host, alpha);
    PASS([entry submenu] == nil, "an item without a menu has no dropdown");
    [[entry target] performSelector:[entry action] withObject:entry];
    PASS(clicks->count == 1, "choosing it sends the item's action");
    END_SET("a click")

    START_SET("overflow")
    bar->barWidth = 220;
    [host layoutNow];
    NSArray *entries = Entries(host);
    NSMenuItem *overflow = [entries count] > 0 ? [entries objectAtIndex:0] : nil;
    PASS([[overflow title] isEqualToString:@"«"], "short of room the strip starts with the overflow item");
    PASS([[[overflow submenu] itemArray] count] == 1
         && [[[[overflow submenu] itemArray] objectAtIndex:0] representedObject]
                == [SBStatusBarItems(statusBar) objectAtIndex:1],
         "offering the leftmost item");
    PASS([[SBStatusBarItems(statusBar) objectAtIndex:1] isVisible], "which stays visible (Q374)");
    bar->barWidth = 1024;
    [host layoutNow];
    PASS([Entries(host) count] == 2, "with room again everything is back on the strip");
    END_SET("overflow")

    START_SET("an open menu")
    __block int began = 0;
    __block int ended = 0;
    host.trackingChanged = ^(BOOL start) {
        if (start) {
            began++;
        } else {
            ended++;
        }
    };
    NSStatusItem *clock = [SBStatusBarItems(statusBar) objectAtIndex:0];
    NSMenu *stripMenu = [StripView(host) menu];
    [[NSNotificationCenter defaultCenter] postNotificationName:NSMenuDidBeginTrackingNotification
                                                        object:stripMenu];
    PASS(began == 1, "a strip menu tracking takes the keyboard");
    [[clock button] setTitle:@"12:01"];
    [host layoutNow];
    PASS([[EntryFor(host, clock) title] isEqualToString:@"12:00"],
         "while it is open the strip is not built again (Q378)");
    [[NSNotificationCenter defaultCenter] postNotificationName:NSMenuDidEndTrackingNotification
                                                        object:stripMenu];
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    PASS(ended == 1, "tracking ended gives the keyboard back");
    PASS([[EntryFor(host, clock) title] isEqualToString:@"12:01"], "and the change shows");
    END_SET("an open menu")

    START_SET("a highlighted item")
    NSStatusItem *alpha = [SBStatusBarItems(statusBar) objectAtIndex:1];
    NSImage *icon = [[[NSImage alloc] initWithSize:NSMakeSize(8, 8)] autorelease];
    [icon lockFocus];
    [[NSColor blackColor] set];
    NSRectFill(NSMakeRect(2, 2, 4, 4));
    [icon unlockFocus];
    [icon setName:@"t_StatusItemsHost icon"];
    [[alpha button] setImage:icon];
    [host layoutNow];
    NSMenuView *view = StripView(host);
    NSInteger index = [[view menu] indexOfItem:EntryFor(host, alpha)];
    [view setHighlightedItemIndex:index];
    NSImage *lit = [EntryFor(host, alpha) image];
    PASS(lit != nil && lit != icon, "a highlighted item's named image is tinted (Q363)");
    NSColor *pixel = [[[lit representations] objectAtIndex:0] colorAtX:3 y:3];
    NSColor *wanted = [[NSColor selectedMenuItemTextColor] colorUsingColorSpaceName:NSDeviceRGBColorSpace];
    PASS(fabs([pixel redComponent] - [wanted redComponent]) < 0.02
         && fabs([pixel blueComponent] - [wanted blueComponent]) < 0.02,
         "in the theme's highlighted text color");
    [view setHighlightedItemIndex:-1];
    PASS([EntryFor(host, alpha) image] == icon, "and shown as it is again without the highlight");
    NSImage *other = [[[NSImage alloc] initWithSize:NSMakeSize(8, 8)] autorelease];
    [[alpha button] setAlternateImage:other];
    [host layoutNow];
    view = StripView(host);
    [view setHighlightedItemIndex:index];
    PASS([EntryFor(host, alpha) image] == other, "an alternate image is shown while highlighted");
    [view setHighlightedItemIndex:-1];
    [[alpha button] setAlternateImage:nil];
    [[alpha button] setImage:other];
    [host layoutNow];
    view = StripView(host);
    [view setHighlightedItemIndex:index];
    PASS([EntryFor(host, alpha) image] == other, "an image without a name is left alone");
    [view setHighlightedItemIndex:-1];
    [[alpha button] setImage:nil];
    END_SET("a highlighted item")

    START_SET("the menu's delegate")
    NSStatusItem *alpha = [SBStatusBarItems(statusBar) objectAtIndex:1];
    MenuWatcher *watcher = [[MenuWatcher new] autorelease];
    NSMenu *menu = [[[NSMenu alloc] initWithTitle:@"Alpha"] autorelease];
    [menu addItemWithTitle:@"One" action:NULL keyEquivalent:@""];
    [menu setDelegate:watcher];
    [alpha setMenu:menu];
    [host layoutNow];
    NSMenuView *view = StripView(host);
    [view attachSubmenuForItemAtIndex:[[view menu] indexOfItem:EntryFor(host, alpha)]];
    PASS(watcher->opened == 1 && watcher->closed == 0, "an item's menu opening tells its delegate");
    [view detachSubmenu];
    [view detachSubmenu];
    PASS(watcher->opened == 1 && watcher->closed == 1, "and its closing, once");
    [alpha setMenu:nil];
    [host layoutNow];
    [alpha popUpStatusItemMenu:menu];
    PASS(watcher->opened == 2, "a menu popped up under the item tells it too");
    [[NSNotificationCenter defaultCenter] postNotificationName:NSMenuDidEndTrackingNotification
                                                        object:menu];
    PASS(watcher->closed == 2, "and when it is done");
    [menu close];
    END_SET("the menu's delegate")

    START_SET("Command-drag")
    NSStatusItem *clock = [SBStatusBarItems(statusBar) objectAtIndex:0];
    NSStatusItem *alpha = [SBStatusBarItems(statusBar) objectAtIndex:1];
    [host layoutNow];
    NSMenuView *view = StripView(host);
    PASS([[Entries(host) objectAtIndex:0] representedObject] == alpha, "alpha stands left of the clock");
    CommandDrag(view, 0, NSMakePoint(NSMaxX([view rectOfItemAtIndex:1]) + 10, 10));
    PASS([[Entries(host) objectAtIndex:1] representedObject] == alpha,
         "dragged past the clock with Command it stands right of it");
    PASS([SBStatusItemSavedPosition(alpha) integerValue] > [SBStatusItemSavedPosition(clock) integerValue],
         "and its place is saved, so it keeps it after a restart");
    view = StripView(host);
    PASS(fabs(NSMinX([view rectOfItemAtIndex:1]) - NSMinX([view restingRectOfItemAtIndex:1])) > 0.5,
         "it slides from where it was dropped (Q386)");
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.6]];
    PASS(fabs(NSMinX([view rectOfItemAtIndex:1]) - NSMinX([view restingRectOfItemAtIndex:1])) < 0.5,
         "and comes to rest at its place");
    /* The strip may have been built again meanwhile (the clock ticked). */
    view = StripView(host);
    [clock setBehavior:0];
    CommandDrag(view, 0, NSMakePoint(NSMidX([view rectOfItemAtIndex:0]), -60));
    [clock setBehavior:NSStatusItemBehaviorRemovalAllowed];
    PASS([clock isVisible] && [Entries(host) count] == 2,
         "an item whose behavior does not allow removal springs back");
    [alpha setBehavior:NSStatusItemBehaviorRemovalAllowed];
    view = StripView(host);
    CommandDrag(view, 1, NSMakePoint(NSMidX([view rectOfItemAtIndex:1]), -60));
    PASS(![alpha isVisible] && EntryFor(host, alpha) == nil,
         "one that allows it leaves the bar when dragged off");
    PASS([[defaults objectForKey:@"StatusItem Visible org.example.alpha"] respondsToSelector:@selector(boolValue)]
         && ![defaults boolForKey:@"StatusItem Visible org.example.alpha"],
         "and is saved as hidden, which the pane shows unticked");
    [alpha setVisible:YES];
    [alpha setBehavior:0];
    [host layoutNow];
    END_SET("Command-drag")

    START_SET("the session's own list")
    NSDictionary *arguments = [defaults volatileDomainForName:NSArgumentDomain];
    [defaults removeVolatileDomainForName:NSArgumentDomain];
    [defaults setVolatileDomain:@{@"GSMenuExtraEnabled": @[]} forName:NSArgumentDomain];
    [host layoutNow];
    PASS([Entries(host) count] == 0, "an empty list on the command line shows no items");
    PASS(![[SBStatusBarItems(statusBar) objectAtIndex:0] isVisible],
         "their items read as hidden, so their refreshes stop");
    PASS([[defaults persistentDomainForName:[[NSProcessInfo processInfo] processName]]
             objectForKey:@"StatusItem Visible org.example.alpha"] == nil
         || [defaults boolForKey:@"StatusItem Visible org.example.alpha"],
         "and saves nothing");
    [defaults removeVolatileDomainForName:NSArgumentDomain];
    [defaults setVolatileDomain:(arguments ?: @{}) forName:NSArgumentDomain];
    [host layoutNow];
    PASS([Entries(host) count] == 2, "without it they are back");
    END_SET("the session's own list")

    START_SET("moving the settings of earlier releases")
    NSString *clockName = @"io.github.gershwin-desktop.statusitem.clock";
    NSString *placeKey = [@"StatusItem Position " stringByAppendingString:clockName];
    host.oldSettingsDomain = @"org.example.EarlierMenu";
    NSString *cpuPlaceKey = @"StatusItem Position io.github.gershwin-desktop.statusitem.cpu";
    NSString *cpuShownKey = @"StatusItem Visible io.github.gershwin-desktop.statusitem.cpu";
    /* Earlier runs may have left these; the move starts from none saved. */
    [defaults removeObjectForKey:placeKey];
    [defaults removeObjectForKey:@"StatusItem Settings Moved"];
    [defaults setObject:@7 forKey:cpuPlaceKey];
    [defaults setBool:YES forKey:cpuShownKey];
    [defaults setPersistentDomain:@{@"GSMenuExtraOrder": @[ @"io.github.gershwin-desktop.menuextra.clock",
                                                             @"io.github.gershwin-desktop.menuextra.cpu" ],
                                    @"GSMenuExtraEnabled": @[ @"io.github.gershwin-desktop.menuextra.clock" ]}
                          forName:@"org.example.EarlierMenu"];
    [host loadBundles];
    PASS([defaults objectForKey:placeKey] != nil && [defaults integerForKey:placeKey] == 0,
         "the saved menu extras' order is written as the status items' places");
    PASS([defaults integerForKey:cpuPlaceKey] == 7 && [defaults boolForKey:cpuShownKey],
         "a place or choice already saved under the status item's name stays as it is");
    PASS([defaults boolForKey:@"StatusItem Settings Moved"], "and noted as done");
    [defaults removeObjectForKey:cpuPlaceKey];
    [defaults removeObjectForKey:cpuShownKey];
    [defaults setPersistentDomain:@{@"GSMenuExtraOrder": @[ @"x", @"io.github.gershwin-desktop.menuextra.clock" ]}
                          forName:@"org.example.EarlierMenu"];
    /* Compared with the count before, since the installed items differ
       from one system to the next. */
    NSUInteger loadedBefore = [SBStatusBarItems(statusBar) count];
    [host loadBundles];
    PASS([defaults integerForKey:placeKey] == 0, "only once");
    PASS([SBStatusBarItems(statusBar) count] == loadedBefore, "a bundle already loaded is not loaded again");
    END_SET("moving the settings of earlier releases")

    START_SET("the pane's choice (Q377)")
    NSString *cpu = @"io.github.gershwin-desktop.statusitem.cpu";
    NSStatusItem *item = nil;
    for (NSStatusItem *one in SBStatusBarItems(statusBar)) {
        item = [SBStatusItemSavedName(one) isEqualToString:cpu] ? one : item;
    }
    NSUInteger loaded = [SBStatusBarItems(statusBar) count];
    if (item == nil) {
        printf("SKIP: the pane's choice needs CPU.bundle installed\n");
    } else {
        /* As the pane writes it: the one key in Menu's domain, which is
           this tool's own here. */
        NSString *domainName = [[NSProcessInfo processInfo] processName];
        NSString *shownKey = [@"StatusItem Visible " stringByAppendingString:cpu];
        NSMutableDictionary *domain = [NSMutableDictionary dictionaryWithDictionary:
            [defaults persistentDomainForName:domainName]];
        domain[shownKey] = @NO;
        [defaults setPersistentDomain:domain forName:domainName];
        [host performSelector:@selector(itemsChangedElsewhere:) withObject:nil];
        PASS(![item isVisible], "an item the pane unticked is hidden");
        domain[shownKey] = @YES;
        [defaults setPersistentDomain:domain forName:domainName];
        [host performSelector:@selector(itemsChangedElsewhere:) withObject:nil];
        PASS([item isVisible], "one it ticked shows");
        [defaults setPersistentDomain:@{@"GSMenuExtraEnabled": @[ @"io.github.gershwin-desktop.menuextra.clock" ]}
                              forName:@"org.example.EarlierMenu"];
        [host performSelector:@selector(itemsChangedElsewhere:) withObject:nil];
        PASS([item isVisible], "once moved, the menu extras' list changes nothing any more");
        PASS([SBStatusBarItems(statusBar) count] == loaded, "and the folders searched again load nothing twice (Q382)");
    }
    [defaults removePersistentDomainForName:@"org.example.EarlierMenu"];
    END_SET("the pane's choice (Q377)")

    [defaults removePersistentDomainForName:[[NSProcessInfo processInfo] processName]];
    [host release];
    MBTestXvfbStop(xvfb);
    [pool release];
    return 0;
}
