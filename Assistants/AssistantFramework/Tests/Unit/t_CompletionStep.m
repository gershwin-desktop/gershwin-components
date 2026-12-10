/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_CompletionStep.m - the last page of an assistant: a failure is told
 * once, in the description, and the button says what it will do.
 * The views are built but never shown; building them needs the display
 * backend, so run with DISPLAY set to a private Xvfb. */

#import <AppKit/AppKit.h>
#import "Testing.h"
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

  /* The desktop theme's behaviors talk to the menu server of the session,
   * which a private Xvfb does not have; the plain theme needs nothing. */
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSMutableDictionary *arguments = [[[defaults volatileDomainForName:
    NSArgumentDomain] mutableCopy] autorelease];
  [arguments setObject: @"GNUstep" forKey: @"GSTheme"];
  [arguments setObject: [NSArray array] forKey: @"GSAppKitUserBundles"];
  [defaults removeVolatileDomainForName: NSArgumentDomain];
  [defaults setVolatileDomain: arguments forName: NSArgumentDomain];
  [NSApplication sharedApplication];

  START_SET("failure")
    GSCompletionStep *step = [[GSCompletionStep alloc]
      initWithCompletionMessage: reason success: NO];
    PASS_EQUAL([step stepDescription], reason,
               "the reason is the description, the heading of the card");
    PASS(!viewShowsText([step stepView], reason),
         "the reason is not repeated under the icon");
    PASS(NSHeight([[step stepView] frame]) <= 100,
         "the icon view fits under a description of several lines");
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
    [step release];
  END_SET("success")

  [arp release];
  return 0;
}
