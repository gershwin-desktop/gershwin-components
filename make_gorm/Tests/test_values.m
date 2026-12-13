/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "../MGArchiverReader.h"
#import "../MGTypes.h"

/* The bytes of every value, in order; equal to the input when the
   parse is lossless. */
static NSData *
joined(NSArray *values)
{
  NSMutableData *d = [NSMutableData data];
  for (MGValue *v in values) [d appendData: v.rawData];
  return d;
}

static NSData *
bytes(const uint8_t *b, unsigned n)
{
  return [NSData dataWithBytes: b length: n];
}

/* The stream of an archive file: everything after its header. */
static NSData *
streamOfArchive(NSString *path)
{
  NSData *d = [NSData dataWithContentsOfFile: path];
  unsigned hl = (unsigned)strlen("GNUstep archive") + 36;
  if ([d length] <= hl) return nil;
  if (memcmp([d bytes], "GNUstep archive", 15) != 0) return nil;
  return [d subdataWithRange: NSMakeRange(hl, [d length] - hl)];
}

int
main()
{
  CREATE_AUTORELEASE_POOL(pool);

  START_SET("scalars, strings and references")
  {
    /* int 7, short -2, double 1.5, BOOL YES, nil id, reference to object 3 */
    const uint8_t s[] = {
      0x25, 0, 0, 0, 7,
      0x03, 0xff, 0xfe,
      0x0c, 0x3f, 0xf8, 0, 0, 0, 0, 0, 0,
      0x0d, 1,
      0x90,
      0xb0, 3,
    };
    NSError *e = nil;
    NSArray *v = [MGArchiverReader parseValuesFromRawData: bytes(s, sizeof(s))
                                                    error: &e];
    PASS(v != nil && [v count] == 6, "six values are read");
    PASS([(MGValue *)[v objectAtIndex: 0] intValue] == 7, "an int");
    PASS([(MGValue *)[v objectAtIndex: 1] intValue] == -2, "a negative short");
    PASS([[v objectAtIndex: 2] doubleValue] == 1.5, "a double");
    PASS([[v objectAtIndex: 3] boolValue], "a BOOL");
    PASS(([[v objectAtIndex: 4] tag] & GSC_XREF) && [[v objectAtIndex: 4] xref] == 0,
         "nil is a reference without a number");
    PASS([[v objectAtIndex: 5] xref] == 3, "a reference keeps its number");
    PASS([joined(v) isEqualToData: bytes(s, sizeof(s))], "the bytes are kept");
  }
  END_SET("scalars, strings and references")

  START_SET("objects, classes, arrays")
  {
    /* object 1 of class "Foo" (superclass "NSObject"), containing a C
       string "hi", a selector "a:", and an array of three unsigned chars */
    const uint8_t s[] = {
      0x30, 1,
      0x31, 1, 0, 3, 'F', 'o', 'o', 0, 0, 0, 2,
      0x31, 2, 0, 8, 'N', 'S', 'O', 'b', 'j', 'e', 'c', 't', 0, 0, 0, 0,
      0x00,
      0x34, 1, 0, 0, 0, 2, 'h', 'i',
      0x32, 2, 0, 2, 0, 3, 'a', ':', 'v', '@', ':',
      0x15, 0, 0, 0, 3, 0x02, 9, 8, 7,
    };
    NSError *e = nil;
    NSArray *v = [MGArchiverReader parseValuesFromRawData: bytes(s, sizeof(s))
                                                    error: &e];
    PASS(v != nil && [v count] == 5, "object, class, string, selector, array");
    PASS([[v objectAtIndex: 0] xref] == 1, "the object's number");
    PASS([[[v objectAtIndex: 1] stringValue] isEqualToString: @"Foo"]
         && [[v objectAtIndex: 1] uintValue] == 2,
         "the class with its version");
    PASS([[[v objectAtIndex: 2] stringValue] isEqualToString: @"hi"], "the C string");
    PASS([[[v objectAtIndex: 3] stringValue] isEqualToString: @"a:"], "the selector");
    MGValue *a = [v objectAtIndex: 4];
    PASS([a.children count] == 3 && [[a.children objectAtIndex: 2] uintValue] == 7,
         "the array's elements");
    PASS([joined(v) isEqualToData: bytes(s, sizeof(s))], "the bytes are kept");
  }
  END_SET("objects, classes, arrays")

  START_SET("damaged data")
  {
    const uint8_t cut[] = { 0x25, 0, 0 };
    const uint8_t unknown[] = { 0x1f };
    const uint8_t noEnd[] = { 0x31, 1, 0, 3, 'F', 'o', 'o', 0, 0, 0, 2 };
    NSError *e = nil;
    PASS([MGArchiverReader parseValuesFromRawData: bytes(cut, sizeof(cut))
                                            error: &e] == nil && e != nil,
         "a cut number is refused with an error");
    PASS([MGArchiverReader parseValuesFromRawData: bytes(unknown, sizeof(unknown))
                                            error: NULL] == nil,
         "an unknown tag is refused");
    PASS([MGArchiverReader parseValuesFromRawData: bytes(noEnd, sizeof(noEnd))
                                            error: NULL] == nil,
         "a class list without its end is refused");
  }
  END_SET("damaged data")

  START_SET("the archives the system ships")
  {
    NSMutableArray *files = [NSMutableArray array];
    NSDirectoryEnumerator *en = [[NSFileManager defaultManager]
      enumeratorAtPath: @"/System/Applications"];
    NSString *rel;
    while ((rel = [en nextObject]) != nil) {
      NSString *full = [@"/System/Applications" stringByAppendingPathComponent: rel];
      if ([[rel pathExtension] isEqualToString: @"gorm"]) {
        BOOL dir = NO;
        [[NSFileManager defaultManager] fileExistsAtPath: full isDirectory: &dir];
        [files addObject: dir
          ? [full stringByAppendingPathComponent: @"objects.gorm"] : full];
      }
    }
    unsigned read = 0, failed = 0;
    for (NSString *f in files) {
      NSData *stream = streamOfArchive(f);
      if (!stream) continue;
      NSError *e = nil;
      NSArray *v = [MGArchiverReader parseValuesFromRawData: stream error: &e];
      if (v && [joined(v) isEqualToData: stream]) {
        read++;
      } else {
        failed++;
        NSLog(@"not read: %@: %@", f, [e localizedDescription]);
      }
    }
    if (read + failed == 0) {
      PASS(YES, "no archives installed; skipped");
    } else {
      PASS(failed == 0, "every archive is read to its end, byte for byte (%u read, %u not)",
           read, failed);
    }
  }
  END_SET("the archives the system ships")

  DESTROY(pool);
  return 0;
}
