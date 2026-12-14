/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* NextBSD installs every update into a new boot environment with this tool;
   it is there only on NextBSD. */
extern NSString *const BEBootenvUpdatePath;
/* Its settings: keep=N, how many versions it keeps after an update. */
extern NSString *const BEBootenvUpdateConfPath;

/* The numbers of versions the pane offers to keep. */
NSArray *BEKeptVersionChoices(void);

/* keep=N as bootenv-update reads it: the last keep line counts, 3 when there
   is none, and never fewer than 2.  contents may be nil (no file). */
NSInteger BEKeptVersionsFromConf(NSString *contents);

/* contents with its keep lines replaced by one keep=keep line, and every
   other line left as it was. */
NSString *BEConfWithKeptVersions(NSString *contents, NSInteger keep);
