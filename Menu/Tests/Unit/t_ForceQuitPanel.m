/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The Force Quit panel (Q289-Q299, Q399): its content and layout, the
   rows of the programs with windows and of the hogs, the choice kept by
   pid while rows shift, the button following the choice, SIGKILL only
   after the caution alert, a process already gone, a killed hog leaving
   the list, Escape and Command-W; and the programs found in window
   records.  Stand-ins give the programs, the hogs, the alert and kill(2).
   Starts a private Xvfb. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MBForceQuitPanel.h"
#import "MBRunningApplications.h"
#import "MBTestXvfb.h"
#import "GSTestPlainTheme.h"

#include <errno.h>

/* Kept past each set's own pool (the old ones leak, in a test). */
static NSArray *Applications = nil;
static NSArray *Hogs = nil;
static int SourceCalls = 0;
static BOOL ConfirmAnswer = NO;
static NSString *Confirmed = nil;
static NSMutableArray *Killed = nil;
static int KillResult = 0;

static NSDictionary *App(NSString *name, int pid)
{
    return [NSDictionary dictionaryWithObjectsAndKeys:name, @"name",
            [NSNumber numberWithInt:pid], @"pid", nil];
}

static NSDictionary *Hog(NSString *name, int pid, NSString *reason)
{
    return [NSDictionary dictionaryWithObjectsAndKeys:name, @"name",
            [NSNumber numberWithInt:pid], @"pid", reason, @"reason", nil];
}

static NSArray *Names(MBForceQuitPanel *panel)
{
    return [panel.rows valueForKey:@"name"];
}

static NSString *SelectedName(MBForceQuitPanel *panel)
{
    NSInteger row = [panel.tableView selectedRow];
    return row < 0 ? nil : [[panel.rows objectAtIndex:row] objectForKey:@"name"];
}

static void Select(MBForceQuitPanel *panel, NSString *name)
{
    NSUInteger index = [Names(panel) indexOfObject:name];
    [panel.tableView selectRowIndexes:[NSIndexSet indexSetWithIndex:index] byExtendingSelection:NO];
}

static NSEvent *Key(NSWindow *window, NSString *key, NSUInteger modifiers)
{
    return [NSEvent keyEventWithType:NSKeyDown location:NSZeroPoint modifierFlags:modifiers
                           timestamp:0 windowNumber:[window windowNumber] context:nil
                          characters:key charactersIgnoringModifiers:key isARepeat:NO keyCode:0];
}

