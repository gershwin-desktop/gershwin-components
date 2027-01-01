/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import "TorrentMetainfo.h"
#import "TorrentBencode.h"
#import "TorrentDetails.h"

@implementation TorrentMetainfo
{
  NSString *_name;
  NSString *_comment;
  NSArray<TorrentFile *> *_files;
  unsigned long long _totalSize;
}

@synthesize name = _name;
@synthesize comment = _comment;
@synthesize files = _files;
@synthesize totalSize = _totalSize;

/* Names are UTF-8 by the specification; older files use Latin-1. */
static NSString *Text(id value)
{
  if (![value isKindOfClass: [NSData class]])
    {
      return nil;
    }
  NSString *text = [[NSString alloc] initWithData: value encoding: NSUTF8StringEncoding];
  if (text == nil)
    {
      text = [[NSString alloc] initWithData: value encoding: NSISOLatin1StringEncoding];
    }
  return text;
}

static TorrentFile *File(NSInteger index, NSString *name, unsigned long long length)
{
  TorrentFile *file = [[TorrentFile alloc] init];
  file.index = index;
  file.name = name;
  file.length = length;
  file.wanted = YES;
  return file;
}

+ (instancetype)metainfoWithData: (NSData *)data
{
  NSDictionary *root = [TorrentBencode objectFromData: data];
  if (![root isKindOfClass: [NSDictionary class]])
    {
      return nil;
    }
  NSDictionary *info = root[@"info"];
  if (![info isKindOfClass: [NSDictionary class]])
    {
      return nil;
    }
  NSString *name = Text(info[@"name.utf-8"]) ?: Text(info[@"name"]);
  if (name.length == 0)
    {
      return nil;
    }

  NSMutableArray<TorrentFile *> *files = [NSMutableArray array];
  unsigned long long total = 0;
  NSArray *entries = info[@"files"];

  if ([entries isKindOfClass: [NSArray class]])
    {
      for (NSDictionary *entry in entries)
        {
          if (![entry isKindOfClass: [NSDictionary class]])
            {
              return nil;
            }
          NSArray *parts = entry[@"path.utf-8"] ?: entry[@"path"];
          NSNumber *length = entry[@"length"];
          if (![parts isKindOfClass: [NSArray class]] || parts.count == 0
              || ![length isKindOfClass: [NSNumber class]] || length.longLongValue < 0)
            {
              return nil;
            }
          NSMutableString *path = [NSMutableString stringWithString: name];
          for (id part in parts)
            {
              NSString *component = Text(part);
              if (component == nil)
                {
                  return nil;
                }
              [path appendFormat: @"/%@", component];
            }
          [files addObject: File((NSInteger)files.count, path, length.unsignedLongLongValue)];
          total += length.unsignedLongLongValue;
        }
    }
  else
    {
      NSNumber *length = info[@"length"];
      if (![length isKindOfClass: [NSNumber class]] || length.longLongValue < 0)
        {
          return nil;
        }
      [files addObject: File(0, name, length.unsignedLongLongValue)];
      total = length.unsignedLongLongValue;
    }
  if (files.count == 0)
    {
      return nil;
    }

  TorrentMetainfo *metainfo = [[self alloc] init];
  metainfo->_name = name;
  metainfo->_comment = Text(root[@"comment"]) ?: @"";
  metainfo->_files = files;
  metainfo->_totalSize = total;
  return metainfo;
}

@end
