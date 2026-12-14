/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What appwrap reads from a desktop entry, and how it turns the Name into a
   file name and the Exec line into a command without field codes. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "DesktopFileParser.h"
#import "GWUtils.h"

static DesktopFileParser *Parse(NSString *dir, NSString *name, NSString *text)
{
  NSString *path = [dir stringByAppendingPathComponent: name];
  [text writeToFile: path atomically: YES encoding: NSUTF8StringEncoding error: NULL];
  return [[[DesktopFileParser alloc] initWithFile: path] autorelease];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  /* Errors go to stderr only, never into an alert. */
  setenv("APPWRAP_NO_GUI", "1", 1);
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_DesktopEntry.%d", getpid()]];
  [[NSFileManager defaultManager] createDirectoryAtPath: dir withIntermediateDirectories: YES
                                             attributes: nil error: NULL];
  DesktopFileParser *entry;

  START_SET("reading a desktop entry")
  entry = Parse(dir, @"editor.desktop",
    @"# A comment before the group\n"
    @"[Desktop Entry]\n"
    @"Type=Application\n"
    @"Name=Text Editor\n"
    @"Name[de]=Texteditor\n"
    @"  Comment = Edit plain text files  \n"
    @"# Exec=commented-out\n"
    @"Exec=editor --mode=plain %F\n"
    @"MimeType=text/plain;text/x-log;\n"
    @"Broken line without equals\n"
    @"\n"
    @"[Desktop Action new-window]\n"
    @"Name=New Window\n"
    @"Exec=editor --new-window\n");
  PASS(entry != nil, "the file is read");
  PASS_EQUAL([entry stringForKey: @"Name"], @"Text Editor", "the name is read");
  PASS_EQUAL([entry stringForKey: @"Name[de]"], @"Texteditor", "a translated name is a key of its own");
  PASS_EQUAL([entry stringForKey: @"Comment"], @"Edit plain text files", "spaces around key and value go");
  PASS_EQUAL([entry stringForKey: @"Exec"], @"editor --mode=plain %F",
             "an = in the value is kept and actions do not override the entry");
  PASS_EQUAL([entry arrayForKey: @"MimeType"], (@[@"text/plain", @"text/x-log", @""]),
             "a list splits at semicolons, the closing one leaving an empty item");
  PASS([entry stringForKey: @"Broken line without equals"] == nil, "a line without = is skipped");
  PASS([entry arrayForKey: @"Categories"] == nil, "a missing list is nil");

  entry = Parse(dir, @"crlf.desktop",
    @"[Desktop Entry]\r\nName=Windows Tool\r\nExec=tool %u\r\n");
  PASS_EQUAL([entry stringForKey: @"Name"], @"Windows Tool", "a file with CR LF line ends is read");
  PASS_EQUAL([entry stringForKey: @"Exec"], @"tool %u", "and its values carry no CR");

  entry = Parse(dir, @"other.desktop", @"[Something Else]\nName=Nope\n");
  PASS(entry != nil && [entry stringForKey: @"Name"] == nil,
       "keys outside the Desktop Entry group are ignored");

  PASS([[[DesktopFileParser alloc] initWithFile: [dir stringByAppendingPathComponent: @"missing.desktop"]]
         autorelease] == nil, "a missing file gives no parser");
  END_SET("reading a desktop entry")

  START_SET("file names")
  PASS_EQUAL([GWUtils sanitizeFileName: @"Text Editor"], @"Text Editor", "a plain name stays");
  PASS_EQUAL([GWUtils sanitizeFileName: @"AC/DC Player"], @"AC-DC Player", "a slash becomes a dash");
  PASS_EQUAL([GWUtils sanitizeFileName: @"  Two\t\tWords\n"], @"Two Words", "white space is collapsed");
  PASS_EQUAL([GWUtils sanitizeFileName: @"Bell\aName"], @"Bell Name", "a control character becomes a space");
  PASS_EQUAL([GWUtils sanitizeFileName: @" \t "], @"application", "an empty name becomes application");
  PASS_EQUAL([GWUtils sanitizeFileName: nil], @"", "nil gives an empty name");
  END_SET("file names")

  START_SET("Exec lines")
  PASS_EQUAL([GWUtils sanitizeExecCommand: @"editor %F"], @"editor", "a file list code goes");
  PASS_EQUAL([GWUtils sanitizeExecCommand: @"viewer %u --flag %i %c %k"], @"viewer --flag",
             "every field code goes and the spaces close up");
  PASS_EQUAL([GWUtils sanitizeExecCommand: @"old %d %D %n %N %v %m tool"], @"old tool",
             "deprecated field codes go too");
  PASS_EQUAL([GWUtils sanitizeExecCommand: @"printf 100%%"], @"printf 100%", "a double percent is one percent");
  PASS_EQUAL([GWUtils sanitizeExecCommand: @"date +%%F %U"], @"date +%F",
             "a double percent before a code letter stays a percent and the letter");
  PASS_EQUAL([GWUtils sanitizeExecCommand: @"tool --at=50%"], @"tool --at=50%", "a percent at the end stays");
  PASS_EQUAL([GWUtils sanitizeExecCommand: @"tool %z"], @"tool %z", "an unknown code is kept");
  PASS([GWUtils sanitizeExecCommand: nil] == nil, "nil stays nil");
  END_SET("Exec lines")

  START_SET("extensions of a type")
  /* A type no system knows falls back to its subtype, after a plus. */
  PASS_EQUAL([GWUtils extensionsForMIMEType: @"application/x-gershwin-unit-test+json"], @[@"json"],
             "an unknown structured type uses the part after the plus");
  PASS_EQUAL([GWUtils extensionsForMIMEType: @"application/x-gershwin-unit-test"],
             @[@"x-gershwin-unit-test"], "an unknown type uses its subtype");
  PASS([GWUtils extensionsForMIMEType: @"nonsense"] == nil, "a string that is no type has none");
  PASS([GWUtils extensionsForMIMEType: nil] == nil, "nil has none");
  END_SET("extensions of a type")

  [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
  [pool release];
  return 0;
}
