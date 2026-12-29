/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* About This Computer (Q399, Q419-Q422): its content and layout from a
   given reading of the machine, "Unknown" for what the system does not
   tell, long names shrinking and long values wrapping, the window as tall
   as its content, read again on each opening, the serial number on a click
   on the model, More Info... only with System Profiler, Escape and
   Command-W.  Starts a private Xvfb. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "MBAboutPanel.h"
#import "AboutComputerInfo.h"
#import "MBTestXvfb.h"
#import "GSTestPlainTheme.h"

static NSEvent *Key(NSWindow *window, NSString *key, NSUInteger modifiers)
{
    return [NSEvent keyEventWithType:NSKeyDown location:NSZeroPoint modifierFlags:modifiers
                           timestamp:0 windowNumber:[window windowNumber] context:nil
                          characters:key charactersIgnoringModifiers:key isARepeat:NO keyCode:0];
}

static NSDictionary *Machine(void)
{
    return [NSDictionary dictionaryWithObjectsAndKeys:
        @"Example Works", AboutManufacturerKey,
        @"Workstation Five", AboutModelKey,
        @"WS-5000", AboutModelNumberKey,
        @"Example CPU 8-core 3.2 GHz", AboutProcessorKey,
        @"16384 MB", AboutMemoryKey,
        @"Debian GNU/Linux 13", AboutOSKey,
        @"Unknown", AboutKernelKey,
        @"X.Org 12101004", AboutDisplayServerKey, nil];
}

