/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, SCTwoSidedPass)
{
  SCTwoSidedPassFronts,
  SCTwoSidedPassBacks
};

typedef NS_ENUM(NSInteger, SCTwoSidedMethod)
{
  SCTwoSidedNone,
  /* The user turns the stack over */
  SCTwoSidedSemiManual,
  /* The scanner sees both sides */
  SCTwoSidedDuplex
};

/*
 * A stack of two-sided sheets scanned by hand with a feeder that sees one
 * side: first all front sides, then, with the whole stack turned over, all
 * back sides. Turning the stack over reverses it, so the first back scanned
 * belongs to the last sheet.
 */
@interface SCTwoSidedScan : NSObject

@property (nonatomic) SCTwoSidedPass pass;
@property (nonatomic, readonly) NSArray *fronts;
@property (nonatomic, readonly) NSArray *backs;

/* For the chosen source of a scanner that has the given sources */
+ (SCTwoSidedMethod) methodForSource: (NSString *)source
                        amongSources: (NSArray *)sources;
+ (NSString *) duplexSourceAmong: (NSArray *)sources;
+ (NSString *) singleSidedSourceAmong: (NSArray *)sources;

/* Goes to the side of the current pass */
- (void) addPage: (id)page;

/* Before the back sides are scanned again; returns the dropped pages */
- (NSArray *) removeBacks;

/* The pages in reading order, nil when fronts and backs do not pair up */
- (NSArray *) collatedPages;

@end
