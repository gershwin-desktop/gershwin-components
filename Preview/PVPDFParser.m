/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PVPDFParser.h"
#import "PVPDFObjects.h"
#include <stdlib.h>
#include <string.h>

/* Arrays and dictionaries nest at most this deep: a damaged or hostile
   file must not run the stack out. */
#define PVMaxDepth 256

BOOL
PVPDFIsWhiteSpace (unsigned char c)
{
  return c == 0 || c == '\t' || c == '\n' || c == '\f' || c == '\r'
    || c == ' ';
}

BOOL
PVPDFIsDelimiter (unsigned char c)
{
  return c == '(' || c == ')' || c == '<' || c == '>' || c == '['
    || c == ']' || c == '{' || c == '}' || c == '/' || c == '%';
}

static int
PVHexValue (unsigned char c)
{
  if (c >= '0' && c <= '9')
    {
      return c - '0';
    }
  if (c >= 'a' && c <= 'f')
    {
      return c - 'a' + 10;
    }
  if (c >= 'A' && c <= 'F')
    {
      return c - 'A' + 10;
    }
  return -1;
}

@implementation PVPDFParser
{
  NSData *_data;
  const unsigned char *_b;
  NSUInteger _n;
  NSUInteger _depth;
}

- (instancetype) initWithData: (NSData *)data
{
  if ((self = [super init]) != nil)
    {
      _data = data;
      _b = [data bytes];
      _n = [data length];
    }
  return self;
}

- (NSData *) data
{
  return _data;
}

- (void) skipWhiteSpace
{
  while (_position < _n)
    {
      unsigned char c = _b[_position];

      if (PVPDFIsWhiteSpace (c))
        {
          _position++;
        }
      else if (c == '%')
        {
          while (_position < _n && _b[_position] != '\r'
                 && _b[_position] != '\n')
            {
              _position++;
            }
        }
      else
        {
          break;
        }
    }
}

- (BOOL) atWordEnd: (NSUInteger)p
{
  return p >= _n || PVPDFIsWhiteSpace (_b[p]) || PVPDFIsDelimiter (_b[p]);
}

- (BOOL) readKeyword: (NSString *)word
{
  const char *w = [word UTF8String];
  size_t len = strlen (w);

  [self skipWhiteSpace];
  if (_position + len > _n || memcmp (_b + _position, w, len) != 0
      || ![self atWordEnd: _position + len])
    {
      return NO;
    }
  _position += len;
  return YES;
}

- (BOOL) readInteger: (unsigned long long *)value
{
  unsigned long long v = 0;
  NSUInteger start;

  [self skipWhiteSpace];
  start = _position;
  while (_position < _n && _b[_position] >= '0' && _b[_position] <= '9')
    {
      v = v * 10 + (_b[_position] - '0');
      _position++;
    }
  if (_position == start)
    {
      return NO;
    }
  *value = v;
  return YES;
}

- (id) parseNumber
{
  NSUInteger start = _position;
  BOOL real = NO, negative = NO, digits = NO;
  long long whole = 0;
  double fraction = 0, scale = 0.1;

  while (_position < _n && (_b[_position] == '+' || _b[_position] == '-'))
    {
      if (_b[_position] == '-')
        {
          negative = !negative;
        }
      _position++;
    }
  while (_position < _n && _b[_position] >= '0' && _b[_position] <= '9')
    {
      if (whole < 100000000000000000LL)
        {
          whole = whole * 10 + (_b[_position] - '0');
        }
      digits = YES;
      _position++;
    }
  if (_position < _n && _b[_position] == '.')
    {
      real = YES;
      _position++;
      while (_position < _n && _b[_position] >= '0' && _b[_position] <= '9')
        {
          fraction += (_b[_position] - '0') * scale;
          scale /= 10;
          digits = YES;
          _position++;
        }
    }
  if (!digits && _position == start)
    {
      return nil;
    }
  if (real)
    {
      double v = (double) whole + fraction;

      return [NSNumber numberWithDouble: negative ? -v : v];
    }
  if (!negative)
    {
      /* "12 0 R": a reference, when two integers and an R follow. */
      NSUInteger after = _position;
      unsigned long long gen;

      if ([self atWordEnd: after] && [self readInteger: &gen])
        {
          [self skipWhiteSpace];
          if (_position < _n && _b[_position] == 'R'
              && [self atWordEnd: _position + 1])
            {
              _position++;
              return [PVPDFRef refWithNumber: (NSUInteger) whole
                                  generation: (NSUInteger) gen];
            }
        }
      _position = after;
    }
  return [NSNumber numberWithLongLong: negative ? -whole : whole];
}

