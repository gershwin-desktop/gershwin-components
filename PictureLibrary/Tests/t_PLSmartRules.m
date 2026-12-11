/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* t_PLSmartRules.m - smart album rules on rating, keywords, text, the
 * date taken, the camera and edits; all or any of them; stored and read
 * back; and a smart album in the library following its photos.
 * Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "PLSmartRules.h"
#import "PLPhoto.h"
#import "PLEdits.h"
#import "PLLibrary.h"

static NSDate *day(int y, int m, int d)
{
  NSDateComponents *c = [[NSDateComponents new] autorelease];
  [c setYear: y]; [c setMonth: m]; [c setDay: d]; [c setHour: 12];
  NSCalendar *cal = [[[NSCalendar alloc] initWithCalendarIdentifier: NSGregorianCalendar] autorelease];
  [cal setTimeZone: [NSTimeZone defaultTimeZone]];
  return [cal dateFromComponents: c];
}

static BOOL match(PLRuleField f, PLRuleOperator op, NSString *value, PLPhoto *p)
{
  PLSmartRule *r = [PLSmartRule ruleWithField: f op: op value: value];
  return [r matchesPhoto: p eventName: @"Summer Trip" now: day(2024, 7, 1)];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  [NSTimeZone setDefaultTimeZone: [NSTimeZone timeZoneWithName: @"UTC"]];

  PLPhoto *p = [[PLPhoto new] autorelease];
  p.originalName = @"IMG_0042.JPG";
  p.title = @"Lighthouse at Dawn";
  p.photoDescription = @"Taken from the pier";
  p.keywords = @[@"Coast", @"lighthouse"];
  p.rating = 4;
  p.dateTaken = day(2024, 6, 15);
  p.cameraMake = @"Lumen";
  p.cameraModel = @"X10";

  START_SET("fields")
    PASS(match(PLRuleFieldRating, PLRuleIsGreaterThan, @"3", p), "rating more than 3");
    PASS(!match(PLRuleFieldRating, PLRuleIsGreaterThan, @"4", p), "but not more than 4");
    PASS(match(PLRuleFieldRating, PLRuleIs, @"4", p) && match(PLRuleFieldRating, PLRuleIsLessThan, @"5", p),
         "is 4, less than 5");
    PASS(match(PLRuleFieldKeyword, PLRuleIs, @"coast", p), "keyword is, in any case");
    PASS(!match(PLRuleFieldKeyword, PLRuleIs, @"coa", p), "a keyword is whole");
    PASS(match(PLRuleFieldKeyword, PLRuleContains, @"light", p), "unless it only has to contain");
    PASS(match(PLRuleFieldKeyword, PLRuleIsNot, @"forest", p) && !match(PLRuleFieldKeyword, PLRuleIsNot, @"Coast", p),
         "keyword is not");
    PASS(match(PLRuleFieldTitle, PLRuleContains, @"dawn", p), "title contains");
    PASS(match(PLRuleFieldTitle, PLRuleStartsWith, @"light", p), "title starts with");
    PASS(match(PLRuleFieldDescription, PLRuleDoesNotContain, @"beach", p), "description does not contain");
    PASS(match(PLRuleFieldEvent, PLRuleIs, @"summer trip", p), "the event's name");
    PASS(match(PLRuleFieldCamera, PLRuleContains, @"x10", p), "the camera");
    PASS(match(PLRuleFieldEdited, PLRuleIsNot, nil, p) && !match(PLRuleFieldEdited, PLRuleIs, nil, p),
         "not edited");
    PLPhoto *untitled = [[PLPhoto new] autorelease];
    untitled.originalName = @"IMG_0042.JPG";
    PASS(match(PLRuleFieldTitle, PLRuleIs, @"img_0042", untitled), "without a title, the file's name");
  END_SET("fields")

  START_SET("dates")
    PLSmartRule *r = [PLSmartRule ruleWithField: PLRuleFieldDateTaken op: PLRuleIsInTheLast value: @"30"];
    r.unit = PLRuleUnitDays;
    PASS([r matchesPhoto: p eventName: nil now: day(2024, 7, 1)], "in the last 30 days");
    PASS(![r matchesPhoto: p eventName: nil now: day(2024, 8, 1)], "not a month later");
    r.unit = PLRuleUnitMonths;
    r.value = @"12";
    PASS([r matchesPhoto: p eventName: nil now: day(2025, 6, 1)], "in the last 12 months");
    r.op = PLRuleIsNotInTheLast;
    PASS(![r matchesPhoto: p eventName: nil now: day(2025, 6, 1)], "and the opposite");
    PASS(match(PLRuleFieldDateTaken, PLRuleIsBefore, @"2024-06-16", p), "before a day");
    PASS(!match(PLRuleFieldDateTaken, PLRuleIsBefore, @"2024-06-15", p), "not before its own day");
    PASS(match(PLRuleFieldDateTaken, PLRuleIsAfter, @"2024-06-14", p), "after a day");
    PASS(!match(PLRuleFieldDateTaken, PLRuleIsAfter, @"2024-06-15", p), "after means after the whole day");
    PASS(match(PLRuleFieldDateTaken, PLRuleIs, @"2024-06-15", p), "on a day");
    PASS(!match(PLRuleFieldDateTaken, PLRuleIsBefore, @"someday", p), "a date that is none matches nothing");
  END_SET("dates")

  START_SET("all or any")
    PLSmartRules *rules = [[PLSmartRules new] autorelease];
    PASS([rules matchesPhoto: p eventName: nil now: [NSDate date]], "no rules match everything");
    rules.rules = @[[PLSmartRule ruleWithField: PLRuleFieldRating op: PLRuleIs value: @"5"],
                    [PLSmartRule ruleWithField: PLRuleFieldKeyword op: PLRuleIs value: @"coast"]];
    PASS(![rules matchesPhoto: p eventName: nil now: [NSDate date]], "all must match");
    rules.matchAll = NO;
    PASS([rules matchesPhoto: p eventName: nil now: [NSDate date]], "or any");
    PLSmartRules *back = [PLSmartRules rulesWithPropertyList: [rules propertyList]];
    PASS(!back.matchAll && [back.rules count] == 2
         && [[(PLSmartRule *)back.rules[1] value] isEqual: @"coast"], "rules are stored and read back");
    PASS([[PLSmartRule operatorsForField: PLRuleFieldDateTaken] containsObject: @(PLRuleIsInTheLast)],
         "dates offer \"in the last\"");
    PASS([[PLSmartRule nameOfOperator: PLRuleIsGreaterThan] length] > 0, "every operator has a name");
  END_SET("all or any")

  START_SET("in the library")
    PLLibrary *lib = [[PLLibrary new] autorelease];
    PLPhoto *q = [[PLPhoto new] autorelease];
    q.originalName = @"q.jpg";
    q.dateTaken = day(2024, 6, 16);
    [lib importPhotos: @[p, q] date: day(2024, 6, 20) split: PLEventSplitImport];
    PLAlbum *smart = [lib addAlbumNamed: @"Good" kind: PLAlbumKindSmart inFolder: 0];
    PLSmartRules *rules = [[PLSmartRules new] autorelease];
    rules.rules = @[[PLSmartRule ruleWithField: PLRuleFieldRating op: PLRuleIsGreaterThan value: @"2"]];
    [lib setRules: rules ofAlbum: smart];
    PASS([[lib photosInAlbum: smart now: [NSDate date]] count] == 1, "a smart album shows what matches");
    [lib setRating: 3 ofPhotos: @[q]];
    PASS([[lib photosInAlbum: smart now: [NSDate date]] count] == 2, "and follows changes");
    [lib moveToTrash: @[p]];
    PASS([[lib photosInAlbum: smart now: [NSDate date]] count] == 1, "but not into the Trash");
    [lib setEdits: [[PLEdits edits] editsByRotatingClockwise: YES] ofPhoto: q];
    PLAlbum *edited = [lib addAlbumNamed: @"Edited" kind: PLAlbumKindSmart inFolder: 0];
    rules.rules = @[[PLSmartRule ruleWithField: PLRuleFieldEdited op: PLRuleIs value: nil]];
    [lib setRules: rules ofAlbum: edited];
    PASS_EQUAL([[lib photosInAlbum: edited now: [NSDate date]] valueForKey: @"originalName"], @[@"q.jpg"],
               "edited photos");
  END_SET("in the library")

  [arp release];
  return 0;
}
