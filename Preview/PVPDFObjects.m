/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PVPDFObjects.h"
#include <string.h>
#include <zlib.h>

@implementation PVPDFName

+ (instancetype) nameWithString: (NSString *)string
{
  PVPDFName *n = [[self alloc] init];

  n->_string = [string copy];
  return n;
}

- (id) copyWithZone: (NSZone *)zone
{
  return self;
}

- (BOOL) isEqual: (id)other
{
  return [other isKindOfClass: [PVPDFName class]]
    && [_string isEqualToString: ((PVPDFName *) other)->_string];
}

- (NSUInteger) hash
{
  return [_string hash];
}

- (NSString *) description
{
  return [@"/" stringByAppendingString: _string];
}

@end

@implementation PVPDFString

+ (instancetype) stringWithData: (NSData *)data
{
  PVPDFString *s = [[self alloc] init];

  s->_data = [data copy];
  return s;
}

+ (instancetype) stringWithText: (NSString *)text
{
  NSData *latin = [text dataUsingEncoding: NSISOLatin1StringEncoding
                     allowLossyConversion: NO];
  NSMutableData *utf16;
  NSUInteger i, n;

  /* Latin-1 printable text reads the same in PDFDocEncoding; anything
     else goes as UTF-16BE with its byte order mark. */
  if (latin != nil)
    {
      const unsigned char *b = [latin bytes];
      BOOL plain = YES;

      for (i = 0; i < [latin length]; i++)
        {
          if (b[i] < 0x20 || (b[i] >= 0x7f && b[i] <= 0xa0))
            {
              plain = NO;
              break;
            }
        }
      if (plain)
        {
          return [self stringWithData: latin];
        }
    }
  n = [text length];
  utf16 = [NSMutableData dataWithCapacity: 2 + 2 * n];
  [utf16 appendBytes: "\xfe\xff" length: 2];
  for (i = 0; i < n; i++)
    {
      unichar c = [text characterAtIndex: i];
      unsigned char be[2] = { (unsigned char) (c >> 8),
                              (unsigned char) (c & 0xff) };

      [utf16 appendBytes: be length: 2];
    }
  return [self stringWithData: utf16];
}

- (id) copyWithZone: (NSZone *)zone
{
  return self;
}

- (BOOL) isEqual: (id)other
{
  return [other isKindOfClass: [PVPDFString class]]
    && [_data isEqualToData: ((PVPDFString *) other)->_data];
}

- (NSUInteger) hash
{
  return [_data hash];
}

- (NSString *) text
{
  /* PDFDocEncoding differs from Latin-1 in 0x18-0x1f and 0x80-0xa0. */
  static const unichar low[8] = {
    0x02d8, 0x02c7, 0x02c6, 0x02d9, 0x02dd, 0x02db, 0x02da, 0x02dc
  };
  static const unichar high[33] = {
    0x2022, 0x2020, 0x2021, 0x2026, 0x2014, 0x2013, 0x0192, 0x2044,
    0x2039, 0x203a, 0x2212, 0x2030, 0x201e, 0x201c, 0x201d, 0x2018,
    0x2019, 0x201a, 0x2122, 0xfb01, 0xfb02, 0x0141, 0x0152, 0x0160,
    0x0178, 0x017d, 0x0131, 0x0142, 0x0153, 0x0161, 0x017e, 0xfffd,
    0x20ac
  };
  const unsigned char *b = [_data bytes];
  NSUInteger n = [_data length], i;
  NSString *s;
  unichar *chars;

  if (n >= 2 && b[0] == 0xfe && b[1] == 0xff)
    {
      NSUInteger count = (n - 2) / 2;

      chars = malloc (sizeof (unichar) * (count + 1));
      for (i = 0; i < count; i++)
        {
          chars[i] = (unichar) ((b[2 + 2 * i] << 8) | b[3 + 2 * i]);
        }
      s = [NSString stringWithCharacters: chars length: count];
      free (chars);
      return s;
    }
  if (n >= 3 && b[0] == 0xef && b[1] == 0xbb && b[2] == 0xbf)
    {
      s = [[NSString alloc] initWithBytes: b + 3 length: n - 3
                                 encoding: NSUTF8StringEncoding];
      if (s != nil)
        {
          return s;
        }
    }
  chars = malloc (sizeof (unichar) * (n + 1));
  for (i = 0; i < n; i++)
    {
      unsigned char c = b[i];

      if (c >= 0x18 && c <= 0x1f)
        {
          chars[i] = low[c - 0x18];
        }
      else if (c >= 0x80 && c <= 0xa0)
        {
          chars[i] = high[c - 0x80];
        }
      else
        {
          chars[i] = c;
        }
    }
  s = [NSString stringWithCharacters: chars length: n];
  free (chars);
  return s;
}