- (id) parseName
{
  NSMutableData *bytes = [NSMutableData data];

  _position++;			/* the slash */
  while (![self atWordEnd: _position])
    {
      unsigned char c = _b[_position];

      if (c == '#' && _position + 2 < _n
          && PVHexValue (_b[_position + 1]) >= 0
          && PVHexValue (_b[_position + 2]) >= 0)
        {
          c = (unsigned char) (PVHexValue (_b[_position + 1]) * 16
                               + PVHexValue (_b[_position + 2]));
          _position += 2;
        }
      [bytes appendBytes: &c length: 1];
      _position++;
    }
  return [PVPDFName nameWithString:
           [[NSString alloc] initWithData: bytes
                                 encoding: NSISOLatin1StringEncoding]];
}

- (id) parseLiteralString
{
  NSMutableData *bytes = [NSMutableData data];
  int nesting = 1;

  _position++;			/* the parenthesis */
  while (_position < _n)
    {
      unsigned char c = _b[_position++];

      if (c == '(')
        {
          nesting++;
        }
      else if (c == ')')
        {
          if (--nesting == 0)
            {
              return [PVPDFString stringWithData: bytes];
            }
        }
      else if (c == '\\' && _position < _n)
        {
          c = _b[_position++];
          switch (c)
            {
            case 'n': c = '\n'; break;
            case 'r': c = '\r'; break;
            case 't': c = '\t'; break;
            case 'b': c = '\b'; break;
            case 'f': c = '\f'; break;
            case '\r':
              /* A backslash at the end of a line joins the lines. */
              if (_position < _n && _b[_position] == '\n')
                {
                  _position++;
                }
              continue;
            case '\n':
              continue;
            default:
              if (c >= '0' && c <= '7')
                {
                  int v = c - '0', k;

                  for (k = 0; k < 2 && _position < _n
                         && _b[_position] >= '0' && _b[_position] <= '7'; k++)
                    {
                      v = v * 8 + (_b[_position++] - '0');
                    }
                  c = (unsigned char) v;
                }
              break;
            }
        }
      else if (c == '\r')
        {
          /* Any end of line in a string reads as a line feed. */
          if (_position < _n && _b[_position] == '\n')
            {
              _position++;
            }
          c = '\n';
        }
      [bytes appendBytes: &c length: 1];
    }
  return nil;
}

- (id) parseHexString
{
  NSMutableData *bytes = [NSMutableData data];
  int high = -1;

  _position++;			/* the angle bracket */
  while (_position < _n)
    {
      unsigned char c = _b[_position++];
      int v;

      if (c == '>')
        {
          if (high >= 0)
            {
              unsigned char last = (unsigned char) (high << 4);

              [bytes appendBytes: &last length: 1];
            }
          return [PVPDFString stringWithData: bytes];
        }
      v = PVHexValue (c);
      if (v < 0)
        {
          if (PVPDFIsWhiteSpace (c))
            {
              continue;
            }
          return nil;
        }
      if (high < 0)
        {
          high = v;
        }
      else
        {
          unsigned char byte = (unsigned char) (high * 16 + v);

          [bytes appendBytes: &byte length: 1];
          high = -1;
        }
    }
  return nil;
}

- (id) parseArray
{
  NSMutableArray *items = [NSMutableArray array];

  _position++;			/* the bracket */
  for (;;)
    {
      id item;

      [self skipWhiteSpace];
      if (_position >= _n)
        {
          return nil;
        }
      if (_b[_position] == ']')
        {
          _position++;
          return items;
        }
      item = [self parseObject];
      if (item == nil)
        {
          return nil;
        }
      [items addObject: item];
    }
}

/* The bytes of a stream whose dictionary has just been read, and
   "stream" after it. */
