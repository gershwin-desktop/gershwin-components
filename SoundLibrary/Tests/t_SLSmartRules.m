/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_SLSmartRules.m - which songs a smart playlist's rules take: every
 * kind of field and operator, all or any, limits by count, time and size
 * and the order they choose by, and rules read back from the file.
 * Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "SLSmartRules.h"
#import "SLTrack.h"

static NSDate *now(void)
{
  return [NSDate dateWithTimeIntervalSince1970: 1800000000];
}

static SLTrack *song(NSString *name, NSString *artist, NSString *genre, NSInteger year,
                     NSInteger stars, NSInteger plays, NSInteger seconds, NSInteger daysAgo)
{
  SLTrack *t = [[SLTrack new] autorelease];
  t.name = name;
  t.artist = artist;
  t.genre = genre;
  t.year = year;
  [t setStars: stars];
  t.playCount = plays;
  t.totalTime = seconds * 1000;
  t.size = seconds * 16000;
  t.persistentID = [NSString stringWithFormat: @"%016lX", (unsigned long)[name hash]];
  t.dateAdded = [now() dateByAddingTimeInterval: -daysAgo * 86400.0];
  if (plays > 0)
    {
      t.playDate = [now() dateByAddingTimeInterval: -daysAgo * 3600.0];
    }
  return t;
}

static NSArray *library(void)
{
  return @[song(@"Alpha", @"The Waves", @"Rock", 1971, 5, 30, 200, 400),
           song(@"Beta", @"Waves of Sound", @"Jazz", 1985, 3, 2, 300, 20),
           song(@"Gamma", @"Quiet Room", @"Jazz", 2001, 0, 0, 400, 2),
           song(@"Delta", @"The Waves", @"Rock", 1999, 4, 10, 100, 9),
           song(@"Epsilon", @"Pianist", @"Classical", 2010, 1, 1, 600, 1)];
}

static NSArray *match(SLSmartRules *rules)
{
  return [[rules tracksMatchingTracks: library() now: now() seed: @"seed"] valueForKey: @"name"];
}

