/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PVTestPDFs.h"
#import "PVPDFObjects.h"

static void
add (NSMutableData *d, NSString *s)
{
  [d appendData: [s dataUsingEncoding: NSISOLatin1StringEncoding]];
}

static NSString *
stream (NSString *dict, NSString *content)
{
  return [NSString stringWithFormat: @"<< %@ /Length %lu >>\nstream\n%@\n"
                   @"endstream", dict, (unsigned long) [content length],
                   content];
}

/* objects[i] is object i + 1. offsetShift moves every xref entry. */
static NSData *
classic (NSArray *objects, NSString *trailerExtra, long offsetShift,
         NSUInteger *xrefAt)
{
  NSMutableData *d = [NSMutableData data];
  NSMutableArray *offsets = [NSMutableArray array];
  NSUInteger i, xref;

  add (d, @"%PDF-1.4\n");
  [d appendBytes: "%\xe2\xe3\xcf\xd3\n" length: 6];
  for (i = 0; i < [objects count]; i++)
    {
      [offsets addObject: @([d length])];
      add (d, [NSString stringWithFormat: @"%lu 0 obj\n%@\nendobj\n",
                        (unsigned long) i + 1, objects[i]]);
    }
  xref = [d length];
  add (d, [NSString stringWithFormat: @"xref\n0 %lu\n0000000000 65535 f\r\n",
                    (unsigned long) [objects count] + 1]);
  for (i = 0; i < [objects count]; i++)
    {
      add (d, [NSString stringWithFormat: @"%010ld 00000 n\r\n",
                        [offsets[i] longValue] + offsetShift]);
    }
  add (d, [NSString stringWithFormat: @"trailer\n<< /Size %lu %@ >>\n"
                    @"startxref\n%lu\n%%%%EOF\n",
                    (unsigned long) [objects count] + 1, trailerExtra,
                    (unsigned long) xref]);
  if (xrefAt != NULL)
    {
      *xrefAt = xref;
    }
  return d;
}

static NSArray *
threePageObjects (void)
{
  return @[
    (@"<< /Type /Catalog /Pages 2 0 R /Outlines 10 0 R "
     @"/PageLabels << /Nums [0 << /S /D >>] >> >>"),
    (@"<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 3 /MediaBox [0 0 200 300] "
     @"/Rotate 90 /Resources << /ProcSet [/PDF] >> >>"),
    @"<< /Type /Page /Parent 2 0 R /Contents 6 0 R /Annots [9 0 R] >>",
    (@"<< /Type /Pages /Parent 2 0 R /Kids [5 0 R 7 0 R] /Count 2 "
     @"/MediaBox [0 0 210 300] >>"),
    @"<< /Type /Page /Parent 4 0 R /Contents 8 0 R /Rotate 0 >>",
    stream (@"", @"0 0 1 rg 10 10 50 50 re f"),
    (@"<< /Type /Page /Parent 4 0 R /MediaBox [0 0 230 300] "
     @"/Contents 11 0 R >>"),
    stream (@"", @"1 0 0 rg 20 20 50 50 re f"),
    (@"<< /Type /Annot /Subtype /Link /Rect [0 0 50 50] /Border [0 0 0] "
     @"/Dest [5 0 R /Fit] /P 3 0 R >>"),
    @"<< /Type /Outlines /First 12 0 R /Last 12 0 R /Count 1 >>",
    stream (@"", @"0 1 0 rg 30 30 50 50 re f"),
    @"<< /Title (Third) /Parent 10 0 R /Dest [7 0 R /Fit] >>",
    @"<< /Title (Three pages) /Producer (test) >>"
  ];
}

static NSString *const threePageTrailer =
  @"/Root 1 0 R /Info 13 0 R "
  @"/ID [<00112233445566778899aabbccddeeff> "
  @"<00112233445566778899aabbccddeeff>]";

NSData *
PVTestThreePages (void)
{
  return classic (threePageObjects (), threePageTrailer, 0, NULL);
}

NSData *
PVTestThreePagesUpdated (void)
{
  NSUInteger xref, update, newXref;
  NSMutableData *d = [classic (threePageObjects (), threePageTrailer, 0,
                               &xref) mutableCopy];

  update = [d length];
  add (d, @"5 0 obj\n<< /Type /Page /Parent 4 0 R /Contents 8 0 R "
          @"/Rotate 180 >>\nendobj\n");
  newXref = [d length];
  add (d, [NSString stringWithFormat:
                      (@"xref\n0 1\n0000000000 65535 f\r\n5 1\n"
                       @"%010lu 00000 n\r\ntrailer\n<< /Size 14 %@ /Prev %lu >>\n"
                       @"startxref\n%lu\n%%%%EOF\n"),
                    (unsigned long) update, threePageTrailer,
                    (unsigned long) xref, (unsigned long) newXref]);
  return d;
}

