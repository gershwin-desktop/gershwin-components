/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the Modifier Keys tab offers, shows and saves. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "ModifierKeySettings.h"

int main(void)
{
  START_SET("modifier keys")

  NSArray *keysyms = [ModifierKeyChoices() valueForKey: @"keysym"];
  PASS_EQUAL([ModifierKeyChoices() objectAtIndex: 0],
             (@{@"title": @"None", @"keysym": @"NoSymbol"}), "None comes first and means no key");
  PASS_EQUAL([NSSet setWithArray: keysyms],
             ([NSSet setWithObjects: @"NoSymbol", @"ISO_Level3_Shift", @"Alt_L", @"Alt_R",
               @"Control_L", @"Control_R", @"Hyper_L", @"Hyper_R", @"Meta_L", @"Meta_R",
               @"Super_L", @"Super_R", @"Mode_switch", @"Multi_key", nil]),
             "the keys to choose from");
  PASS([keysyms count] == 14, "each key is offered once");

  PASS_EQUAL(ModifierKeyInEffect(@"GSFirstCommandKey", nil), @"Alt_L",
             "without a setting the key the back end uses is shown");
  PASS_EQUAL(ModifierKeyInEffect(@"GSSecondCommandKey", nil), @"NoSymbol",
             "the back end has no second Command key of its own");
  PASS_EQUAL(ModifierKeyInEffect(@"GSSecondControlKey", nil), @"Control_R",
             "but a second Control key");
  PASS_EQUAL(ModifierKeyInEffect(@"GSFirstCommandKey", @"Super_L"), @"Super_L",
             "a setting wins");
  PASS_EQUAL(ModifierKeyInEffect(@"GSFirstCommandKey", @"NoSymbol"), @"NoSymbol",
             "None stays None");
  PASS_EQUAL(ModifierKeyInEffect(@"GSFirstCommandKey", @""), @"NoSymbol",
             "an empty name is no key");

  NSDictionary *domain = @{@"GSTheme": @"Eau", @"GSFirstCommandKey": @"Alt_L"};
  PASS_EQUAL(ModifierKeyDomain(domain, @"GSFirstCommandKey", @"Super_L"),
             (@{@"GSTheme": @"Eau", @"GSFirstCommandKey": @"Super_L"}),
             "only the chosen key changes in the global domain");
  PASS_EQUAL(ModifierKeyDomain(nil, @"GSSecondControlKey", @"NoSymbol"),
             (@{@"GSSecondControlKey": @"NoSymbol"}), "a domain that does not exist yet is made");

  END_SET("modifier keys")
  return 0;
}
