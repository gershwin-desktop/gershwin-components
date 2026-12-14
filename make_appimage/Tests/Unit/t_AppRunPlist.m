/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* How AppRun, the launcher of every AppImage, reads the main executable
   and theme from AppRun.plist.  The plist is mapped from the file, so the
   reader must keep within the length it is given: a file that fills its
   last page has no NUL after it. */

#import <Foundation/Foundation.h>
#import "Testing.h"

/* AppRun is a program of its own; its main is renamed so the test's runs.
   Where GNUstep renames main itself (FreeBSD, to see the arguments),
   that renaming must come back for the test's own main. */
#pragma push_macro("main")
#undef main
#define main AppRunMain
#include "../../AppRun.c"
#undef main
#pragma pop_macro("main")

static NSString *Get(const char *xml, size_t len, const char *key, size_t outsz)
{
  char out[256];
  if (plist_get_string(xml, len, key, out, outsz) != 0)
    {
      return nil;
    }
  return [NSString stringWithUTF8String: out];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  const char *plist =
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<plist version=\"1.0\">\n<dict>\n"
    "\t<key>mainExecutable</key>\n\t<string>Resources/Calculator.app/Calculator</string>\n"
    "\t<key>theme</key><string>Eau</string>\n"
    "\t<key>empty</key><string></string>\n"
    "\t<key>number</key><integer>3</integer>\n"
    "</dict>\n</plist>\n";
  size_t len = strlen(plist);

  START_SET("reading AppRun.plist")
  PASS_EQUAL(Get(plist, len, "mainExecutable", 256), @"Resources/Calculator.app/Calculator",
             "the main executable is read across the line break");
  PASS_EQUAL(Get(plist, len, "theme", 256), @"Eau", "a value right after its key is read");
  PASS_EQUAL(Get(plist, len, "empty", 256), @"", "an empty string is read as empty");
  PASS(Get(plist, len, "number", 256) == nil, "a value that is no string is not read");
  PASS(Get(plist, len, "missing", 256) == nil, "a missing key is not found");
  PASS_EQUAL(Get(plist, len, "theme", 3), @"Ea", "a value is cut to the room given, with its NUL");

  const char *crlf = "<dict>\r\n<key>theme</key>\r\n<string>Dark</string>\r\n</dict>\r\n";
  PASS_EQUAL(Get(crlf, strlen(crlf), "theme", 256), @"Dark", "a plist with CR LF line ends is read");
  END_SET("reading AppRun.plist")

  START_SET("keeping within the mapped length")
  /* The text past len stands for whatever follows the mapping. */
  const char *cut = "<dict><key>mainExecutable</key><string>App</string>"
                    "<key>theme</key><string>Eau</string></dict>";
  size_t upToTheme = strstr(cut, "<key>theme") - cut;
  PASS(Get(cut, upToTheme, "theme", 256) == nil, "a key past the end is not found");
  PASS_EQUAL(Get(cut, upToTheme, "mainExecutable", 256), @"App", "a key before the end still is");
  size_t insideValue = strstr(cut, "App</string>") - cut + 2;
  PASS(Get(cut, insideValue, "mainExecutable", 256) == nil,
       "a value whose closing tag lies past the end is not read");
  size_t insideOpening = strstr(cut, "<string>App") - cut + 4;
  PASS(Get(cut, insideOpening, "mainExecutable", 256) == nil,
       "an opening tag cut by the end is not read");
  PASS(Get(cut, 0, "theme", 256) == nil, "nothing is found in nothing");
  char out[8] = "x";
  PASS(plist_get_string(NULL, 10, "theme", out, sizeof(out)) == -1, "no plist is refused");
  PASS(plist_get_string(cut, strlen(cut), "theme", out, 0) == -1, "no room for the value is refused");
  END_SET("keeping within the mapped length")

  [pool release];
  return 0;
}
