/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Every documented member of the status bar interface as libStatusBar
   completes it: the system bar, lengths, the button, visibility and its
   observers, the autosave name and what it keeps, behavior and removal by
   the person, menu versus action on a click, removal by the program, and
   the deprecated members that act through the button.  Needs DISPLAY (a
   private X server; the toolkit makes the button's font there). */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "StatusBarHost.h"

static NSUInteger changes;

@interface Watcher : NSObject
{
@public
    NSUInteger visibleChanges;
    NSUInteger popUps;
    NSUInteger clicks;
    NSUInteger doubleClicks;
    NSMenu *poppedMenu;
}
@end

@implementation Watcher
- (void)barChanged:(NSNotification *)n
{
    changes++;
}
- (void)poppedUp:(NSNotification *)n
{
    popUps++;
    poppedMenu = [[n userInfo] objectForKey:SBStatusItemMenuKey];
}
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change
                       context:(void *)context
{
    if ([path isEqualToString:@"visible"]) {
        visibleChanges++;
    }
}
- (void)clicked:(id)sender
{
    clicks++;
}
- (void)doubleClicked:(id)sender
{
    doubleClicks++;
}
@end

static NSString *VisibleKey(NSString *name)
{
    return [SBStatusItemVisibleKeyPrefix stringByAppendingString:name];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    if (getenv("DISPLAY") == NULL || *getenv("DISPLAY") == '\0') {
        printf("SKIP: t_StatusBar needs DISPLAY set to a private X server\n");
        [pool release];
        return 0;
    }
    [NSApplication sharedApplication];
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults removePersistentDomainForName:[[NSProcessInfo processInfo] processName]];
    /* Saved before the items exist: the third automatic name and a
       program's own name come back hidden. */
    [defaults setBool:NO forKey:VisibleKey(@"Item-3")];
    [defaults setBool:NO forKey:VisibleKey(@"org.example.hidden")];

    Watcher *watcher = [[Watcher new] autorelease];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:watcher selector:@selector(barChanged:)
               name:SBStatusBarDidChangeNotification object:nil];
    [nc addObserver:watcher selector:@selector(poppedUp:)
               name:SBStatusItemPopUpMenuNotification object:nil];

    START_SET("the system status bar")
    NSStatusBar *bar = [NSStatusBar systemStatusBar];
    PASS(bar != nil, "+systemStatusBar answers with a bar");
    PASS(bar == [NSStatusBar systemStatusBar], "and always the same one");
    PASS([bar isKindOfClass:[NSStatusBar class]], "an NSStatusBar");
    PASS(![bar isVertical], "a horizontal bar");
    PASS([bar thickness] > 0.0, "as thick as a menu bar");
    PASS([SBStatusBarItems(bar) count] == 0, "with no items at first");
    END_SET("the system status bar")

    START_SET("lengths")
    NSStatusBar *bar = [NSStatusBar systemStatusBar];
    NSUInteger before = changes;
    NSStatusItem *variable = [bar statusItemWithLength:NSVariableStatusItemLength];
    PASS(changes == before + 1, "a new item tells the host");
    PASS([SBStatusBarItems(bar) containsObject:variable], "a new item is on the bar at once");
    PASS([variable statusBar] == bar, "an item knows its bar");
    PASS([variable length] == NSVariableStatusItemLength, "the length asked for is kept");
    PASS(SBStatusItemRequestedWidth(variable) == -1.0, "variable: as long as the contents");
    NSStatusItem *square = [bar statusItemWithLength:NSSquareStatusItemLength];
    PASS(SBStatusItemRequestedWidth(square) == [bar thickness], "square: as long as the bar is thick");
    before = changes;
    [square setLength:40.0];
    PASS(changes == before + 1 && [square length] == 40.0, "a new length tells the host");
    PASS(SBStatusItemRequestedWidth(square) == 40.0, "a fixed length is the width");
    [square setLength:-7.0];
    PASS(SBStatusItemRequestedWidth(square) == 0.0, "another negative length counts as 0 (Q365)");
    before = changes;
    [square setLength:-7.0];
    PASS(changes == before, "the same length again changes nothing");
    END_SET("lengths")

    START_SET("the button")
    NSStatusItem *item = [SBStatusBarItems([NSStatusBar systemStatusBar]) objectAtIndex:0];
    NSStatusBarButton *button = [item button];
    PASS(button != nil, "an item has a button");
    PASS([button isKindOfClass:[NSStatusBarButton class]], "an NSStatusBarButton");
    PASS([[button title] isEqualToString:@""], "showing nothing until the program says");
    NSUInteger before = changes;
    [button setTitle:@"12:34"];
    PASS(changes == before + 1, "a title on the button tells the host");
    PASS([[item title] isEqualToString:@"12:34"], "the item's title is the button's");
    [item setTitle:@"12:35"];
    PASS([[button title] isEqualToString:@"12:35"], "and the other way round");
    NSImage *image = [[[NSImage alloc] initWithSize:NSMakeSize(16, 16)] autorelease];
    before = changes;
    [item setImage:image];
    PASS([button image] == image && changes == before + 1, "the image goes to the button");
    [item setAlternateImage:image];
    PASS([button alternateImage] == image, "the alternate image too");
    [item setToolTip:@"the current time"];
    PASS([[button toolTip] isEqualToString:@"the current time"], "the tool tip too");
    [item setAttributedTitle:[[[NSAttributedString alloc] initWithString:@"Clock"] autorelease]];
    PASS([[[item attributedTitle] string] isEqualToString:@"Clock"], "the attributed title too");
    before = changes;
    [button setAppearsDisabled:YES];
    PASS([button appearsDisabled] && changes == before + 1, "looking disabled tells the host");
    PASS([button isEnabled], "and leaves it working");
    [item setEnabled:NO];
    PASS(![button isEnabled] && ![item isEnabled], "enabled is the button's");
    [item setEnabled:YES];
    [button setAppearsDisabled:NO];
    END_SET("the button")

    START_SET("visibility")
    NSStatusBar *bar = [NSStatusBar systemStatusBar];
    NSStatusItem *item = [SBStatusBarItems(bar) objectAtIndex:0];
    PASS([item isVisible], "visible by default");
    [item addObserver:watcher forKeyPath:@"visible" options:0 context:NULL];
    NSUInteger before = changes;
    [item setVisible:NO];
    PASS(![item isVisible] && changes == before + 1, "hiding tells the host");
    PASS(watcher->visibleChanges == 1, "and its observers, once");
    PASS([defaults objectForKey:VisibleKey(@"Item-1")] != nil
         && ![defaults boolForKey:VisibleKey(@"Item-1")], "and is saved under the autosave name");
    [item setVisible:NO];
    PASS(watcher->visibleChanges == 1, "the same value again tells no one");
    [item setVisible:YES];
    PASS([defaults boolForKey:VisibleKey(@"Item-1")], "showing it again is saved too");
    SBStatusItemHideForSession(item, YES);
    PASS(![item isVisible] && watcher->visibleChanges == 3,
         "hidden for the session it reads as hidden, and its observers are told");
    PASS([defaults boolForKey:VisibleKey(@"Item-1")], "while its saved visibility stays");
    SBStatusItemHideForSession(item, NO);
    PASS([item isVisible] && watcher->visibleChanges == 4, "and it shows again after");
    [item removeObserver:watcher forKeyPath:@"visible"];
    NSStatusItem *third = [bar statusItemWithLength:NSVariableStatusItemLength];
    PASS(![third isVisible], "an item made under a saved hidden name starts hidden");
    END_SET("visibility")

    START_SET("the autosave name")
    NSStatusBar *bar = [NSStatusBar systemStatusBar];
    NSArray *items = SBStatusBarItems(bar);
    PASS([[[items objectAtIndex:0] autosaveName] isEqualToString:@"Item-1"],
         "without one the system picks Item-1 for the first item");
    PASS([[[items objectAtIndex:1] autosaveName] isEqualToString:@"Item-2"],
         "and counts the program's items in creation order");
    NSStatusItem *item = [items objectAtIndex:0];
    [item setAutosaveName:@"org.example.hidden"];
    PASS([[item autosaveName] isEqualToString:@"org.example.hidden"], "a program names its item");
    PASS(![item isVisible], "and gets what was saved under the name");
    [item setAutosaveName:@"org.example.fresh"];
    PASS(![item isVisible], "a name with nothing saved changes nothing (Q371)");
    [item setVisible:YES];
    [item setAutosaveName:nil];
    PASS([[item autosaveName] isEqualToString:@"Item-1"], "nil gives the automatic name back");
    PASS(SBStatusItemSavedPosition(item) == nil, "no place saved at first");
    SBStatusItemSavePosition(item, 4);
    PASS([SBStatusItemSavedPosition(item) integerValue] == 4, "a place is saved");
    PASS([defaults objectForKey:VisibleKey(@"Item-1")] != nil,
         "together with the visibility (Q384)");
    SBStatusBarSetNameScope(@"org.example.clock");
    NSStatusItem *first = [bar statusItemWithLength:NSVariableStatusItemLength];
    NSStatusItem *second = [bar statusItemWithLength:NSVariableStatusItemLength];
    SBStatusBarSetNameScope(nil);
    NSStatusItem *own = [bar statusItemWithLength:NSVariableStatusItemLength];
    PASS([[first autosaveName] isEqualToString:@"org.example.clock"],
         "a host's scope names the first item after it");
    PASS([[second autosaveName] isEqualToString:@"org.example.clock Item-2"],
         "and counts the scope's items");
    PASS([[own autosaveName] isEqualToString:@"Item-4"], "the program's own count goes on");
    SBStatusBarSetNameScope(@"org.example.clock");
    NSStatusItem *again = [bar statusItemWithLength:NSVariableStatusItemLength];
    SBStatusBarSetNameScope(nil);
    PASS([[again autosaveName] isEqualToString:@"org.example.clock"],
         "a scope set again counts from its first name (a bundle made afresh)");
    [bar removeStatusItem:again];
    END_SET("the autosave name")

    START_SET("behavior and removal by the person")
    NSStatusItem *item = [SBStatusBarItems([NSStatusBar systemStatusBar]) objectAtIndex:1];
    PASS([item behavior] == 0, "no behavior by default");
    PASS(!SBStatusItemRemoveByUser(item) && [item isVisible], "so the person cannot remove it");
    [item setBehavior:NSStatusItemBehaviorRemovalAllowed];
    PASS([item behavior] == NSStatusItemBehaviorRemovalAllowed, "the behavior is kept");
    PASS(SBStatusItemRemoveByUser(item) && ![item isVisible],
         "with removal allowed the person's removal hides it");
    PASS(NSStatusItemBehaviorRemovalAllowed != NSStatusItemBehaviorTerminationOnRemoval,
         "the options are distinct bits");
    [item setVisible:YES];
    END_SET("behavior and removal by the person")

    START_SET("menu versus action")
    NSStatusItem *item = [SBStatusBarItems([NSStatusBar systemStatusBar]) objectAtIndex:1];
    [[item button] setTarget:watcher];
    [[item button] setAction:@selector(clicked:)];
    PASS([item target] == watcher && [item action] == @selector(clicked:),
         "target and action are the button's");
    PASS(SBStatusItemSendAction(item, 1) && watcher->clicks == 1, "a click sends the action");
    [item setDoubleAction:@selector(doubleClicked:)];
    PASS([item doubleAction] == @selector(doubleClicked:), "the double action is kept");
    PASS(SBStatusItemSendAction(item, 2) && watcher->doubleClicks == 1,
         "a second click sends the double action");
    [item setEnabled:NO];
    PASS(!SBStatusItemSendAction(item, 1) && watcher->clicks == 1, "a disabled item sends nothing");
    [item setEnabled:YES];
    PASS(!SBStatusItemActsOnMouseDown(item), "actions go on mouse up by default");
    PASS([item sendActionOn:NSLeftMouseDownMask] == NSLeftMouseUpMask, "sendActionOn: answers the old mask");
    PASS(SBStatusItemActsOnMouseDown(item), "and can ask for mouse down");
    NSMenu *menu = [[[NSMenu alloc] initWithTitle:@"Clock menu"] autorelease];
    NSUInteger before = changes;
    [item setMenu:menu];
    PASS([item menu] == menu && changes == before + 1, "a menu tells the host");
    [item popUpStatusItemMenu:menu];
    PASS(watcher->popUps == 1 && watcher->poppedMenu == menu, "a pop-up asks the host with the menu");
    [item setMenu:nil];
    PASS([item menu] == nil, "nil takes the menu away");
    NSView *view = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 20, 20)] autorelease];
    [item setView:view];
    PASS([item view] == view, "a custom view is kept");
    [item setHighlightMode:YES];
    PASS([item highlightMode], "the highlight mode is kept");
    END_SET("menu versus action")

    START_SET("removal by the program")
    NSStatusBar *bar = [NSStatusBar systemStatusBar];
    NSStatusItem *item = [[[SBStatusBarItems(bar) objectAtIndex:0] retain] autorelease];
    NSUInteger before = changes;
    [bar removeStatusItem:item];
    PASS(![SBStatusBarItems(bar) containsObject:item] && changes == before + 1,
         "a removed item leaves the bar and tells the host");
    PASS([item statusBar] == nil, "it has no bar any more");
    before = changes;
    [item setTitle:@"gone"];
    PASS(changes == before, "and its changes reach no host");
    [bar removeStatusItem:item];
    PASS(changes == before, "removing it twice does nothing");
    END_SET("removal by the program")

    [defaults removePersistentDomainForName:[[NSProcessInfo processInfo] processName]];
    [pool release];
    return 0;
}
