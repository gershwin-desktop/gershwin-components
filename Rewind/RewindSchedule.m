/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "RewindSchedule.h"
#import "PaneL10n.h"

#include <sys/stat.h>

NSString *const RewindJobPath = @"/usr/libexec/nextbsd/rewind";

static NSString *const SnapshotFolder = @".zfs/snapshot";
static NSString *const FileFolder = @"Library/Rewind";

static NSString *Trimmed(NSString *text)
{
  return [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
}

/* KEY=VALUE lines, the last line of a key counting. */
static void ReadLines(NSString *path, void (^pair)(NSString *key, NSString *value, NSString *line))
{
  NSString *text = [NSString stringWithContentsOfFile:path
                                             encoding:NSUTF8StringEncoding
                                                error:NULL];
  for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
    if ([Trimmed(line) length] == 0) {
      continue;
    }
    NSRange equals = [line rangeOfString:@"="];
    if (equals.location == NSNotFound) {
      pair(nil, nil, line);
    }
    else {
      pair(Trimmed([line substringToIndex:equals.location]),
           Trimmed([line substringFromIndex:equals.location + 1]), line);
    }
  }
}

/* The job stops reading a value at the first character it does not expect,
 * so "07:30 sharp" is 07:30 to it. */
static NSString *AsTheJobReads(NSString *value)
{
  NSMutableCharacterSet *allowed = [NSMutableCharacterSet alphanumericCharacterSet];
  [allowed addCharactersInString:@":"];
  NSRange stop = [value rangeOfCharacterFromSet:[allowed invertedSet]];
  return stop.location == NSNotFound ? value : [value substringToIndex:stop.location];
}

/* The local time in a name of the job's snapshots, rewind-YYYYMMDD-HHMMSS;
 * nil for any other name and for a time that does not exist. */
