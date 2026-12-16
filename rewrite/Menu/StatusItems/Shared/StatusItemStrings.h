/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Included before every file of a bundle with STRINGS = yes (Shared.make):
 * NSLocalizedString reads the bundle's own strings, the old extras' in
 * English, German and Japanese, also in the old extras' files compiled
 * unchanged.  Without it the strings would be MenuNext's, which has none
 * of them. */

#import <Foundation/Foundation.h>

NSString *StatusItemLocalizedString(NSString *key);

#undef NSLocalizedString
#define NSLocalizedString(key, comment) StatusItemLocalizedString(key)