- (NSString *) description
{
  return [NSString stringWithFormat: @"(%@)", [self text]];
}

@end

@implementation PVPDFRef

+ (instancetype) refWithNumber: (NSUInteger)number
                    generation: (NSUInteger)generation
{
  PVPDFRef *r = [[self alloc] init];

  r->_number = number;
  r->_generation = generation;
  return r;
}

- (id) copyWithZone: (NSZone *)zone
{
  return self;
}

- (BOOL) isEqual: (id)other
{
  return [other isKindOfClass: [PVPDFRef class]]
    && ((PVPDFRef *) other)->_number == _number
    && ((PVPDFRef *) other)->_generation == _generation;
}

- (NSUInteger) hash
{
  return _number * 31 + _generation;
}

- (NSString *) description
{
  return [NSString stringWithFormat: @"%lu %lu R", (unsigned long) _number,
                   (unsigned long) _generation];
}

@end

/* Undoes a PNG predictor (Predictor 10-15): each row starts with the
   filter type of that row. */
static NSData *
PVUnpredictPNG (NSData *data, NSUInteger columns, NSUInteger colors,
                NSUInteger bits)
{
  NSUInteger bpp = MAX ((NSUInteger) 1, (colors * bits + 7) / 8);
  NSUInteger rowLength = (columns * colors * bits + 7) / 8;
  NSUInteger rows, r, i;
  const unsigned char *in = [data bytes];
  NSMutableData *out;
  unsigned char *o, *prev;

  if (rowLength == 0)
    {
      return nil;
    }
  rows = [data length] / (rowLength + 1);
  out = [NSMutableData dataWithLength: rows * rowLength];
  o = [out mutableBytes];
  prev = calloc (rowLength, 1);
  for (r = 0; r < rows; r++)
    {
      const unsigned char *src = in + r * (rowLength + 1);
      unsigned char type = src[0];
      unsigned char *row = o + r * rowLength;

      src++;
      for (i = 0; i < rowLength; i++)
        {
          unsigned left = i >= bpp ? row[i - bpp] : 0;
          unsigned up = prev[i];
          unsigned upLeft = i >= bpp ? prev[i - bpp] : 0;
          unsigned v = src[i];

          switch (type)
            {
            case 1:
              v += left;
              break;
            case 2:
              v += up;
              break;
            case 3:
              v += (left + up) / 2;
              break;
            case 4:
              {
                int p = (int) left + (int) up - (int) upLeft;
                int pa = abs (p - (int) left);
                int pb = abs (p - (int) up);
                int pc = abs (p - (int) upLeft);

                if (pa <= pb && pa <= pc)
                  {
                    v += left;
                  }
                else if (pb <= pc)
                  {
                    v += up;
                  }
                else
                  {
                    v += upLeft;
                  }
              }
              break;
            default:
              break;
            }
          row[i] = (unsigned char) v;
        }
      memcpy (prev, row, rowLength);
    }
  free (prev);
  return out;
}

/* TIFF predictor 2, for 8-bit components only: what cross-reference
   streams would use if they used it at all. */
static NSData *
PVUnpredictTIFF (NSData *data, NSUInteger columns, NSUInteger colors,
                 NSUInteger bits)
{
  NSMutableData *out;
  NSUInteger rowLength = columns * colors, r, i, rows;
  unsigned char *o;

  if (bits != 8 || rowLength == 0)
    {
      return nil;
    }
  out = [data mutableCopy];
  o = [out mutableBytes];
  rows = [out length] / rowLength;
  for (r = 0; r < rows; r++)
    {
      unsigned char *row = o + r * rowLength;

      for (i = colors; i < rowLength; i++)
        {
          row[i] = (unsigned char) (row[i] + row[i - colors]);
        }
    }
  return out;
}

@implementation PVPDFStream

+ (instancetype) streamWithDictionary: (NSDictionary *)dictionary
                              rawData: (NSData *)data
{
  PVPDFStream *s = [[self alloc] init];

  s->_dictionary = [dictionary copy];
  s->_rawData = [data copy];
  return s;
}