static NSDate *DateOfSnapshot(NSString *name)
{
  if ([name length] != 22) {
    return nil;
  }
  NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
  [formatter setLocale:[[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"]];
  [formatter setDateFormat:@"'rewind-'yyyyMMdd'-'HHmmss"];
  NSDate *date = [formatter dateFromString:name];
  /* A month 13 is rolled over instead of refused; the name made again from
   * the date tells. */
  return [[formatter stringFromDate:date] isEqualToString:name] ? date : nil;
}

@implementation RewindSchedule {
  NSString *_home;
  /* Lines of the file that are not of this pane, kept as they are. */
  NSMutableArray *_otherLines;
}

+ (BOOL)isAvailableForHome:(NSString *)home jobPath:(NSString *)jobPath
{
  BOOL directory = NO;
  NSFileManager *files = [NSFileManager defaultManager];
  return [files fileExistsAtPath:[home stringByAppendingPathComponent:SnapshotFolder]
                     isDirectory:&directory] &&
         directory && [files isExecutableFileAtPath:jobPath];
}

+ (NSArray *)frequencies
{
  return @[ @"15m", @"hourly", @"daily", @"weekly" ];
}

+ (NSArray *)keepChoices
{
  return @[ @7, @14, @30, @90 ];
}

+ (BOOL)isTime:(NSString *)time
{
  if ([time length] != 5 || [time characterAtIndex:2] != ':') {
    return NO;
  }
  for (NSUInteger i = 0; i < 5; i++) {
    unichar c = [time characterAtIndex:i];
    if (i != 2 && (c < '0' || c > '9')) {
      return NO;
    }
  }
  return [[time substringToIndex:2] integerValue] < 24 &&
         [[time substringFromIndex:3] integerValue] < 60;
}

- (NSString *)pathOfFile:(NSString *)name
{
  return [[_home stringByAppendingPathComponent:FileFolder] stringByAppendingPathComponent:name];
}

- (instancetype)initWithHome:(NSString *)home
{
  self = [super init];
  if (self == nil) {
    return nil;
  }
  _home = [home copy];
  _otherLines = [NSMutableArray array];
  NSArray *known = @[ @"enabled", @"freq", @"at", @"keep", @"thin", @"before", @"low" ];
  NSMutableDictionary *pairs = [NSMutableDictionary dictionary];
  ReadLines([self pathOfFile:@"Schedule"], ^(NSString *key, NSString *value, NSString *line) {
    if ([known containsObject:key]) {
      [pairs setObject:AsTheJobReads(value) forKey:key];
    }
    else {
      [_otherLines addObject:line];
    }
  });
  /* A value the job does not allow means its default, as the job reads it. */
  _enabled = [[pairs objectForKey:@"enabled"] isEqualToString:@"1"];
  NSString *frequency = [pairs objectForKey:@"freq"];
  _frequency = [[[self class] frequencies] containsObject:frequency] ? frequency : @"hourly";
  NSString *time = [pairs objectForKey:@"at"];
  _time = [[self class] isTime:time] ? time : @"02:00";
  _keepDays = 14;
  for (NSNumber *days in [[self class] keepChoices]) {
    if ([[days stringValue] isEqualToString:[pairs objectForKey:@"keep"]]) {
      _keepDays = [days integerValue];
    }
  }
  _thin = ![[pairs objectForKey:@"thin"] isEqualToString:@"0"];
  _beforeUpdate = ![[pairs objectForKey:@"before"] isEqualToString:@"0"];
  _removeWhenLow = ![[pairs objectForKey:@"low"] isEqualToString:@"0"];
  return self;
}

- (BOOL)usesTime
{
  return [_frequency isEqualToString:@"daily"] || [_frequency isEqualToString:@"weekly"];
}

- (BOOL)isValid
{
  return [[[self class] frequencies] containsObject:_frequency] && [[self class] isTime:_time] &&
         [[[self class] keepChoices] containsObject:@(_keepDays)];
}

- (BOOL)writeData:(NSData *)data toName:(NSString *)name error:(NSString **)error
{
  NSError *failure = nil;
  NSString *path = [self pathOfFile:name];
  /* The job reads the folder every minute: a file is only ever replaced
   * whole, never seen half written. */
  if ([[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent]
                                withIntermediateDirectories:YES
                                                 attributes:nil
                                                      error:&failure] &&
      [data writeToFile:path options:NSDataWritingAtomic error:&failure]) {
    return YES;
  }
  if (error != NULL) {
    *error = [failure localizedDescription];
  }
  return NO;
}

- (BOOL)writeWithError:(NSString **)error
{
  if (![self isValid]) {
    if (error != NULL) {
      *error = PPLocalizedString(@"The schedule has a value Rewind does not accept.");
    }
    return NO;
  }
  NSMutableString *text = [NSMutableString
      stringWithFormat:@"enabled=%d\nfreq=%@\nat=%@\nkeep=%ld\nthin=%d\nbefore=%d\nlow=%d\n",
                       _enabled ? 1 : 0, _frequency, _time, (long)_keepDays, _thin ? 1 : 0,
                       _beforeUpdate ? 1 : 0, _removeWhenLow ? 1 : 0];
  for (NSString *line in _otherLines) {
    [text appendFormat:@"%@\n", line];
  }
  return [self writeData:[text dataUsingEncoding:NSUTF8StringEncoding]
                  toName:@"Schedule"
                   error:error];
}

- (BOOL)requestSnapshotNowWithError:(NSString **)error
{
  return [self writeData:[NSData data] toName:@"SnapshotNow" error:error];
}

- (NSDictionary *)status
{
  NSMutableDictionary *status = [NSMutableDictionary dictionary];
  ReadLines([self pathOfFile:@"Status"], ^(NSString *key, NSString *value, NSString *line) {
    (void)line;
    if (key != nil) {
      [status setObject:value forKey:key];
    }
  });
  return [status count] > 0 ? status : nil;
}

+ (NSString *)textForStatus:(NSDictionary *)status
{
  if (status == nil) {
    return @"";
  }
  NSInteger count = [[status objectForKey:@"count"] integerValue];
  NSString *snapshots =
      count == 1
          ? PPLocalizedString(@"1 snapshot")
          : [NSString stringWithFormat:PPLocalizedString(@"%ld snapshots"), (long)count];
  NSString *used = [NSString
      stringWithFormat:@"%.1f MB", [[status objectForKey:@"used"] doubleValue] / 1048576.0];
  NSDate *latest = DateOfSnapshot([status objectForKey:@"latest"]);
  if (latest == nil) {
    return [NSString stringWithFormat:PPLocalizedString(@"%@, using %@."), snapshots, used];
  }
  NSString *date = [NSDateFormatter localizedStringFromDate:latest
                                                  dateStyle:NSDateFormatterMediumStyle
                                                  timeStyle:NSDateFormatterShortStyle];
  return [NSString stringWithFormat:PPLocalizedString(@"%@, the latest from %@, using %@."),
                                    snapshots, date, used];
}

@end