static NSArray *Strings(NSArray *fields)
{
    return [fields valueForKey:@"stringValue"];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSMutableDictionary *machine;
    CGFloat rows;
    pid_t server = MBTestXvfbStart();
    if (server == 0) {
        printf("SKIP: no Xvfb\n");
        [pool release];
        return 0;
    }
    GSTestUsePlainTheme();
    [NSApplication sharedApplication];

    MBAboutPanel *about = [[MBAboutPanel alloc] initWithSystemProfiler:nil];
    [about showInfo:Machine()];
    NSWindow *window = about.window;
    NSView *content = [window contentView];

    START_SET("content (Q419)");
    PASS([window isVisible], "the panel is open");
    PASS_EQUAL([window title], @"About This Computer", "the title");
    PASS_EQUAL([about.modelField stringValue], @"Workstation Five", "the model is the headline");
    PASS_EQUAL([about.manufacturerField stringValue], @"Example Works", "its maker below it");
    PASS_EQUAL(Strings(about.labelFields), ([NSArray arrayWithObjects:@"Model:", @"Processor:",
               @"Memory:", @"Startup Disk:", @"OS:", @"Kernel:", @"X11 Server:", nil]),
               "the rows' labels");
    PASS_EQUAL(Strings(about.valueFields), ([NSArray arrayWithObjects:@"WS-5000",
               @"Example CPU 8-core 3.2 GHz", @"16384 MB", @"Unknown", @"Debian GNU/Linux 13", @"Unknown",
               @"X.Org 12101004", nil]),
               "their values; missing and unknown ones say Unknown, never an empty line");
    PASS(about.moreInfoButton == nil, "no More Info... without System Profiler (Q422)");
    END_SET("content (Q419)");

    START_SET("layout (Q420)");
    PASS(NSWidth([content frame]) == 300, "300 points wide");
    rows = 7 * 18;
    PASS(NSHeight([content frame]) == 14 + 80 + 6 + 26 + 16 + 18 + rows + 20, "as tall as its content");
    CGFloat top = NSHeight([content frame]);
    NSImageView *icon = nil;
    for (NSView *view in [content subviews]) {
        if ([view isKindOfClass:[NSImageView class]]) {
            icon = (NSImageView *)view;
        }
    }
    PASS(icon != nil && NSEqualRects([icon frame], NSMakeRect(110, top - 94, 80, 80)),
         "the computer's icon at the top, in the middle");
    PASS(NSEqualRects([about.modelField frame], NSMakeRect(20, top - 126, 260, 26))
         && NSEqualRects([about.manufacturerField frame], NSMakeRect(20, top - 142, 260, 16)),
         "the headline and the maker below it");
    PASS([[about.modelField font] pointSize] == 18, "a short model name in 18 points");
    NSTextField *firstLabel = [about.labelFields objectAtIndex:0];
    NSTextField *firstValue = [about.valueFields objectAtIndex:0];
    PASS(NSMinX([firstLabel frame]) == 20 && NSMaxY([firstLabel frame]) == top - 160
         && NSMaxY([firstValue frame]) == top - 160, "the first row below them");
    CGFloat labelWidth = NSWidth([firstLabel frame]);
    BOOL columns = YES;
    for (NSUInteger i = 0; i < 7; i++) {
        NSTextField *label = [about.labelFields objectAtIndex:i];
        NSTextField *value = [about.valueFields objectAtIndex:i];
        columns = columns && NSWidth([label frame]) == labelWidth
            && NSMinX([value frame]) == 20 + labelWidth + 4 && NSMaxX([value frame]) == 280
            && NSMaxY([label frame]) == NSMaxY([value frame])
            && [[label stringValue] sizeWithAttributes:
                   [NSDictionary dictionaryWithObject:[label font] forKey:NSFontAttributeName]].width
               <= labelWidth;
    }
    PASS(columns, "labels in one column as wide as the longest, each level with its value");

    /* Kept past the set's own pool. */
    machine = [Machine() mutableCopy];
    [machine setObject:@"A model name far too long for one line of the panel at all" forKey:AboutModelKey];
    [machine setObject:@"A system on a chip with eight cores and a description that needs three lines"
                forKey:AboutProcessorKey];
    [about showInfo:machine];
    CGFloat size = [[about.modelField font] pointSize];
    PASS(size < 18 && size >= 10, "a long model name shrinks, not below 10 points");
    NSTextField *processor = [about.valueFields objectAtIndex:1];
    PASS(NSHeight([processor frame]) > 18 && [[processor cell] wraps], "a long value wraps");
    PASS(NSHeight([content frame]) == 14 + 80 + 6 + 26 + 16 + 18 + rows + 20
                                      + NSHeight([processor frame]) - 18,
         "and the window grows to fit it");
    PASS(NSMaxY([[about.labelFields objectAtIndex:1] frame]) == NSMaxY([processor frame])
         && NSMaxY([[about.valueFields objectAtIndex:2] frame]) == NSMinY([processor frame]),
         "its label stays at its first line, the next row below its last");
    END_SET("layout (Q420)");

    START_SET("reading and the serial number (Q412, Q421)");
    [machine setObject:@"32768 MB" forKey:AboutMemoryKey];
    [machine setObject:@"C02XYZ" forKey:AboutSerialNumberKey];
    [about showInfo:machine];
    PASS_EQUAL([[about.valueFields objectAtIndex:2] stringValue], @"32768 MB",
               "each opening shows the new reading");
    [about toggleHeadline:nil];
    PASS_EQUAL([about.modelField stringValue], @"Serial Number C02XYZ", "a click shows the serial number");
    [about toggleHeadline:nil];
    PASS_EQUAL([about.modelField stringValue], [machine objectForKey:AboutModelKey],
               "the next the model again");
    END_SET("reading and the serial number (Q412, Q421)");

    START_SET("closing (Q399)");
    PASS(![window performKeyEquivalent:Key(window, @"w", 0)] && [window isVisible],
         "a plain w leaves it open");
    PASS(![window performKeyEquivalent:Key(window, @"W", NSCommandKeyMask | NSShiftKeyMask)]
         && [window isVisible], "Command-Shift-W is not Close Window");
    PASS([window performKeyEquivalent:Key(window, @"w", NSCommandKeyMask)] && ![window isVisible],
         "Command-W closes it");
    [about showInfo:Machine()];
    PASS([window isVisible], "it opens again");
    [window keyDown:Key(window, @"\033", 0)];
    PASS(![window isVisible], "Escape closes it");
    END_SET("closing (Q399)");

    START_SET("More Info (Q422)");
    MBAboutPanel *withProfiler = [[MBAboutPanel alloc] initWithSystemProfiler:@"/bin/true"];
    [withProfiler showInfo:Machine()];
    NSButton *more = withProfiler.moreInfoButton;
    NSView *moreContent = [withProfiler.window contentView];
    PASS(more != nil && [[more title] isEqual:@"More Info..."], "More Info... with System Profiler");
    PASS(NSHeight([moreContent frame]) == 14 + 80 + 6 + 26 + 16 + 18 + rows + 20 + 24 + 18
         && NSMinY([more frame]) == 20 && NSMidX([more frame]) == 150,
         "below the rows, in the middle");
    [withProfiler release];
    END_SET("More Info (Q422)");

    [machine release];
    [about release];
    MBTestXvfbStop(server);
    [pool release];
    return 0;
}
