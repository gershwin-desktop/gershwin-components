/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

// Private to the framework (not installed): the one way its own code looks
// up texts.  Every assistant links the framework and has a table of its own,
// so the framework's texts (Go Back, Setup Complete, the disk names, ...)
// live in the framework's bundle and are always read from there, never from
// the main bundle of whatever application happens to use it.

#import <Foundation/Foundation.h>

NSBundle *GSAssistantFrameworkBundle(void);

#define GSAFLocalizedString(key, comment) \
    NSLocalizedStringFromTableInBundle((key), nil, GSAssistantFrameworkBundle(), (comment))