static SLSmartRules *one(NSString *field, NSString *op, id value)
{
  SLSmartRules *r = [[SLSmartRules new] autorelease];
  [r.rules addObject: [SLSmartRule ruleWithField: field op: op value: value]];
  return r;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("text")
    PASS_EQUAL(match(one(SLRuleFieldArtist, SLRuleOpContains, @"waves")),
               (@[@"Alpha", @"Beta", @"Delta"]), "contains, ignoring case");
    PASS_EQUAL(match(one(SLRuleFieldArtist, SLRuleOpDoesNotContain, @"waves")),
               (@[@"Gamma", @"Epsilon"]), "does not contain");
    PASS_EQUAL(match(one(SLRuleFieldArtist, SLRuleOpIs, @"the waves")),
               (@[@"Alpha", @"Delta"]), "is");
    PASS_EQUAL(match(one(SLRuleFieldGenre, SLRuleOpIsNot, @"Jazz")),
               (@[@"Alpha", @"Delta", @"Epsilon"]), "is not");
    PASS_EQUAL(match(one(SLRuleFieldName, SLRuleOpStartsWith, @"ep")), @[@"Epsilon"], "starts with");
    PASS_EQUAL(match(one(SLRuleFieldName, SLRuleOpEndsWith, @"TA")),
               (@[@"Beta", @"Delta"]), "ends with");
    PASS([match(one(SLRuleFieldComments, SLRuleOpContains, @"")) count] == 5,
         "contains nothing matches everything");
  END_SET("text")

  START_SET("numbers, ratings and dates")
    PASS_EQUAL(match(one(SLRuleFieldYear, SLRuleOpLessThan, @"1990")),
               (@[@"Alpha", @"Beta"]), "is less than");
    PASS_EQUAL(match(one(SLRuleFieldPlayCount, SLRuleOpGreaterThan, @"5")),
               (@[@"Alpha", @"Delta"]), "is greater than");
    SLSmartRules *range = one(SLRuleFieldYear, SLRuleOpInRange, @"2001");
    [[range.rules objectAtIndex: 0] setValue2: @"1985"];
    PASS_EQUAL(match(range), (@[@"Beta", @"Gamma", @"Delta"]),
               "is in the range, inclusive, in either order");
    PASS_EQUAL(match(one(SLRuleFieldTime, SLRuleOpIs, @"300")), @[@"Beta"], "time in seconds");
    PASS_EQUAL(match(one(SLRuleFieldRatingName, SLRuleOpGreaterThan, @3)),
               (@[@"Alpha", @"Delta"]), "ratings in stars");
    PASS_EQUAL(match(one(SLRuleFieldRatingName, SLRuleOpIs, @0)), @[@"Gamma"], "no stars");
    PASS_EQUAL(match(one(SLRuleFieldDateAdded, SLRuleOpInLastDays, @"10")),
               (@[@"Gamma", @"Delta", @"Epsilon"]), "added in the last days");
    PASS_EQUAL(match(one(SLRuleFieldDateAdded, SLRuleOpNotInLastDays, @"10")),
               (@[@"Alpha", @"Beta"]), "not in the last days");
    PASS_EQUAL(match(one(SLRuleFieldLastPlayed, SLRuleOpNotInLastDays, @"1")),
               (@[@"Alpha", @"Gamma"]), "never played is not in the last days");
    PASS_EQUAL(match(one(SLRuleFieldDateAdded, SLRuleOpBefore,
                         [now() dateByAddingTimeInterval: -100 * 86400.0])),
               @[@"Alpha"], "added before a date");
    PASS_EQUAL(match(one(SLRuleFieldLastPlayed, SLRuleOpAfter,
                         [now() dateByAddingTimeInterval: -86400.0])),
               (@[@"Beta", @"Delta", @"Epsilon"]), "played after a date; never played is not");
  END_SET("numbers, ratings and dates")

  START_SET("all or any")
    SLSmartRules *r = one(SLRuleFieldGenre, SLRuleOpIs, @"Rock");
    [r.rules addObject: [SLSmartRule ruleWithField: SLRuleFieldYear op: SLRuleOpGreaterThan
                                             value: @"1980"]];
    PASS_EQUAL(match(r), @[@"Delta"], "all rules must match");
    r.matchAll = NO;
    PASS_EQUAL(match(r), (@[@"Alpha", @"Beta", @"Gamma", @"Delta", @"Epsilon"]),
               "any rule may match");
    [r.rules removeAllObjects];
    PASS([match(r) count] == 5, "no rules take every song");
  END_SET("all or any")

  START_SET("limits")
    SLSmartRules *r = [[SLSmartRules new] autorelease];
    r.limited = YES;
    r.limitAmount = 2;
    r.limitSelectedBy = SLSelectMostPlayed;
    PASS_EQUAL(match(r), (@[@"Alpha", @"Delta"]), "the two most played, in that order");
    r.limitSelectedBy = SLSelectHighestRating;
    PASS_EQUAL(match(r), (@[@"Alpha", @"Delta"]), "the two best rated");
    r.limitSelectedBy = SLSelectMostRecentlyAdded;
    PASS_EQUAL(match(r), (@[@"Epsilon", @"Gamma"]), "the two added last");
    r.limitSelectedBy = SLSelectLeastRecentlyPlayed;
    PASS_EQUAL(match(r), (@[@"Gamma", @"Alpha"]), "never played counts as longest ago");
    r.limitSelectedBy = SLSelectName;
    r.limitUnit = SLLimitMinutes;
    r.limitAmount = 10;
    PASS_EQUAL(match(r), (@[@"Alpha", @"Beta", @"Delta"]),
               "minutes: songs are taken while they fit (Gamma would not)");
    r.limitUnit = SLLimitMB;
    r.limitAmount = 8;
    PASS([match(r) count] == 2, "megabytes");
    r.limitUnit = SLLimitSongs;
    r.limitAmount = 3;
    r.limitSelectedBy = SLSelectRandom;
    NSArray *first = match(r);
    PASS([first count] == 3, "three at random");
    PASS_EQUAL(match(r), first, "the same three for the same seed");
    NSArray *other = [[r tracksMatchingTracks: library() now: now() seed: @"another"]
      valueForKey: @"name"];
    PASS([other count] == 3, "another seed picks three too (%s)", [[other description] UTF8String]);
  END_SET("limits")

  START_SET("the rules in the file")
    SLSmartRules *r = one(SLRuleFieldDateAdded, SLRuleOpBefore, now());
    [r.rules addObject: [SLSmartRule ruleWithField: @"No Such Field" op: SLRuleOpIs value: @"x"]];
    r.matchAll = NO;
    r.liveUpdating = NO;
    r.limited = YES;
    r.limitAmount = 5;
    r.limitUnit = SLLimitGB;
    NSDictionary *plist = [r propertyList];
    PASS([NSPropertyListSerialization dataWithPropertyList: plist
           format: NSPropertyListXMLFormat_v1_0 options: 0 error: NULL] != nil,
         "the rules are a property list");
    SLSmartRules *back = [SLSmartRules rulesWithPropertyList: plist];
    PASS(!back.matchAll && !back.liveUpdating && back.limited && back.limitAmount == 5
         && [back.limitUnit isEqual: SLLimitGB], "and read back");
    PASS([back.rules count] == 1, "a rule of an unknown field is left out");
    PASS_EQUAL([[back.rules objectAtIndex: 0] value], now(), "a date value survives");
    PASS([SLSmartRules rulesWithPropertyList: (id)@"junk"] == nil, "junk is no rules");
    PASS([[SLSmartRules operatorsForField: SLRuleFieldRatingName] count] == 4
         && [SLSmartRules typeOfField: SLRuleFieldLastPlayed] == SLRuleFieldDate,
         "each field offers the operators of its kind");
  END_SET("the rules in the file")

  [arp release];
  return 0;
}