- (NSData *) decodedData
{
  id filter = _dictionary[@"Filter"];
  id parms = _dictionary[@"DecodeParms"];
  NSData *data = _rawData;
  NSDictionary *p;

  if ([filter isKindOfClass: [NSArray class]])
    {
      if ([filter count] == 0)
        {
          return data;
        }
      if ([filter count] > 1)
        {
          return nil;
        }
      filter = [filter firstObject];
      if ([parms isKindOfClass: [NSArray class]])
        {
          parms = [parms firstObject];
        }
    }
  if (filter == nil)
    {
      return data;
    }
  if (![PVPDFNameValue (filter) isEqualToString: @"FlateDecode"]
      && ![PVPDFNameValue (filter) isEqualToString: @"Fl"])
    {
      return nil;
    }
  data = PVPDFInflate (data);
  if (data == nil)
    {
      return nil;
    }
  p = [parms isKindOfClass: [NSDictionary class]] ? parms : nil;
  if (p != nil)
    {
      NSInteger predictor = [p[@"Predictor"] integerValue];
      NSInteger columns = p[@"Columns"] != nil
        ? [p[@"Columns"] integerValue] : 1;
      NSInteger colors = p[@"Colors"] != nil ? [p[@"Colors"] integerValue] : 1;
      NSInteger bits = p[@"BitsPerComponent"] != nil
        ? [p[@"BitsPerComponent"] integerValue] : 8;

      if (columns <= 0 || colors <= 0 || bits <= 0)
        {
          return nil;
        }
      if (predictor >= 10)
        {
          data = PVUnpredictPNG (data, columns, colors, bits);
        }
      else if (predictor == 2)
        {
          data = PVUnpredictTIFF (data, columns, colors, bits);
        }
    }
  return data;
}

@end

@implementation PVPDFKeyword

static PVPDFKeyword *
PVMakeKeyword (NSString *word)
{
  PVPDFKeyword *k = [[PVPDFKeyword alloc] init];

  k->_word = [word copy];
  return k;
}

+ (PVPDFKeyword *) trueValue
{
  static PVPDFKeyword *k;

  if (k == nil)
    {
      k = PVMakeKeyword (@"true");
    }
  return k;
}

+ (PVPDFKeyword *) falseValue
{
  static PVPDFKeyword *k;

  if (k == nil)
    {
      k = PVMakeKeyword (@"false");
    }
  return k;
}

+ (PVPDFKeyword *) nullValue
{
  static PVPDFKeyword *k;

  if (k == nil)
    {
      k = PVMakeKeyword (@"null");
    }
  return k;
}

- (NSString *) description
{
  return _word;
}

@end

BOOL
PVPDFNumberIsReal (NSNumber *number)
{
  const char *type = [number objCType];

  return type != NULL && (type[0] == 'd' || type[0] == 'f');
}

NSString *
PVPDFNameValue (id object)
{
  return [object isKindOfClass: [PVPDFName class]]
    ? [(PVPDFName *) object string] : nil;
}

NSData *
PVPDFDeflate (NSData *data)
{
  uLongf size = compressBound ([data length]);
  NSMutableData *out = [NSMutableData dataWithLength: size];

  if (compress2 ([out mutableBytes], &size, [data bytes], [data length],
                 Z_DEFAULT_COMPRESSION) != Z_OK)
    {
      return nil;
    }
  [out setLength: size];
  return out;
}

NSData *
PVPDFInflate (NSData *data)
{
  NSMutableData *out = [NSMutableData dataWithCapacity: [data length] * 4];
  unsigned char buffer[16384];
  z_stream z;
  int status = Z_OK;

  memset (&z, 0, sizeof (z));
  if (inflateInit (&z) != Z_OK)
    {
      return nil;
    }
  z.next_in = (Bytef *) [data bytes];
  z.avail_in = (uInt) [data length];
  while (status == Z_OK)
    {
      z.next_out = buffer;
      z.avail_out = sizeof (buffer);
      status = inflate (&z, Z_NO_FLUSH);
      [out appendBytes: buffer length: sizeof (buffer) - z.avail_out];
      if (status == Z_BUF_ERROR && z.avail_in == 0)
        {
          break;
        }
    }
  inflateEnd (&z);
  /* A stream cut short or with a bad checksum still gives what it had;
     only nothing at all is a failure. */
  if (status != Z_STREAM_END && [out length] == 0)
    {
      return nil;
    }
  return out;
}
