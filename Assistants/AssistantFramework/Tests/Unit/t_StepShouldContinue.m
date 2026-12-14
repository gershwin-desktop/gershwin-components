/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_StepShouldContinue.m - a step can hold Continue, to save what was
 * chosen on it first, and then go on by itself.  Needs DISPLAY set to a
 * private Xvfb. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "GSTestPlainTheme.h"
#import "GSAssistantFramework.h"

@interface HoldingStep : GSAssistantStep
@property (assign, nonatomic) BOOL holds;
@property (assign, nonatomic) int asked;
@end

@implementation HoldingStep
- (BOOL)stepShouldContinue
{
  self.asked++;
  return !self.holds;
}
@end

static id plainStep(Class class, NSString *title)
{
  NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 378, 100)] autorelease];
  return [[[class alloc] initWithTitle: title description: @"" view: view] autorelease];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  GSTestUsePlainTheme();
  [NSApplication sharedApplication];

  HoldingStep *saving = plainStep([HoldingStep class], @"Time Zone");
  NSArray *steps = @[plainStep([GSAssistantStep class], @"Language"), saving,
                     plainStep([GSAssistantStep class], @"Done")];
  GSAssistantWindow *window = [[GSAssistantWindow alloc]
    initWithLayoutStyle: GSAssistantLayoutStyleInstaller title: @"Test" icon: nil steps: steps];
  window.terminatesApplicationOnClose = NO;

  START_SET("holding Continue")
    [window continueFromCurrentStep];
    PASS([window currentStepIndex] == 1, "a step that does not ask moves on");
    saving.holds = YES;
    [window continueFromCurrentStep];
    PASS(saving.asked == 1, "the step is asked when Continue is clicked");
    PASS([window currentStepIndex] == 1, "a step that holds Continue stays up");
    [window goToNextStep];
    PASS([window currentStepIndex] == 2, "it goes on by itself");
    PASS(saving.asked == 1, "going on by itself does not ask again");
  END_SET("holding Continue")

  START_SET("error page")
    [window goToStepAtIndex: 1];
    [window showErrorPageWithTitle: @"Not Saved" message: @"No password" returnToStepAtIndex: 1];
    [window continueFromCurrentStep];
    PASS(saving.asked == 1, "Continue on an error page does not ask the step under it");
  END_SET("error page")

  [arp release];
  return 0;
}
