/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_ComicSpread.m - which comic pages share the screen: single mode, the
 * cover alone, pairs, wide pages alone, stepping forward and back. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "ComicSpread.h"

int main(int argc, char **argv)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  BOOL (^none)(NSUInteger) = ^BOOL(NSUInteger p) { return NO; };
  BOOL (^page4wide)(NSUInteger) = ^BOOL(NSUInteger p) { return p == 4; };

  PASS(NSEqualRanges([ComicSpread spreadAtIndex:3 pageCount:10 twoPage:NO isWide:none], NSMakeRange(3, 1)),
       "single mode: one page");
  PASS(NSEqualRanges([ComicSpread spreadAtIndex:0 pageCount:10 twoPage:YES isWide:none], NSMakeRange(0, 1)),
       "the cover stands alone");
  PASS(NSEqualRanges([ComicSpread spreadAtIndex:1 pageCount:10 twoPage:YES isWide:none], NSMakeRange(1, 2)),
       "pages 1 and 2 pair");
  PASS(NSEqualRanges([ComicSpread spreadAtIndex:9 pageCount:10 twoPage:YES isWide:none], NSMakeRange(9, 1)),
       "a last odd page stands alone");
  PASS(NSEqualRanges([ComicSpread spreadAtIndex:3 pageCount:10 twoPage:YES isWide:page4wide], NSMakeRange(3, 1)),
       "a page before a wide one stands alone");
  PASS(NSEqualRanges([ComicSpread spreadAtIndex:4 pageCount:10 twoPage:YES isWide:page4wide], NSMakeRange(4, 1)),
       "a wide page stands alone");
  PASS(NSEqualRanges([ComicSpread spreadAtIndex:10 pageCount:10 twoPage:YES isWide:none], NSMakeRange(0, 0)),
       "past the end: nothing");

  PASS([ComicSpread nextStartFrom:0 pageCount:10 twoPage:YES isWide:none] == 1, "next from the cover");
  PASS([ComicSpread nextStartFrom:1 pageCount:10 twoPage:YES isWide:none] == 3, "next from a pair");
  PASS([ComicSpread nextStartFrom:9 pageCount:10 twoPage:YES isWide:none] == 9, "no next at the end");
  PASS([ComicSpread previousStartFrom:3 pageCount:10 twoPage:YES isWide:none] == 1, "previous of a pair");
  PASS([ComicSpread previousStartFrom:1 pageCount:10 twoPage:YES isWide:none] == 0, "previous is the cover");
  PASS([ComicSpread previousStartFrom:0 pageCount:10 twoPage:YES isWide:none] == 0, "no previous at the start");
  PASS([ComicSpread previousStartFrom:5 pageCount:10 twoPage:YES isWide:page4wide] == 4, "previous is a wide page");
  PASS([ComicSpread previousStartFrom:4 pageCount:10 twoPage:YES isWide:page4wide] == 3, "previous of a wide page");
  PASS([ComicSpread previousStartFrom:5 pageCount:10 twoPage:NO isWide:none] == 4, "single: one back");

  [pool release];
  return 0;
}
