/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ComicArchive.h"
#include <archive.h>
#include <archive_entry.h>

static NSString *const ComicErrorDomain = @"ComicArchive";

static NSError *ComicError(NSString *message)
{
  return [NSError errorWithDomain:ComicErrorDomain code:1
                         userInfo:@{ NSLocalizedDescriptionKey : message }];
}

// Pages of a RAR or 7z archive can only be reached by reading the entries
// before them, so a page far into the book is slow; the last pages read
// are kept so turning back and forth does not decode again.
static const NSUInteger CacheLimit = 6;

@implementation ComicArchive
{
  NSString *_path;
  NSArray<NSNumber *> *_ordinals;   // entry number in archive order, per page
  NSMutableDictionary<NSNumber *, NSData *> *_cache;
  NSMutableArray<NSNumber *> *_cacheOrder;
  NSLock *_lock;
}

+ (BOOL)isComicPath:(NSString *)path
{
  NSString *ext = [[path pathExtension] lowercaseString];
  return [@[ @"cbz", @"cbr", @"cb7", @"cbt" ] containsObject:ext];
}

+ (NSString *)titleForPath:(NSString *)path
{
  NSString *name = [[[path lastPathComponent] stringByDeletingPathExtension]
      stringByReplacingOccurrencesOfString:@"_" withString:@" "];
  NSArray *words = [name componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
  NSMutableArray *kept = [NSMutableArray array];
  for (NSString *w in words)
    {
      if ([w length] > 0)
        {
          [kept addObject:w];
        }
    }
  return [kept componentsJoinedByString:@" "];
}

+ (BOOL)isPageName:(NSString *)name
{
  for (NSString *part in [name pathComponents])
    {
      if ([part hasPrefix:@"."] || [part isEqualToString:@"__MACOSX"])
        {
          return NO;
        }
    }
  NSString *ext = [[name pathExtension] lowercaseString];
  return [@[ @"png", @"jpg", @"jpeg", @"gif", @"tif", @"tiff", @"bmp", @"webp" ]
             containsObject:ext];
}

static struct archive *OpenArchive(NSString *path, NSError **error)
{
  struct archive *a = archive_read_new();
  archive_read_support_filter_all(a);
  archive_read_support_format_zip(a);
  archive_read_support_format_rar(a);
  archive_read_support_format_rar5(a);
  archive_read_support_format_7zip(a);
  archive_read_support_format_tar(a);
  if (archive_read_open_filename(a, [path fileSystemRepresentation], 65536) != ARCHIVE_OK)
    {
      if (error != NULL)
        {
          *error = ComicError([NSString stringWithUTF8String:archive_error_string(a) ?: "cannot open"]);
        }
      archive_read_free(a);
      return NULL;
    }
  return a;
}

+ (instancetype)archiveAtPath:(NSString *)path error:(NSError **)error
{
  struct archive *a = OpenArchive(path, error);
  if (a == NULL)
    {
      return nil;
    }
  NSMutableArray<NSString *> *names = [NSMutableArray array];
  NSMutableArray<NSNumber *> *ords = [NSMutableArray array];
  NSUInteger infoOrdinal = 0;
  BOOL hasInfo = NO;
  NSUInteger ordinal = 0;
  struct archive_entry *e;
  int rc;
  while ((rc = archive_read_next_header(a, &e)) == ARCHIVE_OK || rc == ARCHIVE_WARN)
    {
      const char *p = archive_entry_pathname(e);
      NSString *name = p ? [NSString stringWithUTF8String:p] : nil;
      if (name != nil && archive_entry_filetype(e) == AE_IFREG)
        {
          if (archive_entry_is_encrypted(e))
            {
              if (error != NULL)
                {
                  *error = ComicError(NSLocalizedString(@"The comic book is encrypted.", nil));
                }
              archive_read_free(a);
              return nil;
            }
          if ([self isPageName:name])
            {
              [names addObject:name];
              [ords addObject:@(ordinal)];
            }
          else if ([[name lastPathComponent] caseInsensitiveCompare:@"ComicInfo.xml"] == NSOrderedSame)
            {
              hasInfo = YES;
              infoOrdinal = ordinal;
            }
        }
      archive_read_data_skip(a);
      ordinal++;
    }
  if (rc != ARCHIVE_EOF)
    {
      if (error != NULL)
        {
          *error = ComicError([NSString stringWithUTF8String:archive_error_string(a) ?: "damaged"]);
        }
      archive_read_free(a);
      return nil;
    }
  archive_read_free(a);
  if ([names count] == 0)
    {
      if (error != NULL)
        {
          *error = ComicError(NSLocalizedString(@"The comic book has no pages.", nil));
        }
      return nil;
    }

  NSMutableArray<NSNumber *> *idx = [NSMutableArray array];
  for (NSUInteger i = 0; i < [names count]; i++)
    {
      [idx addObject:@(i)];
    }
  [idx sortUsingComparator:^NSComparisonResult(NSNumber *x, NSNumber *y) {
    return [names[[x unsignedIntegerValue]] compare:names[[y unsignedIntegerValue]]
                                            options:(NSNumericSearch | NSCaseInsensitiveSearch)];
  }];
  ComicArchive *c = [[ComicArchive alloc] init];
  c->_path = [path copy];
  NSMutableArray *sortedNames = [NSMutableArray array];
  NSMutableArray *sortedOrds = [NSMutableArray array];
  for (NSNumber *i in idx)
    {
      [sortedNames addObject:names[[i unsignedIntegerValue]]];
      [sortedOrds addObject:ords[[i unsignedIntegerValue]]];
    }
  c->_pageNames = sortedNames;
  c->_ordinals = sortedOrds;
  c->_cache = [NSMutableDictionary dictionary];
  c->_cacheOrder = [NSMutableArray array];
  c->_lock = [[NSLock alloc] init];
  if (hasInfo)
    {
      NSData *xml = [c dataAtOrdinal:infoOrdinal error:NULL];
      c->_title = [ComicArchive titleFromComicInfo:xml];
    }
  return c;
}

+ (NSString *)titleFromComicInfo:(NSData *)xml
{
  if (xml == nil)
    {
      return nil;
    }
  NSString *s = [[NSString alloc] initWithData:xml encoding:NSUTF8StringEncoding];
  NSRange open = [s rangeOfString:@"<Title>"];
  NSRange close = [s rangeOfString:@"</Title>"];
  if (s == nil || open.location == NSNotFound || close.location == NSNotFound
      || close.location < NSMaxRange(open))
    {
      return nil;
    }
  NSString *t = [[s substringWithRange:NSMakeRange(NSMaxRange(open), close.location - NSMaxRange(open))]
      stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  return [t length] > 0 ? t : nil;
}

// Reads one entry; formats without random access are read from the start.
- (NSData *)dataAtOrdinal:(NSUInteger)target error:(NSError **)error
{
  struct archive *a = OpenArchive(_path, error);
  if (a == NULL)
    {
      return nil;
    }
  NSData *result = nil;
  struct archive_entry *e;
  NSUInteger ordinal = 0;
  int rc;
  while ((rc = archive_read_next_header(a, &e)) == ARCHIVE_OK || rc == ARCHIVE_WARN)
    {
      if (ordinal == target)
        {
          la_int64_t size = archive_entry_size(e);
          NSMutableData *buf = [NSMutableData dataWithCapacity:size > 0 ? (NSUInteger)size : 65536];
          char chunk[65536];
          la_ssize_t n;
          while ((n = archive_read_data(a, chunk, sizeof(chunk))) > 0)
            {
              [buf appendBytes:chunk length:(NSUInteger)n];
            }
          if (n < 0)
            {
              if (error != NULL)
                {
                  *error = ComicError([NSString stringWithUTF8String:archive_error_string(a) ?: "read error"]);
                }
            }
          else
            {
              result = buf;
            }
          break;
        }
      archive_read_data_skip(a);
      ordinal++;
    }
  archive_read_free(a);
  if (result == nil && error != NULL && *error == nil)
    {
      *error = ComicError(@"The page is missing.");
    }
  return result;
}

- (NSData *)dataForPageAtIndex:(NSUInteger)index error:(NSError **)error
{
  if (index >= [_pageNames count])
    {
      if (error != NULL)
        {
          *error = ComicError(@"No such page.");
        }
      return nil;
    }
  [_lock lock];
  NSData *hit = _cache[@(index)];
  [_lock unlock];
  if (hit != nil)
    {
      return hit;
    }
  NSData *d = [self dataAtOrdinal:[_ordinals[index] unsignedIntegerValue] error:error];
  if (d != nil)
    {
      [_lock lock];
      _cache[@(index)] = d;
      [_cacheOrder addObject:@(index)];
      while ([_cacheOrder count] > CacheLimit)
        {
          [_cache removeObjectForKey:_cacheOrder[0]];
          [_cacheOrder removeObjectAtIndex:0];
        }
      [_lock unlock];
    }
  return d;
}

@end
