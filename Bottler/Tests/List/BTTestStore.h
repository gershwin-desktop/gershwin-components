/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTCatalogStore.h"
#import "BTProgramDescriptions.h"
#import "BTTestEntry.h"

@interface BTCatalog (Tests)
- (id)initWithPrograms:(NSArray *)programs;
@end

/* A list and manifests without the Internet.  While the gate is locked, the
   refresh and the manifests wait. */
@interface BTTestStore : BTCatalogStore
{
    NSLock *_gate;
    NSMutableArray *_asked;
    NSArray *_programs;
    NSDate *_date;
    NSArray *_newPrograms;
    BOOL _fails;
    int _atOnce;
    int _mostAtOnce;
}
@property (readonly) NSLock *gate;
/* Identifiers whose manifest was asked for. */
@property (readonly) NSArray *asked;
/* What is stored; nil: there is no list yet. */
@property (copy) NSArray *programs;
/* What a refresh finds; nil: nothing new. */
@property (copy) NSArray *newerPrograms;
/* The Internet is not there. */
@property (assign) BOOL fails;
@property (readonly) int mostAtOnce;
@end

@interface BTProgramDescriptions (Tests)
- (BOOL)isAtRest;
@end

/* Runs the run loop until the condition holds; NO after 20 seconds. */
BOOL WaitUntil(BOOL (^condition)(void));
