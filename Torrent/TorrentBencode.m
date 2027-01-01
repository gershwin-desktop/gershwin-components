/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-only OR GPL-3.0-only
 */

#import "TorrentBencode.h"

/* Deeper nesting than any real .torrent, so that a hostile file cannot run the
 * parser out of stack. */
static const int kMaxDepth = 64;

typedef struct
{
  const unsigned char *bytes;
  NSUInteger length;
  NSUInteger position;
} Reader;

static BOOL ReadInteger(Reader *reader, unsigned char terminator, long long *value)
{
  BOOL negative = NO;
  BOOL any = NO;
  unsigned long long magnitude = 0;

  if (reader->position < reader->length && reader->bytes[reader->position] == '-')
    {
      negative = YES;
      reader->position++;
    }
  while (reader->position < reader->length)
    {
      unsigned char c = reader->bytes[reader->position++];

      if (c == terminator)
        {
          *value = negative ? -(long long)magnitude : (long long)magnitude;
          return any;
        }
      if (c < '0' || c > '9' || magnitude > (unsigned long long)INT64_MAX / 10 - 1)
        {
          return NO;
        }
      magnitude = magnitude * 10 + (unsigned long long)(c - '0');
      any = YES;
    }
  return NO;
}

static id ReadValue(Reader *reader, int depth);

static NSData *ReadString(Reader *reader)
{
  long long size = 0;

  if (!ReadInteger(reader, ':', &size) || size < 0
      || (unsigned long long)size > reader->length - reader->position)
    {
      return nil;
    }
  NSData *data = [NSData dataWithBytes: reader->bytes + reader->position length: (NSUInteger)size];
  reader->position += (NSUInteger)size;
  return data;
}

static id ReadValue(Reader *reader, int depth)
{
  if (depth > kMaxDepth || reader->position >= reader->length)
    {
      return nil;
    }
  unsigned char c = reader->bytes[reader->position];

  if (c == 'i')
    {
      long long value = 0;

      reader->position++;
      return ReadInteger(reader, 'e', &value) ? @(value) : nil;
    }
  if (c >= '0' && c <= '9')
    {
      return ReadString(reader);
    }
  if (c != 'l' && c != 'd')
    {
      return nil;
    }

  reader->position++;
  NSMutableArray *list = c == 'l' ? [NSMutableArray array] : nil;
  NSMutableDictionary *dictionary = c == 'd' ? [NSMutableDictionary dictionary] : nil;

  while (reader->position < reader->length && reader->bytes[reader->position] != 'e')
    {
      if (dictionary != nil)
        {
          NSData *keyData = ReadString(reader);
          if (keyData == nil)
            {
              return nil;
            }
          NSString *key = [[NSString alloc] initWithData: keyData encoding: NSUTF8StringEncoding];
          id value = ReadValue(reader, depth + 1);
          if (value == nil)
            {
              return nil;
            }
          if (key != nil)
            {
              dictionary[key] = value;
            }
        }
      else
        {
          id value = ReadValue(reader, depth + 1);
          if (value == nil)
            {
              return nil;
            }
          [list addObject: value];
        }
    }
  if (reader->position >= reader->length)
    {
      return nil;
    }
  reader->position++;
  return c == 'l' ? (id)list : (id)dictionary;
}

@implementation TorrentBencode

+ (id)objectFromData: (NSData *)data
{
  Reader reader = { data.bytes, data.length, 0 };
  id value = ReadValue(&reader, 0);

  return reader.position == reader.length ? value : nil;
}

@end
