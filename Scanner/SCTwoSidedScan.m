/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SCTwoSidedScan.h"

@implementation SCTwoSidedScan
{
  NSMutableArray *_fronts;
  NSMutableArray *_backs;
}

- (instancetype) init
{
  self = [super init];
  if (self)
    {
      _fronts = [NSMutableArray array];
      _backs = [NSMutableArray array];
    }
  return self;
}

- (NSArray *) fronts
{
  return [_fronts copy];
}

- (NSArray *) backs
{
  return [_backs copy];
}

static BOOL
SCSourceNameContains(NSString *source, NSString *word)
{
  return source != nil
    && [[source lowercaseString] rangeOfString: word].location != NSNotFound;
}

static BOOL
SCSourceIsFeeder(NSString *source)
{
  return SCSourceNameContains(source, @"adf")
    || SCSourceNameContains(source, @"feeder")
    || SCSourceNameContains(source, @"duplex");
}

+ (SCTwoSidedMethod) methodForSource: (NSString *)source
                        amongSources: (NSArray *)sources
{
  if (!SCSourceIsFeeder(source))
    {
      return SCTwoSidedNone;
    }
  if (SCSourceNameContains(source, @"duplex")
      || [self duplexSourceAmong: sources] != nil)
    {
      return SCTwoSidedDuplex;
    }
  return SCTwoSidedSemiManual;
}

+ (NSString *) duplexSourceAmong: (NSArray *)sources
{
  for (NSString *source in sources)
    {
      if (SCSourceNameContains(source, @"duplex"))
        {
          return source;
        }
    }
  return nil;
}

+ (NSString *) singleSidedSourceAmong: (NSArray *)sources
{
  for (NSString *source in sources)
    {
      if (SCSourceIsFeeder(source) && !SCSourceNameContains(source, @"duplex")
          && !SCSourceNameContains(source, @"back"))
        {
          return source;
        }
    }
  return nil;
}

- (void) addPage: (id)page
{
  [(_pass == SCTwoSidedPassFronts ? _fronts : _backs) addObject: page];
}

- (NSArray *) removeBacks
{
  NSArray *dropped = [self backs];

  [_backs removeAllObjects];
  return dropped;
}

- (NSArray *) collatedPages
{
  NSUInteger sheets = [_fronts count];
  NSMutableArray *pages;
  NSUInteger i;

  if (sheets == 0 || [_backs count] != sheets)
    {
      return nil;
    }
  pages = [NSMutableArray arrayWithCapacity: 2 * sheets];
  for (i = 0; i < sheets; i++)
    {
      [pages addObject: [_fronts objectAtIndex: i]];
      [pages addObject: [_backs objectAtIndex: sheets - 1 - i]];
    }
  return pages;
}

@end
