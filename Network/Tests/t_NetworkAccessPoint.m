/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_NetworkAccessPoint.m - the network the computer creates for others
 * must get a valid name and a password without the user typing one, and
 * the pane and the menu extra must agree on both.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "NetworkAccessPointSettings.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSString *domain = @"io.github.gershwin-desktop.Network";
  NSDictionary *saved = [[defaults persistentDomainForName:domain] retain];

  START_SET("names")
    PASS([NetworkAccessPointSettings isValidName:@"Studio"], "a name");
    PASS(![NetworkAccessPointSettings isValidName:@""], "no name");
    PASS([NetworkAccessPointSettings isValidName:@"12345678901234567890123456789012"], "32 bytes");
    PASS(![NetworkAccessPointSettings isValidName:@"123456789012345678901234567890123"], "33 bytes");
    PASS(![NetworkAccessPointSettings isValidName:@"äääääääääääääääää"],
         "17 letters that take 34 bytes");
    PASS_EQUAL([NetworkAccessPointSettings nameFromHostName:@"studio.home.example"], @"studio",
               "a host name without its domain");
    PASS([[NetworkAccessPointSettings nameFromHostName:
            @"a-host-name-that-is-much-longer-than-thirty-two-bytes"]
           lengthOfBytesUsingEncoding:NSUTF8StringEncoding] == 32,
         "a long host name is cut to 32 bytes");
    PASS_EQUAL([NetworkAccessPointSettings nameFromHostName:@""], @"Gershwin", "no host name");
  END_SET("names")

  START_SET("passwords")
    PASS(![NetworkAccessPointSettings isValidPassword:@"short"], "fewer than 8 characters");
    PASS([NetworkAccessPointSettings isValidPassword:@"12345678"], "8 characters");
    PASS(![NetworkAccessPointSettings isValidPassword:
            @"1234567890123456789012345678901234567890123456789012345678901234"],
         "64 characters, which WPA reads as a key");
    PASS(![NetworkAccessPointSettings isValidPassword:@"cafécafé"], "non-ASCII");
    NSString *p = [NetworkAccessPointSettings generatedPassword];
    PASS([p length] == 14 && [[p substringWithRange:NSMakeRange(4, 1)] isEqualToString:@"-"]
         && [[p substringWithRange:NSMakeRange(9, 1)] isEqualToString:@"-"],
         "three groups of four");
    NSCharacterSet *confusable = [NSCharacterSet characterSetWithCharactersInString:@"0O1lI"];
    PASS([p rangeOfCharacterFromSet:confusable].location == NSNotFound, "no letters that look alike");
    PASS([NetworkAccessPointSettings isValidPassword:p], "a valid WPA passphrase");
    PASS(![p isEqualToString:[NetworkAccessPointSettings generatedPassword]], "a new one each time");
  END_SET("passwords")

  START_SET("stored")
    [defaults removePersistentDomainForName:domain];
    NSString *first = [NetworkAccessPointSettings password];
    PASS([NetworkAccessPointSettings isValidPassword:first], "a password on first use");
    PASS_EQUAL([NetworkAccessPointSettings password], first, "the same one afterwards");
    PASS([NetworkAccessPointSettings isValidName:[NetworkAccessPointSettings name]],
         "a name on first use");
    [NetworkAccessPointSettings setName:@"Studio" password:@"open-sesame"];
    PASS_EQUAL([NetworkAccessPointSettings name], @"Studio", "a stored name");
    PASS_EQUAL([NetworkAccessPointSettings password], @"open-sesame", "a stored password");
    [NetworkAccessPointSettings setName:@"Studio" password:@""];
    PASS_EQUAL([NetworkAccessPointSettings password], @"", "an open network stays open");
    PASS([NetworkAccessPointSettings isAcceptablePassword:@""], "no password is acceptable");
    PASS(![NetworkAccessPointSettings isAcceptablePassword:@"short"], "a short one is not");
  END_SET("stored")

  if (saved) {
    [defaults setPersistentDomain:saved forName:domain];
  } else {
    [defaults removePersistentDomainForName:domain];
  }
  [defaults synchronize];
  [saved release];
  [arp release];
  return 0;
}
