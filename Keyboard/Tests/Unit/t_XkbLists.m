/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the Keyboard pane reads from XKB: the layouts and variants of
   rules/base.lst, what setxkbmap -query reports, and which layouts the
   menu bar's Keyboard menu holds.  The texts are written out here as the
   tools give them, so no X server and no installed XKB data are needed. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "KeyboardBackend.h"

static NSString *const BaseList =
  @"! model\n"
  @"  pc104           Generic 104-key PC\n"
  @"  pc105           Generic 105-key PC\n"
  @"\n"
  @"! layout\n"
  @"  us              English (US)\n"
  @"  de              German\n"
  @"  ch              German (Switzerland)\n"
  @"\n"
  @"! variant\n"
  @"  nodeadkeys      de: German (no dead keys)\n"
  @"  dvorak          us: English (Dvorak)\n"
  @"  dvorak          de: German (Dvorak)\n"
  @"  legacy          ch:\n"
  @"  broken line without a colon\n"
  @"\n"
  @"! option\n"
  @"  grp             Switching to another layout\n"
  @"  grp:alt_shift_toggle Alt+Shift\n";

static NSString *VariantDescription(NSDictionary *variants, NSString *layout, NSString *code)
{
  for (NSDictionary *entry in [variants objectForKey: layout])
    {
      if ([[entry objectForKey: @"code"] isEqualToString: code])
        {
          return [entry objectForKey: @"description"];
        }
    }
  return nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("rules/base.lst")
  NSDictionary *variants = nil;
  NSDictionary *layouts = [KeyboardBackend layoutsFromBaseList: BaseList variants: &variants];
  PASS([layouts count] == 3, "only the layout section gives layouts");
  PASS_EQUAL([layouts objectForKey: @"ch"], @"German (Switzerland)", "a description keeps its spaces");
  PASS([layouts objectForKey: @"pc105"] == nil, "models are not layouts");
  PASS([layouts objectForKey: @"grp"] == nil, "options are not layouts");

  PASS_EQUAL(VariantDescription(variants, @"de", @"nodeadkeys"), @"German (no dead keys)",
             "a variant belongs to the layout named before its colon");
  PASS_EQUAL(VariantDescription(variants, @"us", @"dvorak"), @"English (Dvorak)",
             "the same variant code may stand under two layouts");
  PASS_EQUAL(VariantDescription(variants, @"de", @"dvorak"), @"German (Dvorak)",
             "and keeps each layout's description");
  PASS_EQUAL(VariantDescription(variants, @"ch", @"legacy"), @"legacy",
             "a variant without a description is named by its code");
  PASS([[variants objectForKey: @"de"] count] == 2, "the variants keep the order of the file");
  PASS_EQUAL([[[variants objectForKey: @"de"] objectAtIndex: 0] objectForKey: @"code"], @"nodeadkeys",
             "the first variant of a layout comes first");

  variants = nil;
  layouts = [KeyboardBackend layoutsFromBaseList: nil variants: &variants];
  PASS([layouts count] == 0 && variants != nil && [variants count] == 0,
       "without a base.lst both lists are empty, never nil");
  PASS([[KeyboardBackend layoutsFromBaseList: BaseList variants: NULL] count] == 3,
       "the variants may be left out");
  END_SET("rules/base.lst")

  START_SET("setxkbmap -query")
  NSDictionary *query = [KeyboardBackend xkbSettingsFromQueryOutput:
    @"rules:      evdev\nmodel:      pc105\nlayout:     de,us\nvariant:    nodeadkeys,\n"
    @"options:    grp:alt_shift_toggle,altwin:swap_alt_win\n"];
  PASS_EQUAL([query objectForKey: @"layout"], @"de,us", "the layouts are read");
  PASS_EQUAL([query objectForKey: @"variant"], @"nodeadkeys,", "the variants are read as one value");
  PASS_EQUAL([query objectForKey: @"options"], @"grp:alt_shift_toggle,altwin:swap_alt_win",
             "a colon inside the value is kept");
  query = [KeyboardBackend xkbSettingsFromQueryOutput: @"rules:      evdev\nmodel:      pc104\nlayout:     us\n"];
  PASS([query objectForKey: @"variant"] == nil && [query objectForKey: @"options"] == nil,
       "what the server does not set is missing");
  PASS([[KeyboardBackend xkbSettingsFromQueryOutput: nil] count] == 0, "no output gives nothing");
  END_SET("setxkbmap -query")

  START_SET("layouts in the menu bar")
  NSArray *menu = @[@{@"layout": @"us"}, @{@"layout": @"de", @"variant": @"nodeadkeys"},
                    @{@"layout": @"fr", @"variant": @""}];
  PASS([KeyboardBackend menuLayouts: menu containLayout: @"us" variant: nil], "a layout without variant is found");
  PASS([KeyboardBackend menuLayouts: menu containLayout: @"us" variant: @""], "an empty variant counts as none");
  PASS([KeyboardBackend menuLayouts: menu containLayout: @"fr" variant: nil], "a stored empty variant counts as none");
  PASS([KeyboardBackend menuLayouts: menu containLayout: @"de" variant: @"nodeadkeys"], "a variant is found");
  PASS(![KeyboardBackend menuLayouts: menu containLayout: @"de" variant: nil], "the plain layout is another entry");
  PASS(![KeyboardBackend menuLayouts: menu containLayout: @"us" variant: @"dvorak"], "another variant is not found");
  PASS(![KeyboardBackend menuLayouts: @[] containLayout: @"us" variant: nil], "an empty menu holds nothing");
  END_SET("layouts in the menu bar")

  START_SET("the ISO key swap")
  PASS([KeyboardBackend needsISOKeySwapForKeyboardType: @"ISO" commandKeyboard: YES],
       "an ISO keyboard with Command keys needs the swap");
  PASS(![KeyboardBackend needsISOKeySwapForKeyboardType: @"ISO" commandKeyboard: NO],
       "a PC ISO keyboard does not");
  PASS(![KeyboardBackend needsISOKeySwapForKeyboardType: @"ANSI" commandKeyboard: YES],
       "an ANSI keyboard has no key left of Z to swap");
  END_SET("the ISO key swap")

  [pool release];
  return 0;
}