static NSTextField *FieldWithPrefix(NSView *view, NSString *prefix)
{
    for (NSView *subview in [view subviews]) {
        if ([subview isKindOfClass:[NSTextField class]]
            && [[(NSTextField *)subview stringValue] hasPrefix:prefix]) {
            return (NSTextField *)subview;
        }
    }
    return nil;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    START_SET("the programs with windows (Q294)");
    NSArray *records = [NSArray arrayWithObjects:
        [NSDictionary dictionaryWithObjectsAndKeys:@"TextEdit", @"class", [NSNumber numberWithInt:7], @"pid", nil],
        [NSDictionary dictionaryWithObjectsAndKeys:@"TextEdit", @"class", [NSNumber numberWithInt:7], @"pid", nil],
        [NSDictionary dictionaryWithObjectsAndKeys:@"Chromium", @"class", [NSNumber numberWithInt:9], @"pid", nil],
        [NSDictionary dictionaryWithObjectsAndKeys:@"NoPid", @"class", [NSNumber numberWithInt:0], @"pid", nil],
        [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:11], @"pid", nil], nil];
    PASS_EQUAL(MBRunningApplicationsFromRecords(records),
               ([NSArray arrayWithObjects:App(@"TextEdit", 7), App(@"Chromium", 9), nil]),
               "one per process, by WM_CLASS class, only those telling class and pid");
    END_SET("the programs with windows (Q294)");

    pid_t server = MBTestXvfbStart();
    if (server == 0) {
        printf("SKIP: no Xvfb\n");
        [pool release];
        return 0;
    }
    GSTestUsePlainTheme();
    [NSApplication sharedApplication];
    Killed = [NSMutableArray new];

    MBForceQuitPanel *panel = [[MBForceQuitPanel alloc] init];
    NSPanel *window;
    NSButton *button;
    panel.applicationsSource = ^(void (^deliver)(NSArray *)) {
        SourceCalls++;
        deliver(Applications);
    };
    panel.hogsSource = ^NSArray *(void) {
        return Hogs;
    };
    panel.confirmForceQuit = ^BOOL(NSString *name) {
        [Confirmed release];
        Confirmed = [name copy];
        return ConfirmAnswer;
    };
    panel.killProcess = ^int(pid_t pid) {
        [Killed addObject:[NSNumber numberWithInt:pid]];
        return KillResult;
    };

    START_SET("content and layout");
    window = panel.panel;
    NSView *content = [window contentView];
    PASS_EQUAL([window title], @"Force Quit Applications", "the title");
    PASS([window level] == NSFloatingWindowLevel, "it floats above the hung program (Q289)");
    PASS([window isOneShot] && ![window hidesOnDeactivate], "one-shot, and stays when Menu is not active");
    PASS(NSEqualSizes([content frame].size, NSMakeSize(400, 320)), "400 by 320");
    NSTextField *message = FieldWithPrefix(content, @"If an application does not respond");
    NSTextField *hint = FieldWithPrefix(content, @"You can open this window by pressing");
    PASS(message != nil && NSEqualRects([message frame], NSMakeRect(24, 271, 352, 34)),
         "the message at the top");
    button = panel.forceQuitButton;
    PASS_EQUAL([button title], @"Force Quit", "the button");
    PASS(NSMaxX([button frame]) == 376 && NSWidth([button frame]) >= 100
         && NSWidth([button frame]) >= [[button cell] cellSize].width
         && NSMinY([button frame]) == 24 && NSHeight([button frame]) == 20,
         "at the bottom right, as wide as its title needs (Q299)");
    PASS(hint != nil && NSMinX([hint frame]) == 24 && NSMinY([hint frame]) == 20
         && NSMaxX([hint frame]) == NSMinX([button frame]) - 12, "the hint beside it");
    NSScrollView *scroll = [panel.tableView enclosingScrollView];
    PASS(NSEqualRects([scroll frame], NSMakeRect(24, 60, 352, 203)), "the list between them");
    PASS([panel.tableView rowHeight] == 22 && [[panel.tableView tableColumns] count] == 3
         && [panel.tableView headerView] == nil, "rows of 22 points: icon, name, detail");
    END_SET("content and layout");

    START_SET("the rows (Q290, Q291)");
    Applications = [[NSArray alloc] initWithObjects:App(@"Terminal", 104), App(@"TextEdit", 101),
                    App(@"Ink", 120), nil];
    Hogs = [[NSArray alloc] initWithObjects:Hog(@"spin", 300, @"99% CPU"), Hog(@"Ink", 120, @"70% Memory"), nil];
    [panel showPanel:nil];
    PASS([window isVisible] && SourceCalls == 1, "showing it asks for the programs");
    PASS_EQUAL(Names(panel), ([NSArray arrayWithObjects:@"Ink", @"Terminal", @"TextEdit", @"spin", nil]),
               "programs by name, then the hogs without a window");
    PASS_EQUAL([[panel.rows objectAtIndex:0] objectForKey:@"detail"], @"70% Memory",
               "a program that hogs says why");
    PASS_EQUAL([panel.tableView.dataSource tableView:panel.tableView
                         objectValueForTableColumn:[[panel.tableView tableColumns] objectAtIndex:2]
                                               row:3], @"99% CPU", "so does a hog");
    PASS_EQUAL(SelectedName(panel), @"Ink", "the first row is chosen");
    PASS([button isEnabled], "and the button can be pressed");
    Select(panel, @"Terminal");
    Applications = [[NSArray alloc] initWithObjects:App(@"Terminal", 104), App(@"TextEdit", 101),
                    App(@"Ink", 120), App(@"Aardvark", 130), App(@"Browser", 140), nil];
    [panel refresh];
    PASS(SourceCalls == 2 && [panel.rows count] == 6, "a tick asks again and shows the new programs");
    PASS_EQUAL(SelectedName(panel), @"Terminal", "the choice follows its pid as rows shift");
    Applications = [[NSArray alloc] initWithObjects:App(@"TextEdit", 101), nil];
    [panel refresh];
    PASS([panel.tableView selectedRow] < 0 && ![button isEnabled],
         "the chosen program gone: nothing chosen, the button off");
    END_SET("the rows (Q290, Q291)");

    START_SET("Force Quit (Q296-Q298)");
    Applications = [[NSArray alloc] initWithObjects:App(@"TextEdit", 101), nil];
    [panel refresh];
    Select(panel, @"TextEdit");
    ConfirmAnswer = NO;
    [panel forceQuit:nil];
    PASS_EQUAL(Confirmed, @"TextEdit", "the caution alert names the program");
    PASS([Killed count] == 0, "Cancel kills nothing");
    ConfirmAnswer = YES;
    KillResult = ESRCH;
    [panel forceQuit:nil];
    PASS_EQUAL(Killed, [NSArray arrayWithObject:[NSNumber numberWithInt:101]],
               "Force Quit kills its pid; one already gone is no error (Q297)");
    Select(panel, @"spin");
    KillResult = 0;
    [panel forceQuit:nil];
    PASS(![Names(panel) containsObject:@"spin"], "a killed hog leaves the list at once");
    END_SET("Force Quit (Q296-Q298)");

    START_SET("closing (Q399)");
    PASS(![window performKeyEquivalent:Key(window, @"w", 0)] && [window isVisible],
         "a plain w leaves it open");
    PASS([window performKeyEquivalent:Key(window, @"w", NSCommandKeyMask)] && ![window isVisible],
         "Command-W closes it");
    [panel showPanel:nil];
    PASS([window isVisible], "it opens again");
    [window sendEvent:Key(window, @"\033", 0)];
    PASS(![window isVisible], "Escape closes it, though the list has the keyboard");
    END_SET("closing (Q399)");

    [panel release];
    MBTestXvfbStop(server);
    [pool release];
    return 0;
}
