/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The files the Keyboard pane writes when a layout is applied: the login
   script, run here against a stand-in setxkbmap that records its
   arguments, and /etc/default/keyboard, written and read back. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "KeyboardSettings.h"

/* Runs the script with setxkbmap replaced by a recorder and returns one
   line per call, each argument in brackets. */
static NSString *RunScript(NSString *script, NSString *dir)
{
  NSString *log = [dir stringByAppendingPathComponent: @"calls.log"];
  NSString *fake = [dir stringByAppendingPathComponent: @"setxkbmap"];
  NSString *fakeText = [NSString stringWithFormat:
    @"#!/bin/sh\nfor a; do printf '[%%s]' \"$a\"; done >> '%@'\necho >> '%@'\n", log, log];
  [fakeText writeToFile: fake atomically: YES encoding: NSUTF8StringEncoding error: NULL];
  [[NSFileManager defaultManager] setAttributes: @{NSFilePosixPermissions: @0755}
                                   ofItemAtPath: fake error: NULL];
  [[NSFileManager defaultManager] removeItemAtPath: log error: NULL];

  NSString *bin = [NSString stringWithFormat: @"setxkbmap_bin=\"%@\"", fake];
  script = [script stringByReplacingOccurrencesOfString: @"setxkbmap_bin=\"/usr/local/bin/setxkbmap\""
                                             withString: bin];
  /* No xmodmap of the test machine may run against a display. */
  script = [script stringByReplacingOccurrencesOfString: @"command -v xmodmap"
                                             withString: @"false"];
  NSString *path = [dir stringByAppendingPathComponent: @"apply.sh"];
  [script writeToFile: path atomically: YES encoding: NSUTF8StringEncoding error: NULL];

  NSTask *task = [[NSTask new] autorelease];
  [task setLaunchPath: @"/bin/sh"];
  [task setArguments: @[path]];
  [task launch];
  [task waitUntilExit];
  if ([task terminationStatus] != 0)
    {
      return nil;
    }
  return [NSString stringWithContentsOfFile: log encoding: NSUTF8StringEncoding error: NULL];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_KeyboardFiles.%d", getpid()]];
  [[NSFileManager defaultManager] createDirectoryAtPath: dir withIntermediateDirectories: YES
                                             attributes: nil error: NULL];

  START_SET("the login script")
  NSString *script = KeyboardAutostartScript(@"pc105", @"de", @"nodeadkeys",
                                             @"altwin:swap_alt_win", NO);
  PASS([script hasPrefix: @"#!/bin/sh\n"], "the script starts with its interpreter");
  PASS_EQUAL(RunScript(script, dir),
             @"[-option][]\n[-model][pc105][-layout][de][-variant][nodeadkeys][-option][altwin:swap_alt_win]\n",
             "the old options are cleared, then model, layout, variant and options are set");

  script = KeyboardAutostartScript(@"pc104", @"us", @"", @"", NO);
  PASS_EQUAL(RunScript(script, dir), @"[-option][]\n[-model][pc104][-layout][us][-option][]\n",
             "an empty variant is left out and empty options clear the options");

  script = KeyboardAutostartScript(@"pc104", @"us", nil, nil, NO);
  PASS_EQUAL(RunScript(script, dir), @"[-option][]\n[-model][pc104][-layout][us][-option][]\n",
             "a missing variant and options count as empty");

  script = KeyboardAutostartScript(@"pc105", @"it's", @"o'brien", nil, NO);
  PASS_EQUAL(RunScript(script, dir), @"[-option][]\n[-model][pc105][-layout][it's][-variant][o'brien][-option][]\n",
             "a single quote in a value reaches setxkbmap as it is");

  PASS([script rangeOfString: @"xmodmap"].location == NSNotFound,
       "a PC keyboard gets no key swap");
  script = KeyboardAutostartScript(@"pc105", @"de", nil, nil, YES);
  PASS([script rangeOfString: @"keycode 49 = less greater"].location != NSNotFound
       && [script rangeOfString: @"keycode 94 = asciicircum degree"].location != NSNotFound,
       "an ISO keyboard with Command keys gets both keys swapped back");
  PASS(RunScript(script, dir) != nil, "the script with the swap runs without xmodmap");
  END_SET("the login script")

  START_SET("shell quoting")
  PASS_EQUAL(KeyboardShellEscaped(nil), @"", "nil is empty");
  PASS_EQUAL(KeyboardShellEscaped(@"de"), @"de", "plain text stays");
  PASS_EQUAL(KeyboardShellEscaped(@"a'b"), @"a'\\''b", "a quote closes, is escaped and reopens");
  END_SET("shell quoting")

  START_SET("/etc/default/keyboard")
  NSString *text = KeyboardDefaultFileText(@"pc105", @"de,us", @"nodeadkeys,", @"grp:alt_shift_toggle");
  PASS_EQUAL(text, @"XKBMODEL=\"pc105\"\nXKBLAYOUT=\"de,us\"\nXKBVARIANT=\"nodeadkeys,\"\n"
                   @"XKBOPTIONS=\"grp:alt_shift_toggle\"\n",
             "the four keys are written in the order the file has them");
  NSDictionary *read = KeyboardDefaultsFromFileText(text);
  PASS_EQUAL([read objectForKey: @"XKBLAYOUT"], @"de,us", "the layout reads back without quotes");
  PASS_EQUAL([read objectForKey: @"XKBOPTIONS"], @"grp:alt_shift_toggle", "the options read back");

  text = KeyboardDefaultFileText(@"pc104", @"us", nil, nil);
  PASS([text rangeOfString: @"XKBVARIANT=\"\"\n"].location != NSNotFound, "a missing variant is written empty");
  read = KeyboardDefaultsFromFileText(text);
  PASS([read objectForKey: @"XKBVARIANT"] == nil, "an empty value is not read as a setting");

  read = KeyboardDefaultsFromFileText(
    @"# KEYBOARD CONFIGURATION FILE\n\n# Consult the keyboard(5) manual page.\n\n"
    @"XKBMODEL=\"pc105\"\r\nXKBLAYOUT=fr\n  BACKSPACE = \"guess\"\nnot a setting\n");
  PASS_EQUAL([read objectForKey: @"XKBMODEL"], @"pc105", "a value is read with a CR line end");
  PASS_EQUAL([read objectForKey: @"XKBLAYOUT"], @"fr", "a value without quotes is read");
  PASS_EQUAL([read objectForKey: @"BACKSPACE"], @"guess", "spaces around the key and = are allowed");
  PASS([read count] == 3, "comments and lines without = are skipped");
  END_SET("/etc/default/keyboard")

  [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
  [pool release];
  return 0;
}
