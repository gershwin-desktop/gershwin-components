/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AGApp.h"
#import "AGAuthor.h"
#import "AGLink.h"

NSString *const AGAppDidGetDetailsNotification = @"AGAppDidGetDetailsNotification";

// Both feed hosts live in one place: assets on the pages host, the per-app
// page on the site host, so a host change is a single edit.
static NSString * const AGDatabaseBaseString = @"https://appimage.github.io/database/";
static NSString * const AGSiteBaseString = @"https://appimage.github.io/";

static NSString *AGStringValue(id value)
{
  if ([value isKindOfClass:[NSString class]] && [(NSString *)value length] > 0)
    return value;
  return nil;
}

static NSString *AGFirstStringInArray(id value)
{
  if (![value isKindOfClass:[NSArray class]] || [(NSArray *)value count] == 0)
    return nil;
  id first = [(NSArray *)value objectAtIndex:0];
  return [first isKindOfClass:[NSString class]] ? first : nil;
}

// Asset paths are relative to the database directory, but a few items ship an
// absolute address; only those are taken as they are, never rewritten.
static NSURL *AGAssetURL(NSString *path)
{
  if ([path length] == 0)
    return nil;

  NSString *loweredPath = [path lowercaseString];
  if ([loweredPath hasPrefix:@"http://"] || [loweredPath hasPrefix:@"https://"])
    return [NSURL URLWithString:path];

  return [NSURL URLWithString:[AGDatabaseBaseString stringByAppendingString:path]];
}

// SVG artwork cannot be decoded here, so a card asks for the placeholder
// instead of an icon that would never appear (see FEED.md, "Assets").
static BOOL AGIsBitmapPath(NSString *path)
{
  NSString *extension = [[path pathExtension] lowercaseString];
  return [extension isEqualToString:@"png"]
    || [extension isEqualToString:@"jpg"]
    || [extension isEqualToString:@"jpeg"];
}

static NSURL *AGLinkURL(NSArray *links, NSString *wantedType)
{
  AGLink *link;
  for (link in links)
    {
      if ([[link type] isEqualToString:wantedType])
        return [link url];
    }
  return nil;
}

// The card shows one line: the first line, else the first sentence, and only
// then a hard cut, so ordinary descriptions stay readable instead of being
// truncated mid-clause at a fixed count.
/* Some publishers paste HTML into the feed's description ("<p>Client for
 * ChartCaddy online..."), which a card must not show verbatim. Paragraph
 * and line-break tags become newlines, every other tag disappears and the
 * common entities are decoded; the text is never parsed further than that.
 * Nil stays nil, so an item without a description keeps meaning that. */
