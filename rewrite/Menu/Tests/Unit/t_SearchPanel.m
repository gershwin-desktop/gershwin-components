/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The search box (S7) on a private Xvfb: where it opens, the results
   hung under it as one piece, the keys (Up, Down, Return, Escape, the
   editing keys of Q335), choosing a result, the keyboard taken from the
   key grabs and given back, and which focus losses close it (Q307, Q317,
   Q331). */

#import <AppKit/AppKit.h>
#import <GNUstepGUI/GSTheme.h>
#import "Testing.h"
#import "MBMenuNode.h"
#import "MBSearchPanel.h"
#import "MBTestXvfb.h"

static MBMenuNode *Leaf(NSString *title, NSString *key)
{
    return [MBMenuNode itemWithTitle:title role:MBMenuRoleItem keyEquivalent:key
                           modifiers:key != nil ? NSCommandKeyMask : 0 enabled:YES
                               token:@{@"native": title}];
}

static NSArray *Bar(void)
{
    return @[ [MBMenuNode submenuWithTitle:@"File" role:MBMenuRoleSubmenu
                                  children:@[ Leaf(@"Open...", @"o"), Leaf(@"Open Recent", nil),
                                              Leaf(@"Close", @"w") ]
                                     token:nil],
              [MBMenuNode submenuWithTitle:@"View" role:MBMenuRoleSubmenu
                                  children:@[ Leaf(@"Zoom Open", nil) ]
                                     token:nil] ];
}

