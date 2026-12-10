/* t_GSKeyComboFormatting.m - the Shortcuts list shows stored key
 * combinations the way menus show key equivalents.
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "GSKeyComboFormatting.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  PASS_EQUAL(GSDisplayStringForKeyCombo(@"cmd+shift+5"), @"⇧⌘5",
             "modifiers become symbols in the standard order");
  PASS_EQUAL(GSDisplayStringForKeyCombo(@"shift+cmd+5"), @"⇧⌘5",
             "the stored order of modifiers does not matter");
  PASS_EQUAL(GSDisplayStringForKeyCombo(@"ctrl+alt+shift+cmd+t"), @"⌃⌥⇧⌘T",
             "all four modifiers are shown and a letter key is uppercased");
  PASS_EQUAL(GSDisplayStringForKeyCombo(@"cmd-space"), @"⌘Space",
             "the older '-' separator is understood and named keys are capitalized");
  PASS_EQUAL(GSDisplayStringForKeyCombo(@"ctrl+F5"), @"⌃F5",
             "function keys keep their name");
  PASS_EQUAL(GSDisplayStringForKeyCombo(@"cmd++"), @"⌘+",
             "a plus key after the separator is the key itself");
  PASS_EQUAL(GSDisplayStringForKeyCombo(@"print"), @"Print",
             "a key without modifiers is shown alone");
  PASS_EQUAL(GSDisplayStringForKeyCombo(@"cmd+shift"), @"cmd+shift",
             "a combination without a key is left as stored");
  PASS_EQUAL(GSDisplayStringForKeyCombo(@""), @"",
             "an empty combination stays empty");

  [arp release];
  return 0;
}
