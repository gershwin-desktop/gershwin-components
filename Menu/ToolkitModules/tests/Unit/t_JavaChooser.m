/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What the values of a JFileChooser become in a panel request: texts, the
   kind of panel and the patterns of its filters.  No Java needed. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "../../java/chooser.h"

/* Through UTF-16 and back. */
static NSString *RoundTrip(NSString *text)
{
  size_t length = 0;
  uint16_t *units = gad_java_utf16([text UTF8String], &length);
  char *back = gad_java_utf8(units, length);
  NSString *result = [NSString stringWithUTF8String: back];
  free(units);
  free(back);
  return result;
}

static NSString *Patterns(NSArray *extensions)
{
  NSMutableArray *patterns = [NSMutableArray array];
  for (NSString *extension in extensions)
    {
      char *pattern = gad_java_extension_pattern([extension UTF8String]);
      if (pattern != NULL)
        {
          [patterns addObject: [NSString stringWithUTF8String: pattern]];
        }
      free(pattern);
    }
  return [patterns componentsJoinedByString: @" "];
}

int main(void)
{
  START_SET("JavaChooser")
  uint16_t lone[] = { 'a', 0xd800, 'b' };
  uint16_t pair[] = { 0xd83d, 0xde00 };
  char *text;
  size_t length = 0;
  uint16_t *units;

  PASS_EQUAL(RoundTrip(@"/tmp/report.txt"), @"/tmp/report.txt", "plain paths stay as they are");
  PASS_EQUAL(RoundTrip(@"/home/J\u00fcrgen/\u65e5\u672c.txt"), @"/home/J\u00fcrgen/\u65e5\u672c.txt",
             "letters of two and three bytes stay as they are");
  text = gad_java_utf8(pair, 2);
  PASS(strcmp(text, "\xf0\x9f\x98\x80") == 0, "a pair of UTF-16 units is one character of four bytes");
  free(text);
  units = gad_java_utf16("\xf0\x9f\x98\x80", &length);
  PASS(length == 2 && units[0] == 0xd83d && units[1] == 0xde00, "a character of four bytes is a pair");
  free(units);
  text = gad_java_utf8(lone, 3);
  PASS(strcmp(text, "a\xef\xbf\xbd" "b") == 0, "half a pair becomes U+FFFD");
  free(text);
  units = gad_java_utf16("a\xff" "b", &length);
  PASS(length == 3 && units[1] == 0xfffd, "a byte that is no UTF-8 becomes U+FFFD");
  free(units);
  units = gad_java_utf16("\xe6\x97", &length);
  PASS(length == 2 && units[0] == 0xfffd && units[1] == 0xfffd, "a character cut short is not read past the end");
  free(units);

  PASS(gad_java_panel_mode(GAD_JAVA_OPEN_DIALOG, GAD_JAVA_FILES_ONLY) == GAD_PANEL_OPEN, "open dialog");
  PASS(gad_java_panel_mode(GAD_JAVA_SAVE_DIALOG, GAD_JAVA_FILES_ONLY) == GAD_PANEL_SAVE, "save dialog");
  PASS(gad_java_panel_mode(GAD_JAVA_CUSTOM_DIALOG, GAD_JAVA_FILES_AND_DIRECTORIES) == GAD_PANEL_OPEN,
       "a dialog with its own button opens");
  PASS(gad_java_panel_mode(GAD_JAVA_SAVE_DIALOG, GAD_JAVA_DIRECTORIES_ONLY) == GAD_PANEL_FOLDER,
       "only directories: the panel chooses a folder");

  PASS_EQUAL(Patterns(@[ @"txt", @".gif", @"tar.gz" ]), @"*.txt *.gif *.tar.gz", "extensions become patterns");
  PASS_EQUAL(Patterns(@[ @"", @"*.md" ]), @"*.md", "empty extensions are left out, patterns kept");
  END_SET("JavaChooser")
  return 0;
}
