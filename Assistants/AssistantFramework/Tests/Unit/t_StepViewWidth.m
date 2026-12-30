/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_StepViewWidth.m - a step view drawn for a narrower page: its progress
 * bar and centered labels run from edge to edge like the description text,
 * the other controls keep their place.  Needs DISPLAY set to a private
 * Xvfb. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "GSTestPlainTheme.h"
#import "GSTestLanguage.h"
#import "GSAssistantFramework.h"
#import "GSStepViewLayout.h"

static NSTextField *label(NSRect frame, NSTextAlignment alignment)
{
  NSTextField *field = [[[NSTextField alloc] initWithFrame: frame] autorelease];
  [field setEditable: NO];
  [field setBezeled: NO];
  [field setDrawsBackground: NO];
  [field setAlignment: alignment];
  [field setStringValue: @"801.8 MiB of 932.3 MiB"];
  return field;
}

/* The page of a download as the assistants draw it, 354 points wide. */
static NSView *downloadPage(NSProgressIndicator **bar, NSTextField **centered,
                            NSTextField **left, NSProgressIndicator **spinner, NSButton **button)
{
  NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 354, 204)] autorelease];
  *bar = [[[NSProgressIndicator alloc] initWithFrame: NSMakeRect(32, 118, 290, 18)] autorelease];
  [*bar setStyle: NSProgressIndicatorBarStyle];
  [*bar setIndeterminate: NO];
  *centered = label(NSMakeRect(32, 92, 290, 18), NSCenterTextAlignment);
  *left = label(NSMakeRect(12, 60, 200, 18), NSLeftTextAlignment);
  *spinner = [[[NSProgressIndicator alloc] initWithFrame: NSMakeRect(300, 20, 16, 16)] autorelease];
  [*spinner setStyle: NSProgressIndicatorSpinningStyle];
  *button = [[[NSButton alloc] initWithFrame: NSMakeRect(130, 20, 90, 24)] autorelease];
  [view addSubview: *bar];
  [view addSubview: *centered];
  [view addSubview: *left];
  [view addSubview: *spinner];
  [view addSubview: *button];
  return view;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  GSTestUsePlainTheme();
  GSTestUseEnglish();
  [NSApplication sharedApplication];

  NSProgressIndicator *bar, *spinner;
  NSTextField *centered, *left;
  NSButton *button;

  START_SET("widened page")
    NSView *view = downloadPage(&bar, &centered, &left, &spinner, &button);
    [view setFrame: NSMakeRect(12, 12, 476, 204)];
    GSStepViewFitWidth(view);
    PASS(NSMinX([bar frame]) == 0 && NSWidth([bar frame]) == 476,
         "the bar runs across the page: %s", [NSStringFromRect([bar frame]) UTF8String]);
    PASS(NSMinY([bar frame]) == 118 && NSHeight([bar frame]) == 18, "and keeps its height and place");
    PASS(NSMinX([centered frame]) == 0 && NSWidth([centered frame]) == 476,
         "a centered label too, so it stays centered under the bar");
    PASS(NSEqualRects([left frame], NSMakeRect(12, 60, 200, 18)), "a left-aligned label stays");
    PASS(NSEqualRects([spinner frame], NSMakeRect(300, 20, 16, 16)), "a spinning wheel stays");
    PASS(NSEqualRects([button frame], NSMakeRect(130, 20, 90, 24)), "a button stays");
    GSStepViewFitWidth(view);
    PASS(NSWidth([bar frame]) == 476 && NSWidth([centered frame]) == 476, "a second call changes nothing");
    [view setFrame: NSMakeRect(12, 12, 400, 204)];
    PASS(NSMinX([bar frame]) == 0 && NSWidth([bar frame]) == 400,
         "a narrower page takes the bar along: %s", [NSStringFromRect([bar frame]) UTF8String]);
    PASS(NSWidth([centered frame]) == 400, "and the centered label");
  END_SET("widened page")

  START_SET("a view that resizes itself")
    NSView *view = downloadPage(&bar, &centered, &left, &spinner, &button);
    [bar setFrame: NSMakeRect(20, 118, 314, 18)];
    [bar setAutoresizingMask: NSViewWidthSizable];
    [view setFrame: NSMakeRect(0, 0, 476, 204)];
    GSStepViewFitWidth(view);
    PASS(NSMinX([bar frame]) == 20 && NSWidth([bar frame]) == 436,
         "keeps the margins it chose: %s", [NSStringFromRect([bar frame]) UTF8String]);
  END_SET("a view that resizes itself")

  START_SET("in an assistant")
    NSView *view = downloadPage(&bar, &centered, &left, &spinner, &button);
    GSAssistantStep *step = [[[GSAssistantStep alloc] initWithTitle: @"Write Live Medium"
      description: @"The live image is downloaded and written to the selected device."
             view: view] autorelease];
    GSAssistantWindow *window = [[GSAssistantWindow alloc]
      initWithLayoutStyle: GSAssistantLayoutStyleInstaller title: @"Test" icon: nil steps: @[step]];
    window.terminatesApplicationOnClose = NO;
    [window goToStepAtIndex: 0];
    NSView *card = [view superview];
    PASS(card != nil && NSWidth([view frame]) > 354, "the page is wider than drawn: %g",
         NSWidth([view frame]));
    NSRect barInCard = [view convertRect: [bar bounds] fromView: bar];
    barInCard = [card convertRect: barInCard fromView: view];
    CGFloat leftGap = NSMinX(barInCard) - NSMinX([card bounds]);
    CGFloat rightGap = NSMaxX([card bounds]) - NSMaxX(barInCard);
    PASS(fabs(leftGap - rightGap) < 1.0, "the bar is centered in the page: %g left, %g right",
         leftGap, rightGap);
    NSTextField *description = nil;
    for (NSView *each in [card subviews]) {
      if ([each isKindOfClass: [NSTextField class]]
          && [[(NSTextField *)each stringValue] hasPrefix: @"The live image"]) {
        description = (NSTextField *)each;
      }
    }
    PASS(description != nil && NSMinX([description frame]) == NSMinX(barInCard)
         && NSMaxX([description frame]) == NSMaxX(barInCard),
         "and as wide as the description text: %s, text %s",
         [NSStringFromRect(barInCard) UTF8String], [NSStringFromRect([description frame]) UTF8String]);
    [window release];
  END_SET("in an assistant")

  [arp release];
  return 0;
}