static NSString *AGPlainText(NSString *text)
{
  if (text == nil || ([text rangeOfString:@"<"].location == NSNotFound
                      && [text rangeOfString:@"&"].location == NSNotFound))
    {
      return text;
    }

  NSMutableString *plain = [NSMutableString stringWithCapacity:[text length]];
  NSScanner *scanner = [NSScanner scannerWithString:text];
  [scanner setCharactersToBeSkipped:nil];
  while (![scanner isAtEnd])
    {
      NSString *chunk = nil;
      if ([scanner scanUpToString:@"<" intoString:&chunk])
        [plain appendString:chunk];
      if ([scanner isAtEnd])
        break;
      NSString *tag = nil;
      [scanner scanString:@"<" intoString:NULL];
      [scanner scanUpToString:@">" intoString:&tag];
      [scanner scanString:@">" intoString:NULL];
      NSString *name = [[[tag componentsSeparatedByCharactersInSet:
          [NSCharacterSet whitespaceAndNewlineCharacterSet]] firstObject] lowercaseString];
      if ([name isEqualToString:@"/p"] || [name isEqualToString:@"br"]
          || [name isEqualToString:@"br/"] || [name isEqualToString:@"/li"])
        [plain appendString:@"\n"];
    }

  /* &amp; goes last, so "&amp;lt;" stays the literal text "&lt;" */
  NSArray *entities = @[ @[ @"&lt;", @"<" ], @[ @"&gt;", @">" ], @[ @"&quot;", @"\"" ],
                         @[ @"&#39;", @"'" ], @[ @"&#039;", @"'" ], @[ @"&apos;", @"'" ],
                         @[ @"&nbsp;", @" " ], @[ @"&amp;", @"&" ] ];
  for (NSArray *entity in entities)
    {
      [plain replaceOccurrencesOfString:[entity objectAtIndex:0]
                             withString:[entity objectAtIndex:1]
                                options:0 range:NSMakeRange(0, [plain length])];
    }
  return [plain stringByTrimmingCharactersInSet:
      [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSString *AGSummaryFromDescription(NSString *descriptionText)
{
  if (descriptionText == nil)
    return nil;

  NSString *summary = descriptionText;
  NSRange newline = [summary rangeOfString:@"\n"];
  if (newline.location != NSNotFound)
    summary = [summary substringToIndex:newline.location];

  if ([summary length] > 90)
    {
      NSRange sentenceEnd = [summary rangeOfString:@". "];
      if (sentenceEnd.location != NSNotFound)
        summary = [summary substringToIndex:sentenceEnd.location + 1];
    }

  summary = [summary stringByTrimmingCharactersInSet:
               [NSCharacterSet whitespaceAndNewlineCharacterSet]];

  if ([summary length] > 90)
    summary = [[summary substringToIndex:89] stringByAppendingString:@"\u2026"];

  return summary;
}

@implementation AGApp

+ (NSString *)summaryOfDescription:(NSString *)descriptionText
{
  return AGSummaryFromDescription(descriptionText);
}

- (NSArray<NSString *> *)keywords
{
  return @[];
}

- (NSInteger)listGroup
{
  return 0;
}

- (NSString *)sourceMarkIconName
{
  return nil;
}

- (NSString *)sourceMark
{
  return nil;
}

- (NSArray<NSArray *> *)furtherInformation
{
  return @[];
}

- (NSString *)installingToolTip
{
  return _buildsFromSource ? NSLocalizedString(@"Building. Build's window can cancel it.", @"")
                           : NSLocalizedString(@"Downloading. Click to cancel.", @"");
}

- (NSString *)installationFailedTitle
{
  return _buildsFromSource ? NSLocalizedString(@"Build Failed", @"")
                           : NSLocalizedString(@"Download Failed", @"");
}

- (NSData *)pictureInIconData:(NSData *)data
{
  return data;
}

- (instancetype)initWithFeedItem:(NSDictionary *)item
{
  if (![item isKindOfClass:[NSDictionary class]])
    return nil;

  NSString *name = AGStringValue([item objectForKey:@"name"]);
  if (name == nil)
    return nil;

  self = [super init];
  if (self == nil)
    return nil;

  _name = [name copy];
  _displayName = [[name stringByReplacingOccurrencesOfString:@"_" withString:@" "] copy];
  _descriptionText = [AGPlainText(AGStringValue([item objectForKey:@"description"])) copy];
  _summary = [AGSummaryFromDescription(_descriptionText) copy];
  _license = [AGStringValue([item objectForKey:@"license"]) copy];
  _glibcRequired = [AGStringValue([item objectForKey:@"glibc_required"]) copy];

  NSMutableArray *categories = [NSMutableArray array];
  id categoryValue = [item objectForKey:@"categories"];
  if ([categoryValue isKindOfClass:[NSArray class]])
    {
      id entry;
      for (entry in categoryValue)
        {
          if ([entry isKindOfClass:[NSString class]] && [(NSString *)entry length] > 0)
            [categories addObject:entry];
        }
    }
  _categories = [categories copy];

  NSMutableArray *authors = [NSMutableArray array];
  id authorValue = [item objectForKey:@"authors"];
  if ([authorValue isKindOfClass:[NSArray class]])
    {
      id entry;
      for (entry in authorValue)
        {
          AGAuthor *author = [[AGAuthor alloc] initWithFeedAuthor:entry];
          if (author != nil)
            [authors addObject:author];
        }
    }
  _authors = [authors copy];

  NSMutableArray *links = [NSMutableArray array];
  id linkValue = [item objectForKey:@"links"];
  if ([linkValue isKindOfClass:[NSArray class]])
    {
      id entry;
      for (entry in linkValue)
        {
          if (![entry isKindOfClass:[NSDictionary class]])
            continue;
          id type = [entry objectForKey:@"type"];
          id URLString = [entry objectForKey:@"url"];
          if (![type isKindOfClass:[NSString class]] || ![URLString isKindOfClass:[NSString class]])
            continue;
          [links addObject:[[AGLink alloc] initWithType:type URLString:URLString]];
        }
    }
  _links = [links copy];

  NSString *iconPath = AGFirstStringInArray([item objectForKey:@"icons"]);
  if (AGIsBitmapPath(iconPath))
    _iconURL = AGAssetURL(iconPath);

  NSString *screenshotPath = AGFirstStringInArray([item objectForKey:@"screenshots"]);
  if (screenshotPath != nil)
    _screenshotURL = AGAssetURL(screenshotPath);

  // The GitHub link wins when it exists; a releases page is only consulted
  // for items that never linked GitHub at all.
  NSString *repo = nil;
  BOOL sawGitHubLink = NO;
  AGLink *link;
  for (link in _links)
    {
      if ([[link type] isEqualToString:@"GitHub"])
        {
          sawGitHubLink = YES;
          repo = [AGLink repoPathInURLString:[link URLString]];
          break;
        }
    }
  if (!sawGitHubLink)
    {
      for (link in _links)
        {
          NSString *type = [link type];
          if ([type isEqualToString:@"Download"] || [type isEqualToString:@"Install"])
            {
              repo = [AGLink releaseRepoPathInURLString:[link URLString]];
              if (repo != nil)
                break;
            }
        }
    }
  _githubRepo = [repo copy];
  if (_githubRepo != nil)
    _githubURL = [NSURL URLWithString:[@"https://github.com/" stringByAppendingString:_githubRepo]];

  _downloadPageURL = AGLinkURL(_links, @"Download");
  if (_downloadPageURL == nil)
    _downloadPageURL = AGLinkURL(_links, @"Install");

  _catalogPageURL = [NSURL URLWithString:[AGSiteBaseString stringByAppendingString:
                                            [_name stringByAppendingString:@"/"]]];

  id selfContainedValue = [item objectForKey:@"self_contained"];
  if ([selfContainedValue isKindOfClass:[NSNumber class]])
    {
      _selfContained = [(NSNumber *)selfContainedValue boolValue];
      _selfContainedPresent = YES;
    }

  return self;
}

/* An https address from Build's catalog. One written with characters a URL
   may not hold, such as spaces in a file name, is percent-encoded rather
   than dropped; one already encoded stays as it is. */
/* owner/repo of a github.com clone URL (https://github.com/owner/repo.git),
   else nil: Build's catalog names repositories by URL, the feed by path. */
static NSString *AGGitHubRepoFromGitURL(NSString *gitURL)
{
  NSString *prefix = @"https://github.com/";
  if ([gitURL length] <= [prefix length]
      || [gitURL rangeOfString:prefix options:NSAnchoredSearch | NSCaseInsensitiveSearch].location == NSNotFound)
    {
      return nil;
    }
  NSArray<NSString *> *parts = [[gitURL substringFromIndex:[prefix length]] componentsSeparatedByString:@"/"];
  if ([parts count] < 2)
    {
      return nil;
    }
  NSString *repo = [parts objectAtIndex:1];
  if ([repo hasSuffix:@".git"])
    {
      repo = [repo substringToIndex:[repo length] - 4];
    }
  return [AGLink repoPathInURLString:
             [NSString stringWithFormat:@"%@/%@", [parts objectAtIndex:0], repo]];
}

static NSURL *AGHTTPSURL(NSString *string)
{
  if (![[string lowercaseString] hasPrefix:@"https://"])
    return nil;
  NSURL *url = [NSURL URLWithString:string];
  if (url == nil)
    {
      NSString *encoded = [string stringByAddingPercentEncodingWithAllowedCharacters:
          [NSCharacterSet URLFragmentAllowedCharacterSet]];
      url = (encoded != nil) ? [NSURL URLWithString:encoded] : nil;
    }
  return url;
}

- (instancetype)initWithBuildCatalogEntry:(NSDictionary *)entry
{
  if (![entry isKindOfClass:[NSDictionary class]])
    return nil;
  NSString *entryName = AGStringValue([entry objectForKey:@"Name"]);
  NSString *gitURL = AGStringValue([entry objectForKey:@"GitURL"]);
  if (entryName == nil || gitURL == nil)
    return nil;

  self = [super init];
  if (self == nil)
    return nil;

  _buildsFromSource = YES;
  _installingApplication = @"Build";
  _installingArguments = @[ @"-catalogBuildName", entryName, @"-autoInstallLaunch",
                            @"-BuildSourcesOnly", @"NO" ];
  _buildCatalogName = [entryName copy];
  _name = [[@"build:" stringByAppendingString:entryName] copy];
  _displayName = [entryName copy];
  _descriptionText = [AGStringValue([entry objectForKey:@"Description"]) copy];
  _summary = [AGSummaryFromDescription(_descriptionText) copy];
  NSString *category = AGStringValue([entry objectForKey:@"Category"]);
  _categories = @[ category ?: @"Unknown" ];
  _sourceURL = AGHTTPSURL(gitURL);

  /* The repository is shown like a feed item's GitHub link, so the detail
     page gives its stars and license and the risk check reads its page. */
  AGLink *link = [[AGLink alloc] initWithType:@"GitHub" URLString:gitURL];
  _links = (link != nil) ? @[ link ] : @[];
  _githubRepo = [AGGitHubRepoFromGitURL(gitURL) copy];
  if (_githubRepo != nil)
    {
      _githubURL = [NSURL URLWithString:[@"https://github.com/" stringByAppendingString:_githubRepo]];
      NSString *owner = [[_githubRepo componentsSeparatedByString:@"/"] firstObject];
      AGAuthor *author = [[AGAuthor alloc] initWithName:owner
          url:[NSURL URLWithString:[@"https://github.com/" stringByAppendingString:owner]]];
      _authors = (author != nil) ? @[ author ] : @[];
    }
  else
    {
      _authors = @[];
    }

  /* Build's catalog points at the icon in the repository itself, a PNG or
     a TIFF, both of which the image cache decodes. */
  _iconURL = AGHTTPSURL(AGStringValue([entry objectForKey:@"IconURL"]));
  _screenshotURL = AGHTTPSURL(AGStringValue([entry objectForKey:@"ScreenshotURL"]));
  return self;
}

@end
