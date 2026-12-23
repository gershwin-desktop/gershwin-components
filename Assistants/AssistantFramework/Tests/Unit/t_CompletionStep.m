/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_CompletionStep.m - the last page of an assistant: a failure is told
 * once, in the description, and the button says what it will do.
 * The views are built but never shown; building them needs the display
 * backend, so run with DISPLAY set to a private Xvfb. */

#include <math.h>
#import <AppKit/AppKit.h>
#import "Testing.h"
#import "GSTestPlainTheme.h"
#import "GSTestLanguage.h"
#import "GSAssistantFramework.h"

static BOOL viewShowsText(NSView *view, NSString *text)
{
  for (NSView *sub in [view subviews]) {
    if ([sub isKindOfClass: [NSTextField class]]
      && [[(NSTextField *)sub stringValue] isEqualToString: text]) {
      return YES;
    }
  }
  return NO;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *reason = @"ZFS is not available on this system.";

  GSTestUsePlainTheme();
  GSTestUseEnglish();
  [NSApplication sharedApplication];

  START_SET("failure")
    GSCompletionStep *step = [[GSCompletionStep alloc]
      initWithCompletionMessage: reason success: NO];
    PASS_EQUAL([step stepDescription], reason,
               "the reason is the description, the heading of the card");
    PASS(!viewShowsText([step stepView], reason),
         "the reason is not repeated under the icon");
    NSView *body = [step stepView];
    PASS(([body autoresizingMask] & NSViewHeightSizable) != 0,
         "the icon view takes the room the card leaves under the description");
    [body setFrame: NSMakeRect(0, 0, 386, 240)];
    NSView *icon = [[body subviews] objectAtIndex: 0];
    PASS(NSWidth([icon frame]) == 128 && NSHeight([icon frame]) == 128,
         "the icon is large where there is room");
    PASS(fabs(NSMidX([icon frame]) - 193) <= 1 && fabs(NSMidY([icon frame]) - 120) <= 1,
         "and stands in the middle of the room");
    /* In the card, under a description that takes its top 60 points. */
    NSView *card = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 386, 300)];
    [card addSubview: body];
    [body setFrame: NSMakeRect(0, 0, 386, 240)];
    PASS(fabs(NSMidY([icon frame]) - 150) <= 1 && fabs(NSMidX([icon frame]) - 193) <= 1,
         "in the card it stands in the middle of the card, not of the room under the text");
    [body setFrame: NSMakeRect(0, 0, 386, 140)];
    PASS(NSMaxY([icon frame]) <= 140 && NSHeight([icon frame]) == 128,
         "but never over the description");
    [body removeFromSuperview];
    [card release];
    [body setFrame: NSMakeRect(0, 0, 386, 80)];
    PASS(NSHeight([[[body subviews] objectAtIndex: 0] frame]) <= 80,
         "under a long description it shrinks to fit");
    PASS_EQUAL([step continueButtonTitle], @"Close",
               "a failure page closes by default");
    step.customContinueTitle = @"Quit";
    PASS_EQUAL([step continueButtonTitle], @"Quit",
               "the title chosen by the assistant is the one shown");
    [step release];
  END_SET("failure")

  START_SET("success")
    GSCompletionStep *step = [[GSCompletionStep alloc]
      initWithCompletionMessage: @"Done." success: YES];
    PASS_EQUAL([step continueButtonTitle], @"Finish",
               "a success page finishes");
    PASS(viewShowsText([step stepView], @"Done."),
         "the success message is shown under the icon");
    NSView *body = [step stepView];
    [body setFrame: NSMakeRect(0, 0, 386, 300)];
    NSView *icon = [[body subviews] objectAtIndex: 0];
    NSView *label = [[body subviews] objectAtIndex: 1];
    PASS(NSWidth([icon frame]) == 128 && fabs(NSMidX([icon frame]) - 193) <= 1,
         "the check mark is large and centered");
    PASS(NSMaxY([label frame]) <= NSMinY([icon frame]) && NSMinY([label frame]) >= 0,
         "the message stands under it");
    PASS(fabs((NSMaxY([icon frame]) + NSMinY([label frame])) / 2 - 150) <= 2,
         "the two together are in the middle");
    [step release];
  END_SET("success")

  [arp release];
  return 0;
}
