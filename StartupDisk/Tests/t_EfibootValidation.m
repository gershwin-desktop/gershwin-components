/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_EfibootValidation.m - the root helper only passes boot numbers and
 * boot orders to efibootmgr, never other text.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "EfibootValidation.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("boot numbers")
    /* The argument as the helper finds it in the pane's command line */
    PASS(efiboot_is_boot_number([[@"set_next_boot 0001" substringFromIndex: 14] UTF8String]),
         "four hex digits as efibootmgr prints them");
    PASS(efiboot_is_boot_number("A"), "a single digit");
    PASS(efiboot_is_boot_number("00aF"), "either case");
    PASS(!efiboot_is_boot_number(""), "nothing is not a number");
    PASS(!efiboot_is_boot_number(NULL), "no text is not a number");
    PASS(!efiboot_is_boot_number("00001"), "five digits are too many");
    PASS(!efiboot_is_boot_number("000G"), "only hex digits");
    PASS(!efiboot_is_boot_number("0001;reboot"), "no shell text after it");
    PASS(!efiboot_is_boot_number("0001 -B"), "no further options");
    PASS(!efiboot_is_boot_number("-b"), "no option instead of it");
  END_SET("boot numbers")

  START_SET("boot orders")
    PASS(efiboot_is_boot_order("0001"), "one entry");
    PASS(efiboot_is_boot_order("0003,0001,000A"), "entries separated by commas");
    PASS(!efiboot_is_boot_order(""), "an empty order");
    PASS(!efiboot_is_boot_order(NULL), "no text");
    PASS(!efiboot_is_boot_order("0001,"), "a trailing comma");
    PASS(!efiboot_is_boot_order(",0001"), "a leading comma");
    PASS(!efiboot_is_boot_order("0001,,0002"), "two commas in a row");
    PASS(!efiboot_is_boot_order("0001, 0002"), "spaces");
    PASS(!efiboot_is_boot_order("0001,0002$(id)"), "shell text");
    PASS(!efiboot_is_boot_order("0001\n0002"), "a line break");

    char longest[EFIBOOT_MAX_ORDER_ENTRIES * 5 + 6];
    longest[0] = '\0';
    for (int i = 0; i < EFIBOOT_MAX_ORDER_ENTRIES; i++) {
      strcat(longest, i == 0 ? "0001" : ",0001");
    }
    PASS(efiboot_is_boot_order(longest), "the most entries allowed");
    strcat(longest, ",0001");
    PASS(!efiboot_is_boot_order(longest), "one entry more is refused");
  END_SET("boot orders")

  [arp release];
  return 0;
}
