/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "LibraryBook.h"
#import "EPUBBook.h"
#import "ComicArchive.h"

@implementation LibraryBook

- (instancetype)init
{
  self = [super init];
  if (self)
    {
      _addedDate = [NSDate date];
      _lastSpreadIndex = 0;
      _fontSize = 16.0;
      _theme = 0;
      _pageNumberMode = 0;
      _lineSpacing = 0.0;
      _pageMargin = 24.0;
      _fontFamily = nil;
    }
  return self;
}

- (instancetype)initWithEpubPath:(NSString *)path
{
  self = [self init];
  if (self)
    {
      _epubPath = [path copy];
      _title = [[path lastPathComponent] copy];
      _author = @"";
      _coverPath = nil;
      if ([ComicArchive isComicPath:path])
        {
          [self readComicDetails];
          return self;
        }
      NSError *err = nil;
      EPUBBook *book = [[EPUBBook alloc] initWithEPUBAtPath:path error:&err];
      if (book)
        {
          if ([book.title length] > 0)
            _title = [book.title copy];
          if ([book.author length] > 0)
            _author = [book.author copy];
          // The extracted files go away with cleanupExtraction, so the
          // cover is copied out first
          _coverPath = [self keepCoverAt:book.coverPath];
          _coverChecked = YES;
          [book cleanupExtraction];
        }
    }
  return self;
}

- (BOOL)needsCover
{
  return !_coverChecked || ([self isComic] && [_coverPath length] == 0);
}

- (BOOL)isComic
{
  return [ComicArchive isComicPath:_epubPath];
}

// The title and the first page, which is the cover, of a comic book
- (void)readComicDetails
{
  ComicArchive *comic = [ComicArchive archiveAtPath:_epubPath error:NULL];
  _title = [[comic title] length] > 0 ? [comic title]
                                      : [ComicArchive titleForPath:_epubPath];
  if (comic != nil)
    {
      NSString *first = [comic pageNames][0];
      _coverPath = [self keepCoverBytes:[comic dataForPageAtIndex:0 error:NULL]
                            extension:[first pathExtension]];
    }
  _coverChecked = YES;
}

+ (NSString *)coverDirectory
{
  // Lets a test keep its covers out of the user's library
  NSString *override = [[NSUserDefaults standardUserDefaults] stringForKey:@"BooksCoverDirectory"];
  if ([override length] > 0)
    {
      return override;
    }
  NSArray *dirs = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,
                                                      NSUserDomainMask, YES);
  NSString *base = [dirs firstObject];
  if (base == nil)
    {
      base = NSTemporaryDirectory();
    }
  return [[base stringByAppendingPathComponent:@"Books"] stringByAppendingPathComponent:@"Covers"];
}

// A name that stays the same for the same book between launches (NSString's
// -hash is not promised to), so a book finds its cover again
static NSString *StableName(NSString *path)
{
  uint64_t h = 1469598103934665603ULL;
  const char *bytes = [path UTF8String];
  for (const char *c = bytes; c != NULL && *c != 0; c++)
    {
      h ^= (unsigned char)*c;
      h *= 1099511628211ULL;
    }
  return [NSString stringWithFormat:@"%016llx", (unsigned long long)h];
}

- (NSString *)keepCoverAt:(NSString *)source
{
  if ([source length] == 0)
    {
      return nil;
    }
  // Read from the open book's archive: the cover is the one file of the
  // book that is written to disk
  return [self keepCoverBytes:EPUBContentData(source) extension:[source pathExtension]];
}

- (NSString *)keepCoverBytes:(NSData *)bytes extension:(NSString *)extension
{
  if (bytes == nil || [_epubPath length] == 0)
    {
      return nil;
    }
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [[self class] coverDirectory];
  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
  NSString *ext = [extension length] > 0 ? extension : @"img";
  NSString *target = [[dir stringByAppendingPathComponent:StableName([_epubPath stringByStandardizingPath])]
                         stringByAppendingPathExtension:ext];
  if (![bytes writeToFile:target atomically:YES])
    {
      return nil;
    }
  return target;
}

- (void)refreshCover
{
  if ([self isComic])
    {
      [self readComicDetails];
      return;
    }
  EPUBBook *book = [[EPUBBook alloc] initWithEPUBAtPath:_epubPath error:NULL];
  if (book != nil)
    {
      _coverPath = [self keepCoverAt:book.coverPath];
      [book cleanupExtraction];
    }
  _coverChecked = YES;
}

- (NSString *)displayTitle
{
  return (_title != nil && [_title length] > 0) ? _title : NSLocalizedString(@"Untitled", nil);
}

- (NSString *)displayAuthor
{
  return (_author != nil && [_author length] > 0) ? _author : NSLocalizedString(@"Unknown author", nil);
}

- (void)encodeWithCoder:(NSCoder *)coder
{
  [coder encodeObject:_epubPath forKey:@"epubPath"];
  [coder encodeObject:_title forKey:@"title"];
  [coder encodeObject:_author forKey:@"author"];
  [coder encodeObject:_coverPath forKey:@"coverPath"];
  [coder encodeBool:_coverChecked forKey:@"coverChecked"];
  [coder encodeObject:_addedDate forKey:@"addedDate"];
  [coder encodeInteger:(NSInteger)_lastSpreadIndex forKey:@"lastSpreadIndex"];
  [coder encodeDouble:_fontSize forKey:@"fontSize"];
  [coder encodeInteger:_theme forKey:@"theme"];
  [coder encodeInteger:_pageNumberMode forKey:@"pageNumberMode"];
  [coder encodeDouble:_lineSpacing forKey:@"lineSpacing"];
  [coder encodeDouble:_pageMargin forKey:@"pageMargin"];
  [coder encodeObject:_fontFamily forKey:@"fontFamily"];
  [coder encodeBool:_comicTwoPage forKey:@"comicTwoPage"];
  [coder encodeBool:_comicRightToLeft forKey:@"comicRightToLeft"];
  [coder encodeInteger:_comicFit forKey:@"comicFit"];
}

- (instancetype)initWithCoder:(NSCoder *)coder
{
  self = [super init];
  if (self)
    {
      _epubPath = [coder decodeObjectForKey:@"epubPath"];
      _title = [coder decodeObjectForKey:@"title"];
      _author = [coder decodeObjectForKey:@"author"];
      _coverPath = [coder decodeObjectForKey:@"coverPath"];
      _coverChecked = [coder decodeBoolForKey:@"coverChecked"];
      _addedDate = [coder decodeObjectForKey:@"addedDate"];
      _lastSpreadIndex = (NSUInteger)[coder decodeIntegerForKey:@"lastSpreadIndex"];
      _fontSize = [coder decodeDoubleForKey:@"fontSize"];
      _theme = [coder decodeIntegerForKey:@"theme"];
      _pageNumberMode = [coder decodeIntegerForKey:@"pageNumberMode"];
      _lineSpacing = [coder decodeDoubleForKey:@"lineSpacing"];
      _pageMargin = [coder decodeDoubleForKey:@"pageMargin"];
      if (_pageMargin < 4.0) _pageMargin = 24.0;
      _fontFamily = [coder decodeObjectForKey:@"fontFamily"];
      _comicTwoPage = [coder decodeBoolForKey:@"comicTwoPage"];
      _comicRightToLeft = [coder decodeBoolForKey:@"comicRightToLeft"];
      _comicFit = [coder decodeIntegerForKey:@"comicFit"];
      if (_fontSize < 8.0) _fontSize = 16.0;
    }
  return self;
}

@end
