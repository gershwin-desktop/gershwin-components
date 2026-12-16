/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The search box under the menu bar: the query it reports while the user
   types and the results are shown at every key.  A real window and field
   in the desktop's theme, so DISPLAY must name a private Xvfb. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "ActionSearchBox.h"

/* Records what the search would search for at each key, the way the
   search box's delegate reads it, and shows results as the search does. */
@interface QueryRecorder : NSObject
{
@public
    NSWindow *window;
    NSTextField *field;
    NSMutableArray *queries;
    NSMutableArray *values;
}
@end

@implementation QueryRecorder
- (void)controlTextDidChange:(NSNotification *)notification
{
    [queries addObject:ActionSearchFieldText(window, field)];
    [values addObject:[field stringValue]];
    NSMenu *results = [[[NSMenu alloc] initWithTitle:@"Results"] autorelease];
    [results addItemWithTitle:@"a result of the query" action:NULL keyEquivalent:@""];
    [results popUpMenuPositioningItem:nil atLocation:NSZeroPoint inView:[window contentView]];
}
@end

/* Hands the events of the next moments to the application, as its run loop
   would. */
static void Settle(NSTimeInterval seconds)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while ([end timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask:NSAnyEventMask untilDate:end
                                               inMode:NSDefaultRunLoopMode dequeue:YES];
        if (event != nil) {
            [NSApp sendEvent:event];
        }
    }
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    START_SET("ActionSearchBox");
    if (getenv("DISPLAY") == NULL) {
        SKIP("no DISPLAY: the box is a real window, run under a private Xvfb")
    }
    /* Menu's search field comes from the desktop's theme, whose field lags
       behind; no user bundles, which would talk to the session's Menu. */
    {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        NSMutableDictionary *arguments = [NSMutableDictionary dictionaryWithDictionary:
            [defaults volatileDomainForName:NSArgumentDomain]];
        [arguments setObject:@"Eau" forKey:@"GSTheme"];
        [arguments setObject:[NSArray array] forKey:@"GSAppKitUserBundles"];
        [defaults removeVolatileDomainForName:NSArgumentDomain];
        [defaults setVolatileDomain:arguments forName:NSArgumentDomain];
    }
    [NSApplication sharedApplication];
    BOOL themeField = [NSSearchFieldCell instancesRespondToSelector:@selector(EAUsearchButtonRectForBounds:)];

    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 500, 200, 22)
                                                   styleMask:NSBorderlessWindowMask
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    NSTextField *field = themeField ? [[NSSearchField alloc] initWithFrame:NSMakeRect(0, 0, 200, 22)]
                                    : [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 200, 22)];
    [field setEditable:YES];
    [[window contentView] addSubview:field];
    QueryRecorder *recorder = [QueryRecorder new];
    recorder->window = window;
    recorder->field = field;
    recorder->queries = [NSMutableArray array];
    recorder->values = [NSMutableArray array];
    [field setDelegate:(id)recorder];
    [window makeKeyAndOrderFront:nil];
    [window makeFirstResponder:field];

    NSText *editor = [window fieldEditor:NO forObject:field];
    PASS(editor != nil && [window firstResponder] == editor, "the field is being edited");
    for (NSString *key in [NSArray arrayWithObjects:@"t", @"e", @"x", nil]) {
        NSEvent *event = [NSEvent keyEventWithType:NSKeyDown location:NSZeroPoint modifierFlags:0
                                         timestamp:0 windowNumber:[window windowNumber] context:nil
                                        characters:key charactersIgnoringModifiers:key
                                         isARepeat:NO keyCode:0];
        [NSApp postEvent:event atStart:NO];
        Settle(0.3);
    }

    NSArray *wanted = [NSArray arrayWithObjects:@"t", @"te", @"tex", nil];
    PASS_EQUAL(recorder->queries, wanted, "each key's query holds that key");
    if (themeField) {
        PASS(![recorder->values isEqual:wanted],
             "the theme's field value lags behind (why the field editor is read)");
    } else {
        NSLog(@"the desktop theme is not installed: its lagging field is not checked");
    }

    [window makeFirstResponder:nil];
    PASS_EQUAL(ActionSearchFieldText(window, field), @"tex",
               "after editing the field's value is the query");

    [field setStringValue:@"other field"];
    PASS_EQUAL(ActionSearchFieldText(window, field), @"other field",
               "a field not being edited reports its value");

    END_SET("ActionSearchBox");
    [pool release];
    return 0;
}
