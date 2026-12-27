/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Asking for a login, and what an RDP connection does with the answer.
   Needs DISPLAY set to a private X server. */

#import <AppKit/AppKit.h>
#include <unistd.h>
#import "Testing.h"
#import "RDLoginPanel.h"
#import "RDPClient.h"
#import "RDPWindow.h"

@interface Typist : NSObject
{
@public
  NSString *username;
  NSString *password;
  NSString *button;
  NSString *foundUsername;
  unsigned fields;
}
- (void) type: (NSTimer *)timer;
- (void) tick: (NSTimer *)timer;
@end

@implementation Typist
- (void) tick: (NSTimer *)timer
{
  (void)timer;
}

- (void) type: (NSTimer *)timer
{
  NSButton *pressed = nil;

  (void)timer;
  fields = 0;
  for (NSView *view in [[[NSApp modalWindow] contentView] subviews])
    {
      if ([view isKindOfClass: [NSButton class]])
        {
          if ([[(NSButton *)view title] isEqual: button])
            {
              pressed = (NSButton *)view;
            }
        }
      else if ([view isKindOfClass: [NSTextField class]]
               && [(NSTextField *)view isEditable])
        {
          fields++;
          if ([view isKindOfClass: [NSSecureTextField class]])
            {
              [(NSTextField *)view setStringValue: password];
            }
          else
            {
              foundUsername = [[(NSTextField *)view stringValue] copy];
              [(NSTextField *)view setStringValue: username];
            }
        }
    }
  [pressed performClick: nil];
  // A modal session looks whether it was ended when an event arrives, which a
  // real click brings along
  [NSApp postEvent: [NSEvent otherEventWithType: NSApplicationDefined
                                       location: NSZeroPoint
                                  modifierFlags: 0
                                      timestamp: 0
                                   windowNumber: 0
                                        context: nil
                                        subtype: 0
                                          data1: 0
                                          data2: 0]
           atStart: NO];
}
@end

static void willType(Typist *typist)
{
  NSTimer *timer = [NSTimer timerWithTimeInterval: 0.2
                                           target: typist
                                         selector: @selector(type:)
                                         userInfo: nil
                                          repeats: NO];
  [[NSRunLoop currentRunLoop] addTimer: timer forMode: NSModalPanelRunLoopMode];
}

static NSDictionary *run(Typist *typist, NSString *username)
{
  RDLoginPanel *panel = [[RDLoginPanel alloc] initWithProtocol: @"RDP"
                                                      hostname: @"office.example.com"
                                                      username: username];
  NSDictionary *login;

  willType(typist);
  login = [panel runLogin];
  PASS([panel isVisible] == NO, "the panel is gone after %s",
       [typist->button UTF8String]);
  [panel release];
  return login;
}

int main(void)
{
  START_SET("login panel")
    Typist *typist = [Typist new];
    // A panel nobody answers would stay for ever
    alarm(20);
    NSDictionary *login;
    RDPWindow *window;
    RDPClient *client = [RDPClient new];

    [NSApplication sharedApplication];
    // The run loop looks for posted events only when something wakes it
    [[NSRunLoop currentRunLoop]
      addTimer: [NSTimer timerWithTimeInterval: 0.05
                                        target: typist
                                      selector: @selector(tick:)
                                      userInfo: nil
                                       repeats: YES]
       forMode: NSModalPanelRunLoopMode];
    typist->username = @"tester";
    typist->password = @"some secret";
    typist->button = @"Connect";

    login = run(typist, @"somebody");
    PASS(typist->fields == 2, "user name and password are asked for");
    PASS_EQUAL(typist->foundUsername, @"somebody", "the user name is filled in");
    PASS_EQUAL([login objectForKey: RDLoginUsername], @"tester", "gives the user name");
    PASS_EQUAL([login objectForKey: RDLoginPassword], @"some secret", "gives the password");

    login = run(typist, nil);
    PASS(typist->fields == 1, "the password alone is asked for");
    PASS_EQUAL([login objectForKey: RDLoginPassword], @"some secret",
               "gives the password alone");
    PASS([login objectForKey: RDLoginUsername] == nil, "and no user name");

    typist->button = @"Cancel";
    PASS(run(typist, @"somebody") == nil, "gives nothing when canceled");

    [client setLoginUsername: @"OFFICE\\tester" password: @"p"];
    PASS_EQUAL([client username], @"tester", "the user name without its domain");
    PASS_EQUAL([client domain], @"OFFICE", "the domain before the backslash");
    PASS_EQUAL([client password], @"p", "the password");
    [client setLoginUsername: @"tester@office.example.com" password: @"p"];
    PASS_EQUAL([client username], @"tester@office.example.com",
               "an address as user name stays whole");
    PASS_EQUAL([client domain], @"OFFICE", "and changes no domain");

    window = [[RDPWindow alloc] initWithContentRect: NSMakeRect(0, 0, 640, 480)
                                           hostname: @"office.example.com"
                                               port: 3389];
    typist->button = @"Connect";
    willType(typist);
    PASS([window rdpClientNeedsLogin: client] == YES, "the RDP window asks");
    PASS_EQUAL([client username], @"tester", "and hands the user name on");
    PASS_EQUAL([client password], @"some secret", "and the password");

    typist->button = @"Cancel";
    willType(typist);
    PASS([window rdpClientNeedsLogin: client] == NO, "canceling is passed on");
    [window rdpClient: client didConnect: NO];
    PASS([window isVisible] == NO, "canceling is no failure to report");
  END_SET("login panel")
  return 0;
}
