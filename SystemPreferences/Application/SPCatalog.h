/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The category a pane is listed under: its own, else guessed from the label. */
NSString *SPCategoryFor(NSString *label, NSString *declared);

/* Categories without duplicates, in display order. */
NSArray *SPOrderCategories(NSArray *categories);

/* The pane asked for on the command line, or nil. */
NSString *SPTargetFromArguments(NSArray *arguments);

BOOL SPTargetMatches(NSString *target, NSString *identifier, NSString *path);

BOOL SPLabelMatches(NSString *label, NSString *search);
