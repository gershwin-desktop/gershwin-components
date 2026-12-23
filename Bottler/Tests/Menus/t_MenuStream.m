/* t_MenuStream.m - the lines of a helper, whole, in pieces and damaged. */

/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "Testing.h"
#import "BTMenuStream.h"
#import "WindowsMenus/MenuLimits.h"

static NSArray *parsed(BTMenuStream *stream, NSString *text)
{
    NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
    return [stream eventsFromBytes:[data bytes] length:[data length]];
}

static BTMenuEvent *eventAt(NSArray *events, NSUInteger index)
{
    return [events objectAtIndex:index];
}

static BOOL refused(NSString *text)
{
    BTMenuStream *stream = [[[BTMenuStream alloc] init] autorelease];
    return parsed(stream, text) == nil && parsed(stream, @"other\n") == nil;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSString *text = @"other\nactive 65\nmenu 3 65 4194310 1 2\n0 16 1 \u00c4ndern\n1 0 2 Neu\n"
                     @"enabled 65 0\ndone 4 65 changed\ngone 65\n";
    BTMenuStream *stream = [[[BTMenuStream alloc] init] autorelease];
    NSArray *events = parsed(stream, text);
    PASS([events count] == 6, "all messages are there");
    BTMenuEvent *menu = eventAt(events, 2);
    PASS([menu kind] == BTMenuEventMenu && [menu serial] == 3 && [menu window] == 65 && [menu xWindow] == 4194310
         && [menu enabled] && [[menu answer] isUsable], "a menu with its window");
    BTMenuEvent *enabled = eventAt(events, 3);
    PASS([enabled kind] == BTMenuEventEnabled && [enabled window] == 65 && ![enabled enabled], "a window that is held");
    BTMenuEvent *done = eventAt(events, 4);
    PASS([done kind] == BTMenuEventDone && [done serial] == 4, "an answer");
    PASS_EQUAL([done result], @"changed", "and what it says");
    PASS([eventAt(events, 0) kind] == BTMenuEventOther && [eventAt(events, 1) kind] == BTMenuEventActive
         && [eventAt(events, 5) kind] == BTMenuEventGone, "the others");

    NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
    NSUInteger count = 0;
    stream = [[[BTMenuStream alloc] init] autorelease];
    for (NSUInteger i = 0; i < [data length]; i++) {
        count += [[stream eventsFromBytes:(const char *)[data bytes] + i length:1] count];
    }
    PASS(count == 6, "byte by byte they are the same");

    stream = [[[BTMenuStream alloc] init] autorelease];
    events = parsed(stream, @"menu 0 65 7 1 1\n5 0 1 Nowhere\nother\n");
    PASS([events count] == 2 && [eventAt(events, 0) answer] == nil,
         "a menu that is none is left out, what follows is not");

    PASS(refused(@"hello\n") && refused(@"\n") && refused(@"menu 0 65\n") && refused(@"gone x\n")
         && refused(@"gone -1\n") && refused(@"enabled 65 1 1\n") && refused(@"gone 99999999999\n"), "unknown lines");
    PASS(refused(@"menu 0 65 7 1 0\n") && refused(@"menu 0 65 7 1 99999\n") && refused(@"menu 0 65 0 1 1\n"),
         "a menu of an impossible size or without a window");
    PASS(refused([@"" stringByPaddingToLength:4096 withString:@"x" startingAtIndex:0]), "a line without an end");
    const char broken[] = "menu 0 65 7 1 1\n0 0 1 \xff\xfe\n";
    stream = [[[BTMenuStream alloc] init] autorelease];
    PASS([stream eventsFromBytes:broken length:sizeof(broken) - 1] == nil, "text that is none");
    NSMutableString *large = [NSMutableString stringWithFormat:@"menu 0 65 7 1 %d\n", MENU_MAX_ITEMS];
    NSString *line = [[@"0 0 1 " stringByPaddingToLength:500 withString:@"x" startingAtIndex:0]
                      stringByAppendingString:@"\n"];
    for (int i = 0; i < MENU_MAX_ITEMS; i++) {
        [large appendString:line];
    }
    PASS(refused(large), "more than a helper may write");
    [pool release];
    return 0;
}