NSData *
PVTestThreePagesDamaged (void)
{
  return classic (threePageObjects (), threePageTrailer, 3, NULL);
}

static void
putField (NSMutableData *row, unsigned long long v, int width)
{
  int i;

  for (i = width - 1; i >= 0; i--)
    {
      unsigned char b = (unsigned char) (v >> (8 * i));

      [row appendBytes: &b length: 1];
    }
}

NSData *
PVTestObjectStreamPages (void)
{
  NSMutableData *d = [NSMutableData data];
  NSArray *packed = @[
    @"<< /Type /Catalog /Pages 2 0 R >>",
    @"<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>",
    (@"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 500] "
     @"/Contents 5 0 R >>"),
    (@"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 410 500] "
     @"/Contents 6 0 R >>")
  ];
  NSMutableString *head = [NSMutableString string];
  NSMutableString *body = [NSMutableString string];
  NSUInteger offsets[9], i;
  NSMutableData *rows = [NSMutableData data], *predicted;
  NSData *compressed;
  const NSUInteger rowLength = 7;

  add (d, @"%PDF-1.5\n");
  [d appendBytes: "%\xe2\xe3\xcf\xd3\n" length: 6];
  offsets[5] = [d length];
  add (d, [NSString stringWithFormat: @"5 0 obj\n%@\nendobj\n",
                    stream (@"", @"0 0 1 rg 10 10 80 80 re f")]);
  offsets[6] = [d length];
  add (d, [NSString stringWithFormat: @"6 0 obj\n%@\nendobj\n",
                    stream (@"", @"1 0 0 rg 10 10 80 80 re f")]);

  for (i = 0; i < [packed count]; i++)
    {
      [head appendFormat: @"%lu %lu ", (unsigned long) i + 1,
            (unsigned long) [body length]];
      [body appendFormat: @"%@\n", packed[i]];
    }
  {
    NSString *content = [head stringByAppendingString: body];
    NSData *raw = [content dataUsingEncoding: NSISOLatin1StringEncoding];
    NSData *z = PVPDFDeflate (raw);

    offsets[7] = [d length];
    add (d, [NSString stringWithFormat:
                        (@"7 0 obj\n<< /Type /ObjStm /N %lu /First %lu "
                         @"/Filter /FlateDecode /Length %lu >>\nstream\n"),
                      (unsigned long) [packed count],
                      (unsigned long) [head length],
                      (unsigned long) [z length]]);
    [d appendData: z];
    add (d, @"\nendstream\nendobj\n");
  }

  offsets[8] = [d length];
  for (i = 0; i < 9; i++)
    {
      NSMutableData *row = [NSMutableData data];

      if (i == 0)
        {
          putField (row, 0, 1);
          putField (row, 0, 4);
          putField (row, 65535, 2);
        }
      else if (i <= 4)
        {
          putField (row, 2, 1);
          putField (row, 7, 4);
          putField (row, i - 1, 2);
        }
      else
        {
          putField (row, 1, 1);
          putField (row, offsets[i], 4);
          putField (row, 0, 2);
        }
      [rows appendData: row];
    }
  /* PNG "Up" predictor: each row is the difference from the one above,
     after a filter type byte. */
  predicted = [NSMutableData data];
  for (i = 0; i < 9; i++)
    {
      const unsigned char *cur = (const unsigned char *) [rows bytes]
        + i * rowLength;
      unsigned char type = 2, k;

      [predicted appendBytes: &type length: 1];
      for (k = 0; k < rowLength; k++)
        {
          unsigned char up = i > 0 ? (cur - rowLength)[k] : 0;
          unsigned char v = (unsigned char) (cur[k] - up);

          [predicted appendBytes: &v length: 1];
        }
    }
  compressed = PVPDFDeflate (predicted);
  add (d, [NSString stringWithFormat:
                      (@"8 0 obj\n<< /Type /XRef /Size 9 /W [1 4 2] "
                       @"/Root 1 0 R /Filter /FlateDecode "
                       @"/DecodeParms << /Columns 7 /Predictor 12 >> "
                       @"/Length %lu >>\nstream\n"),
                    (unsigned long) [compressed length]]);
  [d appendData: compressed];
  add (d, [NSString stringWithFormat: @"\nendstream\nendobj\nstartxref\n%lu\n"
                    @"%%%%EOF\n", (unsigned long) offsets[8]]);
  return d;
}

NSData *
PVTestEncrypted (void)
{
  NSArray *objects = @[
    @"<< /Type /Catalog /Pages 2 0 R >>",
    @"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
    @"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 100 100] >>",
    (@"<< /Filter /Standard /V 1 /R 2 "
     @"/O <0000000000000000000000000000000000000000000000000000000000000000> "
     @"/U <0000000000000000000000000000000000000000000000000000000000000000> "
     @"/P -4 >>")
  ];

  return classic (objects, @"/Root 1 0 R /Encrypt 4 0 R", 0, NULL);
}

