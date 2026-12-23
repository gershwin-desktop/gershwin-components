/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AGWindowsIcons.h"
#import "BTDownload.h"
#import "BTIconFile.h"
#import "BWCachedDownload.h"
#include <string.h>

static NSString *const AGIconListURLString =
    @"https://raw.githubusercontent.com/Devolutions/UniGetUI/main/WebBasedData/screenshot-database-v2.json";
static const NSTimeInterval AGIconListMaxAge = 24.0 * 3600.0;

/* A card shows an icon at 48 points, which a scaled display draws with more
   pixels. The one of the manifest is the program's own, so that a soft picture
   of it is better than none. */
static const uint32_t AGManifestIconSide = 48;
static const uint32_t AGListIconSide = 64;
/* A small file can hold a picture that fills the memory. */
static const uint32_t AGMaximumIconSide = 4096;

/* The packages of UniGetUI's list, or nil when this is something else. */
static NSDictionary *AGIconList(NSString *path)
{
  NSData *data = [NSData dataWithContentsOfFile:path];
  id list = (data != nil) ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
  id packages = [list isKindOfClass:[NSDictionary class]]
      ? [list objectForKey:@"icons_and_screenshots"] : nil;
  return [packages isKindOfClass:[NSDictionary class]] ? packages : nil;
}

/* What UniGetUI calls a program in short: "Notepad++.Notepad++" is
   "notepad++" and "Adobe.Acrobat.Reader" is "acrobat-reader". */
static NSString *AGShortName(NSString *identifier)
{
  NSRange dot = [identifier rangeOfString:@"."];
  if (dot.location == NSNotFound)
    {
      return nil;
    }
  NSCharacterSet *separators = [NSCharacterSet characterSetWithCharactersInString:@"_. /,"];
  return [[[[identifier substringFromIndex:NSMaxRange(dot)] lowercaseString]
             componentsSeparatedByCharactersInSet:separators] componentsJoinedByString:@"-"];
}

/* Wikimedia makes smaller pictures only in a few widths and answers any other
   one, of which the list has many, with an error. 250 is one of those few. */
static NSString *AGUsableAddress(NSString *address)
{
  if (![address hasPrefix:@"https://upload.wikimedia.org/"]
      || [address rangeOfString:@"/thumb/"].location == NSNotFound)
    {
      return address;
    }
  NSRange width = [address rangeOfString:@"/[0-9]+px-" options:NSRegularExpressionSearch];
  return (width.location == NSNotFound) ? address
      : [address stringByReplacingCharactersInRange:width withString:@"/250px-"];
}

/* Some pictures are the right ones of one program and were given to others. */
static BOOL AGIsRejected(NSDictionary *pictures, NSString *sha256, NSString *identifier)
{
  NSDictionary *rule = [pictures objectForKey:sha256];
  NSString *owner = [rule objectForKey:@"RightFor"];
  return rule != nil && !(owner != nil && [identifier hasPrefix:owner]);
}

static uint32_t AGBigEndian(const uint8_t *bytes)
{
  return ((uint32_t)bytes[0] << 24) | ((uint32_t)bytes[1] << 16) | ((uint32_t)bytes[2] << 8) | bytes[3];
}

@implementation AGWindowsIcon
{
  NSString *_identifier;
  NSString *_sha256;
  uint32_t _minimumSide;
  NSDictionary *_rejectedPictures;
}

- (instancetype)initWithURL:(NSURL *)url
                 identifier:(NSString *)identifier
                     sha256:(NSString *)sha256
                minimumSide:(uint32_t)minimumSide
           rejectedPictures:(NSDictionary *)rejectedPictures
{
  self = [super init];
  if (self != nil)
    {
      _URL = url;
      _identifier = [identifier copy];
      _sha256 = [sha256 copy];
      _minimumSide = minimumSide;
      _rejectedPictures = rejectedPictures;
    }
  return self;
}

- (NSData *)pictureInData:(NSData *)data
{
  NSString *sha256 = [BTDownload sha256OfData:data];
  if ((_sha256 != nil && ![_sha256 isEqualToString:sha256])
      || AGIsRejected(_rejectedPictures, sha256, _identifier))
    {
      return nil;
    }
  if ([data length] > 4 && memcmp([data bytes], "\0\0\1\0", 4) == 0)
    {
      data = [BTIconFile PNGDataOfIcon:0 inData:data];
    }
  const uint8_t *bytes = [data bytes];
  if ([data length] < 24 || memcmp(bytes, "\x89PNG\r\n\x1a\n", 8) != 0)
    {
      return nil;
    }
  uint32_t width = AGBigEndian(bytes + 16);
  uint32_t height = AGBigEndian(bytes + 20);
  return (MIN(width, height) >= _minimumSide && MAX(width, height) <= AGMaximumIconSide) ? data : nil;
}

@end