/* Runs the run loop for a moment, so timers and notifications arrive. */
static void Spin(NSTimeInterval seconds)
{
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

static void Key(NSWindow *window, NSString *characters, NSUInteger modifiers)
{
    NSEvent *event = [NSEvent keyEventWithType:NSKeyDown location:NSZeroPoint
                                 modifierFlags:modifiers timestamp:0
                                  windowNumber:[window windowNumber] context:nil
                                    characters:characters charactersIgnoringModifiers:characters
                                     isARepeat:NO keyCode:0];
    [window sendEvent:event];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    pid_t xvfb = MBTestXvfbStart();
    if (xvfb == 0) {
        printf("SKIP: no Xvfb for the search box\n");
        [pool release];
        return 0;
    }
    /* Frames in points: the scale a user chose does not apply. */
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSMutableDictionary *arguments = [[[defaults volatileDomainForName:NSArgumentDomain]
                                          mutableCopy] autorelease];
    [arguments setObject:@1 forKey:@"GSScaleFactor"];
    [defaults removeVolatileDomainForName:NSArgumentDomain];
    [defaults setVolatileDomain:arguments forName:NSArgumentDomain];
    [NSApplication sharedApplication];
    NSRect bar = NSMakeRect(0, 746, 1024, 22);
    MBSearchPanel *search = [[[MBSearchPanel alloc] init] autorelease];
    search.menus = Bar();
    __block NSMutableArray *taken = [NSMutableArray array];
    __block MBMenuNode *chosen = nil;
    search.keyboardTaken = ^(BOOL yes) {
        [taken addObject:@(yes)];
    };
    search.choose = ^(MBMenuNode *node) {
        chosen = node;
    };

    START_SET("the box under the bar (Q310, Q319)")
        [search openBelowBar:bar];
        NSWindow *box = search.box;
        CGFloat row = [[GSTheme theme] menuItemHeight];
        PASS(search.isOpen && box != nil && [box isVisible], "it opens");
        PASS(NSEqualRects([box frame], NSMakeRect(8, 746 - row, 200, row)),
             "one menu row high, under the bar's real bottom edge, 8 px in from its left");
        PASS([box isKindOfClass:[NSWindow class]] && ![box isKindOfClass:[NSPanel class]],
             "a plain window, not a panel the theme types as a dialog");
        PASS([box canBecomeKeyWindow] && ![box canBecomeMainWindow],
             "it takes the keyboard without becoming main (Q311)");
        PASS_EQUAL(taken, (@[ @YES ]), "the key grabs give up the keyboard (Q254)");
        PASS(!search.results || ![[search.results window] isVisible], "no results yet");
    END_SET("the box under the bar (Q310, Q319)")

    START_SET("results hung under the box (Q324, Q329, Q330)")
        [search searchFor:@"open"];
        NSWindow *box = search.box;
        NSWindow *list = [search.results window];
        PASS(list != nil && [list isVisible], "typing shows the results");
        PASS([search.results numberOfItems] == 4, "three results, one separator (File, View)");
        PASS_EQUAL([[search.results itemAtIndex:0] title], @"File \u25B7 Open...",
                   "a result shows its menu path");
        PASS_EQUAL([[search.results itemAtIndex:0] keyEquivalent], @"o", "and its key");
        PASS([[search.results itemAtIndex:2] isSeparatorItem], "View's result stands apart");
        PASS(fabs(NSMaxY([list frame]) - NSMinY([box frame])) < 0.5,
             "the list hangs right under the box");
        PASS(fabs(NSWidth([list frame]) - NSWidth([box frame])) < 0.5
             && fabs(NSMinX([list frame]) - NSMinX([box frame])) < 0.5,
             "box and list are as wide as each other, one straight edge");
        PASS([search highlightedRow] == 0, "the first result is highlighted, so Return works");
        CGFloat width = NSWidth([box frame]);
        [search searchFor:@"open r"];
        [search searchFor:@"open"];
        PASS(fabs(NSWidth([search.box frame]) - width) <= 1, "typing does not widen the box");
        [search searchFor:@"nothing like it"];
        PASS(![[search.results window] isVisible], "no match: no empty list left up (Q316)");
        PASS(NSWidth([search.box frame]) == 200, "and the box is narrow again");
    END_SET("results hung under the box (Q324, Q329, Q330)")

    START_SET("the keys (Q312, Q313, Q314, Q335)")
        [search searchFor:@"open"];
        NSWindow *box = search.box;
        Key(box, [NSString stringWithFormat:@"%C", (unichar)NSDownArrowFunctionKey], 0);
        PASS([search highlightedRow] == 1, "Down moves to the next result");
        Key(box, [NSString stringWithFormat:@"%C", (unichar)NSDownArrowFunctionKey], 0);
        PASS([search highlightedRow] == 3, "and past the separator");
        Key(box, [NSString stringWithFormat:@"%C", (unichar)NSDownArrowFunctionKey], 0);
        PASS([search highlightedRow] == 0, "and around");
        Key(box, [NSString stringWithFormat:@"%C", (unichar)NSUpArrowFunctionKey], 0);
        PASS([search highlightedRow] == 3, "Up goes back around");
        [box makeFirstResponder:[[box contentView] subviews][1]];
        NSText *editor = [box fieldEditor:NO forObject:nil];
        PASS(editor != nil, "the field is being edited");
        [editor setString:@"open"];
        Key(box, @"a", NSCommandKeyMask);
        PASS(NSEqualRanges([editor selectedRange], NSMakeRange(0, 4)),
             "Command-A selects the text although Menu has no Edit menu");
        Key(box, @"\r", 0);
        PASS(!search.isOpen && search.box == nil, "Return closes the box");
        PASS([chosen.title isEqualToString:@"Zoom Open"], "and chooses the highlighted result");
        PASS_EQUAL(taken, (@[ @YES, @NO ]), "the key grabs get the keyboard back");

        chosen = nil;
        [search openBelowBar:bar];
        [search searchFor:@"close"];
        Key(search.box, @"\033", 0);
        PASS(!search.isOpen && chosen == nil, "Escape closes it, choosing nothing");
        [search openBelowBar:bar];
        [search searchFor:@"zoom"];
        [search chooseHighlighted];
        PASS([chosen.title isEqualToString:@"Zoom Open"], "Return without a move chooses the first");
        [search openBelowBar:bar];
        [search searchFor:@"nothing"];
        chosen = nil;
        [search chooseHighlighted];
        PASS(search.isOpen && chosen == nil, "Return with no result does nothing");
        [search close];
    END_SET("the keys (Q312, Q313, Q314, Q335)")

    START_SET("focus losses (Q307, Q317)")
        [search openBelowBar:bar];
        [search activeWindowChanged:0x1234567 pid:1];
        PASS(search.isOpen, "right after opening, the focus moving around does not close it");
        Spin(0.2);
        [search activeWindowChanged:0 pid:0];
        PASS(search.isOpen, "no active window yet is no loss");
        [search activeWindowChanged:(unsigned long)[search.box windowNumber] pid:getpid()];
        PASS(search.isOpen, "a window of Menu itself is no loss");
        [search activeWindowChanged:0x1234567 pid:1];
        PASS(!search.isOpen, "another program's window closes it");
        [search toggleBelowBar:bar];
        PASS(search.isOpen, "Command-Space opens it");
        [search toggleBelowBar:bar];
        PASS(!search.isOpen, "and closes it again");
        [search searchFor:@"open"];
        PASS(search.results == nil, "nothing is shown while it is closed (Q331)");
    END_SET("focus losses (Q307, Q317)")

    START_SET("the menus change while it is open")
        [search openBelowBar:bar];
        [search searchFor:@"zqx"];
        PASS(![[search.results window] isVisible], "nothing matches yet");
        search.menus = @[ [MBMenuNode submenuWithTitle:@"File" role:MBMenuRoleSubmenu
                                              children:@[ Leaf(@"Zqx Save", @"s") ] token:nil] ];
        PASS([[search.results window] isVisible] && [search.results numberOfItems] == 1,
             "new menus (a submenu a program filled when asked) are searched at once");
        [search close];
    END_SET("the menus change while it is open")

    MBTestXvfbStop(xvfb);
    [pool release];
    return 0;
}