- (NSData *) streamDataFor: (NSDictionary *)dict
{
  NSUInteger start, end;
  id length;
  const char *endWord = "endstream";
  size_t endLen = strlen (endWord);

  if (_position < _n && _b[_position] == '\r')
    {
      _position++;
    }
  if (_position < _n && _b[_position] == '\n')
    {
      _position++;
    }
  start = _position;
  length = dict[@"Length"];
  if ([length isKindOfClass: [PVPDFRef class]])
    {
      length = [_resolver resolve: length];
    }
  if ([length isKindOfClass: [NSNumber class]] && [length longLongValue] >= 0
      && start + [length unsignedLongLongValue] <= _n)
    {
      end = start + [length unsignedLongLongValue];
      _position = end;
      if ([self readKeyword: @"endstream"])
        {
          return [_data subdataWithRange: NSMakeRange (start, end - start)];
        }
    }
  /* The length is wrong or missing: the stream ends at "endstream",
     less the end of line before it. */
  for (end = start; end + endLen <= _n; end++)
    {
      if (memcmp (_b + end, endWord, endLen) == 0)
        {
          break;
        }
    }
  if (end + endLen > _n)
    {
      return nil;
    }
  _position = end + endLen;
  if (end > start && _b[end - 1] == '\n')
    {
      end--;
    }
  if (end > start && _b[end - 1] == '\r')
    {
      end--;
    }
  return [_data subdataWithRange: NSMakeRange (start, end - start)];
}

- (id) parseDictionary
{
  NSMutableDictionary *dict = [NSMutableDictionary dictionary];
  NSUInteger after;

  _position += 2;		/* << */
  for (;;)
    {
      id key, value;

      [self skipWhiteSpace];
      if (_position + 1 < _n && _b[_position] == '>'
          && _b[_position + 1] == '>')
        {
          _position += 2;
          break;
        }
      if (_position >= _n || _b[_position] != '/')
        {
          return nil;
        }
      key = [self parseName];
      value = [self parseObject];
      if (value == nil)
        {
          return nil;
        }
      /* A null value is the same as the key not being there. */
      if (value != [PVPDFKeyword nullValue])
        {
          dict[[key string]] = value;
        }
    }
  after = _position;
  if ([self readKeyword: @"stream"])
    {
      NSData *bytes = [self streamDataFor: dict];

      if (bytes == nil)
        {
          return nil;
        }
      return [PVPDFStream streamWithDictionary: dict rawData: bytes];
    }
  _position = after;
  return dict;
}

- (id) parseObject
{
  unsigned char c;
  id result = nil;

  [self skipWhiteSpace];
  if (_position >= _n || _depth >= PVMaxDepth)
    {
      return nil;
    }
  _depth++;
  c = _b[_position];
  switch (c)
    {
    case '/':
      result = [self parseName];
      break;
    case '(':
      result = [self parseLiteralString];
      break;
    case '<':
      if (_position + 1 < _n && _b[_position + 1] == '<')
        {
          result = [self parseDictionary];
        }
      else
        {
          result = [self parseHexString];
        }
      break;
    case '[':
      result = [self parseArray];
      break;
    default:
      if ((c >= '0' && c <= '9') || c == '+' || c == '-' || c == '.')
        {
          result = [self parseNumber];
        }
      else if ([self readKeyword: @"true"])
        {
          result = [PVPDFKeyword trueValue];
        }
      else if ([self readKeyword: @"false"])
        {
          result = [PVPDFKeyword falseValue];
        }
      else if ([self readKeyword: @"null"])
        {
          result = [PVPDFKeyword nullValue];
        }
      break;
    }
  _depth--;
  return result;
}

- (id) parseIndirectObject: (NSUInteger *)number
                generation: (NSUInteger *)generation
{
  unsigned long long num, gen;
  id object;

  if (![self readInteger: &num] || ![self readInteger: &gen]
      || ![self readKeyword: @"obj"])
    {
      return nil;
    }
  if (number != NULL)
    {
      *number = (NSUInteger) num;
    }
  if (generation != NULL)
    {
      *generation = (NSUInteger) gen;
    }
  object = [self parseObject];
  /* "endobj" is often missing in damaged files; what was read stands. */
  (void) [self readKeyword: @"endobj"];
  return object != nil ? object : [PVPDFKeyword nullValue];
}

@end
