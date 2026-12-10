/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_ErrorPage.m - an error page stands in for the step that failed: the
 * steps stay as they were, and only a correctable error leads back to the
 * step named by the assistant.  Needs DISPLAY set to a private Xvfb. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "GSAssistantFramework.h"

static GSAssistantStep *plainStep(NSString *title)
{
  NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 378, 100)] autorelease];
  return [[[GSAssistantStep alloc] initWithTitle: title description: @"" view: view] autorelease];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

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

  NSArray *steps = @[plainStep(@"Account"), plainStep(@"Creating"), plainStep(@"Done")];
  GSAssistantWindow *window = [[GSAssistantWindow alloc]
    initWithLayoutStyle: GSAssistantLayoutStyleInstaller title: @"Test" icon: nil steps: steps];
  window.terminatesApplicationOnClose = NO;

  START_SET("correctable error")
    [window goToStepAtIndex: 1];
    [window showErrorPageWithTitle: @"Account Not Created"
                           message: @"User already exists: someone"
                returnToStepAtIndex: 0];
    PASS([[window currentStep] isKindOfClass: [GSCompletionStep class]],
         "the error page is shown");
    PASS([window currentStepIndex] == 1, "the failed step stays current in the sidebar");
    PASS([[window steps] count] == 3, "the steps are kept");
    PASS_EQUAL([[window currentStep] continueButtonTitle], @"Close",
               "the button says what it does");
    [window goToPreviousStep];
    PASS([window currentStepIndex] == 0 && [window currentStep] == [steps objectAtIndex: 0],
         "Go Back returns to the step to correct");
  END_SET("correctable error")

  START_SET("final error")
    [window goToStepAtIndex: 1];
    [window showErrorPageWithTitle: @"Failed" message: @"Broken"];
    [window goToPreviousStep];
    PASS([[window currentStep] isKindOfClass: [GSCompletionStep class]],
         "without a step to return to, the error page stays");
  END_SET("final error")

  [arp release];
  return 0;
}