NSData *
PVTestOutline (void)
{
  NSArray *objects = @[
    (@"<< /Type /Catalog /Pages 2 0 R /Outlines 6 0 R "
     @"/Names << /Dests 13 0 R >> /Dests 14 0 R >>"),
    (@"<< /Type /Pages /Kids [3 0 R 4 0 R 5 0 R] /Count 3 "
     @"/MediaBox [0 0 200 300] >>"),
    @"<< /Type /Page /Parent 2 0 R >>",
    @"<< /Type /Page /Parent 2 0 R >>",
    @"<< /Type /Page /Parent 2 0 R >>",
    @"<< /Type /Outlines /First 7 0 R /Last 11 0 R /Count 3 >>",
    (@"<< /Title (Chapter\n  one) /Parent 6 0 R /Dest [3 0 R /Fit] "
     @"/First 8 0 R /Last 9 0 R /Count -2 /Next 10 0 R >>"),
    @"<< /Title (Section) /Parent 7 0 R /Dest (sec) /Next 9 0 R >>",
    @"<< /Title (Old style) /Parent 7 0 R /A << /S /GoTo /D /old >> >>",
    (@"<< /Title <FEFF004B00E4> /Parent 6 0 R /Dest [1 /Fit] "
     @"/First 12 0 R /Last 12 0 R /Count 1 /Next 11 0 R >>"),
    (@"<< /Title (Web) /Parent 6 0 R "
     @"/A << /S /URI /URI (http://example.org/) >> /Next 7 0 R >>"),
    (@"<< /Title (Missing) /Parent 10 0 R /Dest [99 0 R /Fit] "
     @"/Next 12 0 R >>"),
    @"<< /Kids [15 0 R] >>",
    @"<< /old << /D [5 0 R /XYZ 0 0 0] >> >>",
    @"<< /Limits [(a) (z)] /Names [(sec) [4 0 R /Fit]] /Kids [13 0 R] >>"
  ];

  return classic (objects, @"/Root 1 0 R", 0, NULL);
}

NSData *
PVTestSharedResources (void)
{
  /* Repeated lines make the content worth compressing. */
  NSString *one = (@"BT /F1 12 Tf 72 700 Td (Hello) Tj ET\n"
                   @"BT /F1 12 Tf 72 680 Td (Hello) Tj ET\n"
                   @"BT /F1 12 Tf 72 660 Td (Hello) Tj ET\n"
                   @"BT /F1 12 Tf 72 640 Td (Hello) Tj ET /Fm1 Do\n");
  NSString *two = (@"BT /F2 12 Tf 72 700 Td (World) Tj ET\n"
                   @"BT /F2 12 Tf 72 680 Td (World) Tj ET\n"
                   @"BT /F2 12 Tf 72 660 Td (World) Tj ET\n"
                   @"BT /F2 12 Tf 72 640 Td (World) Tj ET /Im1 Do\n");
  NSArray *objects = @[
    @"<< /Type /Catalog /Pages 2 0 R >>",
    @"<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 /MediaBox [0 0 200 300] >>",
    @"<< /Type /Page /Parent 2 0 R /Resources 5 0 R /Contents 6 0 R >>",
    @"<< /Type /Page /Parent 2 0 R /Resources 5 0 R /Contents 7 0 R >>",
    (@"<< /ProcSet [/PDF /Text] /Font << /F1 8 0 R /F2 9 0 R /F3 10 0 R >> "
     @"/XObject << /Im1 11 0 R /Fm1 12 0 R >> >>"),
    stream (@"", one),
    stream (@"", two),
    @"<< /Type /Font /Subtype /Type1 /BaseFont /First >>",
    @"<< /Type /Font /Subtype /Type1 /BaseFont /Second >>",
    @"<< /Type /Font /Subtype /Type1 /BaseFont /Third >>",
    stream (@"/Type /XObject /Subtype /Image /Width 1 /Height 1 "
            @"/ColorSpace /DeviceGray /BitsPerComponent 8", @"x"),
    stream (@"/Type /XObject /Subtype /Form /BBox [0 0 10 10]",
            @"BT /F3 9 Tf (in the form) Tj ET")
  ];

  return classic (objects, @"/Root 1 0 R", 0, NULL);
}

NSString *
PVTestWrite (NSData *data, NSString *name)
{
  NSString *dir = [NSTemporaryDirectory ()
                    stringByAppendingPathComponent:
                      [NSString stringWithFormat: @"pvtests-%d",
                                [[NSProcessInfo processInfo]
                                  processIdentifier]]];
  NSString *path = [dir stringByAppendingPathComponent: name];

  [[NSFileManager defaultManager] createDirectoryAtPath: dir
                            withIntermediateDirectories: YES
                                             attributes: nil
                                                  error: NULL];
  [data writeToFile: path atomically: NO];
  return path;
}
