/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Small PDF files for the tests, made byte by byte so that each one has
 * exactly the structure a test is about.
 */

#import <Foundation/Foundation.h>

/* Three pages whose MediaBox widths say which they are (200, 210, 230;
   all 300 high), in a two-level page tree that hands down MediaBox,
   Resources and /Rotate 90 (page 2 says /Rotate 0 itself). Page 1 has a
   link to page 2. An outline points at page 3. A classic xref table. */
NSData *PVTestThreePages (void);

/* The same file with an incremental update that turns page 2 to 180. */
NSData *PVTestThreePagesUpdated (void);

/* The same file with every xref offset wrong by a few bytes. */
NSData *PVTestThreePagesDamaged (void);

/* Two pages (widths 400 and 410, 500 high) whose dictionaries are in an
   object stream, listed by a compressed cross-reference stream with a
   PNG predictor, as PDF 1.5 writers make them. */
NSData *PVTestObjectStreamPages (void);

/* One page and an /Encrypt dictionary in the trailer. */
NSData *PVTestEncrypted (void);

/* Writes data to a new file in the temporary directory; its path. */
NSString *PVTestWrite (NSData *data, NSString *name);