@implementation AGWindowsIcons
{
  NSString *_path;
  NSDictionary *_rejectedPictures;
  NSSet<NSString *> *_rejectedMatches;
  /* Addresses in UniGetUI's list by our identifier; replaced as a whole by
     the thread that reads the list. */
  NSDictionary<NSString *, NSURL *> *_listed;
}

- (instancetype)initWithPath:(NSString *)path rulesPath:(NSString *)rulesPath
{
  self = [super init];
  if (self != nil)
    {
      NSDictionary *rules = [NSDictionary dictionaryWithContentsOfFile:rulesPath];
      _path = [path copy];
      _rejectedPictures = [rules objectForKey:@"RejectedPictures"];
      _rejectedMatches = [NSSet setWithArray:[[rules objectForKey:@"RejectedMatches"] allKeys]];
    }
  return self;
}

/* Only for the compiler's chain of initializers. */
- (instancetype)init
{
  return [self initWithPath:nil rulesPath:nil];
}

- (BOOL)refresh
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSDate *date = [[fm attributesOfItemAtPath:_path error:NULL] fileModificationDate];
  if (date != nil && -[date timeIntervalSinceNow] < AGIconListMaxAge)
    {
      return NO;
    }
  NSString *problem = nil;
  BWDownloadResult result = [BWCachedDownload downloadURLString:AGIconListURLString
      toCachePath:_path
        validator:^BOOL(NSString *path) {
          return [AGIconList(path) count] > 0;
        }
     errorMessage:&problem];
  if (result == BWDownloadFailed)
    {
      NSLog(@"The list of icons for Windows programs could not be fetched: %@", problem);
    }
  if (result == BWDownloadUnchanged)
    {
      /* Or it would be asked for again at every start from now on. */
      [fm setAttributes:@{ NSFileModificationDate: [NSDate date] } ofItemAtPath:_path error:NULL];
    }
  return result == BWDownloadStored;
}

- (void)readForIdentifiers:(NSArray<NSString *> *)identifiers
{
  NSMutableDictionary<NSString *, NSURL *> *listed = [NSMutableDictionary dictionary];
  @autoreleasepool
    {
      NSMutableDictionary<NSString *, NSString *> *addresses = [NSMutableDictionary dictionary];
      NSDictionary *packages = AGIconList(_path);
      for (NSString *name in packages)
        {
          id package = [packages objectForKey:name];
          id address = [package isKindOfClass:[NSDictionary class]] ? [package objectForKey:@"icon"] : nil;
          if ([address isKindOfClass:[NSString class]] && [address hasPrefix:@"https://"])
            {
              [addresses setObject:AGUsableAddress(address) forKey:[name lowercaseString]];
            }
        }

      NSMutableDictionary<NSString *, NSString *> *shortNames = [NSMutableDictionary dictionary];
      NSCountedSet<NSString *> *uses = [NSCountedSet set];
      for (NSString *identifier in ([addresses count] > 0) ? identifiers : @[])
        {
          NSString *shortName = AGShortName(identifier);
          if (shortName != nil)
            {
              [shortNames setObject:shortName forKey:identifier];
              [uses addObject:shortName];
            }
        }
      for (NSString *identifier in shortNames)
        {
          NSString *whole = [identifier lowercaseString];
          NSString *shortName = [shortNames objectForKey:identifier];
          NSString *address = [addresses objectForKey:[@"winget." stringByAppendingString:whole]];
          if (address == nil)
            {
              address = [addresses objectForKey:whole];
            }
          if (address == nil && [uses countForObject:shortName] == 1)
            {
              address = [addresses objectForKey:shortName];
            }
          NSURL *url = (address != nil && ![_rejectedMatches containsObject:identifier])
              ? [NSURL URLWithString:address] : nil;
          if ([[url host] length] > 0)
            {
              [listed setObject:url forKey:identifier];
            }
        }
    }
  @synchronized (self)
    {
      _listed = listed;
    }
}

- (AGWindowsIcon *)iconForIdentifier:(NSString *)identifier
                   manifestURLString:(NSString *)urlString
                              sha256:(NSString *)sha256
{
  NSURL *url = (urlString != nil && sha256 != nil && !AGIsRejected(_rejectedPictures, sha256, identifier))
      ? [NSURL URLWithString:urlString] : nil;
  if (url != nil)
    {
      return [[AGWindowsIcon alloc] initWithURL:url identifier:identifier sha256:sha256
                                    minimumSide:AGManifestIconSide rejectedPictures:_rejectedPictures];
    }
  @synchronized (self)
    {
      url = [_listed objectForKey:identifier];
    }
  return (url == nil) ? nil
      : [[AGWindowsIcon alloc] initWithURL:url identifier:identifier sha256:nil
                               minimumSide:AGListIconSide rejectedPictures:_rejectedPictures];
}

@end
