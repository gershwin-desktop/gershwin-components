/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AGSearchIndex.h"
#import "AGApp.h"
#import "AGAuthor.h"
#import "AGCatalog.h"
#import "AGCategoryNames.h"
#include <string.h>

typedef enum
{
  AGRankOpensNameWord = 0, // every term opens a word of the name
  AGRankInName,            // every term is somewhere in the name
  AGRankElsewhere,         // every term matched somewhere
  AGRankCount,
  AGRankNone = AGRankCount
} AGRank;

/* Where the texts of one application begin; each ends with a zero byte. */
typedef struct
{
  size_t name;
  size_t others;
} AGIndexedTexts;

// Both sides are folded and then compared byte by byte: asking
// rangeOfString:options: for these two options at once finds nothing on some
// systems, while folding gives exactly the same comparison and can be
// checked with a plain search. The nil locale keeps the result independent of
// the desktop language, so a query typed in one language finds the same apps
// in another.
static NSArray<NSString *> *AGFoldedWords(NSString *text)
{
  NSString *folded = [text stringByFoldingWithOptions:NSCaseInsensitiveSearch
                                                      | NSDiacriticInsensitiveSearch
                                               locale:nil];
  NSMutableArray<NSString *> *words = [NSMutableArray array];
  for (NSString *word in [folded componentsSeparatedByCharactersInSet:
                            [NSCharacterSet whitespaceAndNewlineCharacterSet]])
    {
      if ([word length] > 0)
        {
          [words addObject:word];
        }
    }
  return words;
}

/* Lossy, because a feed may hold halves of characters, which have no bytes. */
static NSData *AGBytes(NSString *text)
{
  NSMutableData *bytes = [[text dataUsingEncoding:NSUTF8StringEncoding
                             allowLossyConversion:YES] mutableCopy];
  [bytes appendBytes:"" length:1];
  return bytes;
}

static size_t AGAppendText(NSMutableData *all, NSString *text)
{
  size_t start = [all length];
  [all appendData:AGBytes(text)];
  return start;
}

// "net" opens a word of "apache netbeans", "beans" does not: a term the user
// could have typed at the front of a name ranks above one buried in it.
static BOOL AGOpensWord(const char *name, const char *term)
{
  for (const char *found = strstr(name, term); found != NULL; found = strstr(found + 1, term))
    {
      if (found == name || found[-1] == ' ')
        {
          return YES;
        }
    }
  return NO;
}

static AGRank AGRankOfTexts(const char *name, const char *others,
                            NSArray<NSData *> *terms)
{
  AGRank rank = AGRankOpensNameWord;
  for (NSData *data in terms)
    {
      const char *term = [data bytes];
      if (strstr(name, term) == NULL)
        {
          if (strstr(others, term) == NULL)
            {
              return AGRankNone;
            }
          rank = AGRankElsewhere;
        }
      else if (rank == AGRankOpensNameWord && !AGOpensWord(name, term))
        {
          rank = AGRankInName;
        }
    }
  return rank;
}

/* Everything besides the name that finds an application, a line for each so
   that no match runs from one text into the next. */
static NSString *AGOtherTexts(AGApp *app)
{
  NSMutableArray<NSString *> *texts = [NSMutableArray arrayWithArray:[app keywords]];
  if ([app descriptionText] != nil)
    {
      [texts addObject:[app descriptionText]];
    }
  for (NSString *category in [app categories])
    {
      // Both spellings: the sidebar says "Audio & Video" while the feed says
      // "AudioVideo", and a typed word should find the app either way.
      [texts addObject:category];
      [texts addObject:[AGCategoryNames displayNameForCategory:category]];
    }
  for (AGAuthor *author in [app authors])
    {
      if ([author name] != nil)
        {
          [texts addObject:[author name]];
        }
    }
  return [AGFoldedWords([texts componentsJoinedByString:@"\n"]) componentsJoinedByString:@"\n"];
}

@implementation AGSearchIndex
{
  AGCatalog *_catalog;
  NSMutableData *_bytes;
  NSMutableData *_texts;
}

- (instancetype)initWithCatalog:(AGCatalog *)catalog
{
  self = [super init];
  if (self != nil)
    {
      _catalog = catalog;
      _bytes = [[NSMutableData alloc] init];
      _texts = [[NSMutableData alloc] initWithCapacity:
          [[catalog apps] count] * sizeof(AGIndexedTexts)];
      for (AGApp *app in [catalog apps])
        {
          @autoreleasepool
            {
              AGIndexedTexts texts;
              texts.name = AGAppendText(_bytes,
                  [AGFoldedWords([app displayName]) componentsJoinedByString:@" "]);
              texts.others = AGAppendText(_bytes, AGOtherTexts(app));
              [_texts appendBytes:&texts length:sizeof(texts)];
            }
        }
    }
  return self;
}

- (NSArray<AGApp *> *)appsMatchingQuery:(NSString *)query inCategory:(NSString *)categoryOrNil
{
  NSMutableArray<NSData *> *terms = [NSMutableArray array];
  for (NSString *word in AGFoldedWords(query))
    {
      [terms addObject:AGBytes(word)];
    }
  if ([terms count] == 0)
    {
      return (categoryOrNil == nil) ? [_catalog apps] : [_catalog appsInCategory:categoryOrNil];
    }

  /* All ranks of the catalog's own applications, then those of the others. */
  NSMutableArray<NSMutableArray<AGApp *> *> *ranked = [NSMutableArray array];
  for (int rank = 0; rank < 2 * AGRankCount; rank++)
    {
      [ranked addObject:[NSMutableArray array]];
    }
  /* The apps are in catalog order already, so each rank stays in it. */
  const char *bytes = [_bytes bytes];
  const AGIndexedTexts *texts = [_texts bytes];
  for (AGApp *app in [_catalog apps])
    {
      AGRank rank = AGRankOfTexts(bytes + texts->name, bytes + texts->others, terms);
      texts++;
      if (rank != AGRankNone
          && (categoryOrNil == nil || [AGCatalog app:app isInCategory:categoryOrNil]))
        {
          NSUInteger first = ([app listGroup] == 0) ? 0 : AGRankCount;
          [[ranked objectAtIndex:first + rank] addObject:app];
        }
    }

  NSMutableArray<AGApp *> *result = [NSMutableArray array];
  for (NSArray<AGApp *> *apps in ranked)
    {
      [result addObjectsFromArray:apps];
    }
  return result;
}

@end
