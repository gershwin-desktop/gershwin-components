/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_SLLocalization.m - every English text of SoundLibrary has a German
 * and a Japanese one, with the same placeholders, so no window shows a
 * text half translated or a format that reads the wrong argument. */

#import <Foundation/Foundation.h>
#import "Testing.h"

static NSDictionary *strings(NSString *language)
{
  NSString *path = [NSString stringWithFormat: @"../%@.lproj/Localizable.strings", language];
  NSString *text = [NSString stringWithContentsOfFile: path encoding: NSUTF8StringEncoding error: NULL];
  return text ? [text propertyListFromStringsFileFormat] : nil;
}

/* The placeholders of a format by the argument each reads ("1:lu"),
 * so a translation may take them in another order with "%2$@" */
static NSArray *placeholders(NSString *format)
{
  NSMutableArray *found = [NSMutableArray array];
  NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:
    @"%(?:([0-9]+)\\$)?(?:\\.[0-9]+)?(l{0,2}[@dfsuxi])" options: 0 error: NULL];
  NSUInteger next = 1;
  for (NSTextCheckingResult *m in [re matchesInString: format options: 0
                                                range: NSMakeRange(0, [format length])]) {
    NSRange position = [m rangeAtIndex: 1];
    NSUInteger argument = position.location != NSNotFound
      ? (NSUInteger)[[format substringWithRange: position] integerValue] : next;
    next = argument + 1;
    [found addObject: [NSString stringWithFormat: @"%lu:%@", (unsigned long)argument,
                                [format substringWithRange: [m rangeAtIndex: 2]]]];
  }
  return [found sortedArrayUsingSelector: @selector(compare:)];
}

static void check(NSDictionary *english, NSString *language)
{
  NSDictionary *other = strings(language);
  PASS(other != nil, "%s strings are there", [language UTF8String]);
  NSMutableArray *missing = [NSMutableArray array];
  NSMutableArray *wrong = [NSMutableArray array];
  for (NSString *key in english) {
    NSString *value = [other objectForKey: key];
    if ([value length] == 0) {
      [missing addObject: key];
    } else if (![placeholders(value) isEqual: placeholders(key)]) {
      [wrong addObject: key];
    }
  }
  PASS([missing count] == 0, "every text has a %s one (%lu missing, e.g. %s)", [language UTF8String],
       (unsigned long)[missing count], [[missing firstObject] UTF8String]);
  PASS([wrong count] == 0, "with the same placeholders (%lu differ, e.g. %s)",
       (unsigned long)[wrong count], [[wrong firstObject] UTF8String]);
}

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("translations")
    NSDictionary *english = strings(@"English");
    PASS([english count] > 100, "the English strings are read");
    check(english, @"German");
    check(english, @"Japanese");
  END_SET("translations")

  [arp release];
  return 0;
}
