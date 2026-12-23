/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTSizeLookup.h"

@implementation BTSizeLookup

@synthesize delegate = _delegate;

- (id)initWithFinder:(BTSizeFinder)finder
{
    self = [super init];
    if (self != nil) {
        _finder = [finder copy];
        _sizes = [[NSMutableDictionary alloc] init];
    }
    return self;
}

- (void)dealloc
{
    [_finder release];
    [_sizes release];
    [_wish release];
    [super dealloc];
}

/* Another version of the program has another list of versions. */
static NSString *keyFor(BTCatalogEntry *entry)
{
    return [NSString stringWithFormat:@"%@ %@", [entry identifier], [entry versionListSHA256]];
}

- (BTDownloadSize *)sizeForEntry:(BTCatalogEntry *)entry
{
    @synchronized (self) {
        return entry == nil ? nil : [[[_sizes objectForKey:keyFor(entry)] retain] autorelease];
    }
}

- (void)wishForEntry:(BTCatalogEntry *)entry
{
    @synchronized (self) {
        [_wish autorelease];
        _wish = [entry retain];
        if (_finder != nil && !_isWorking && _wish != nil && [self sizeForEntry:_wish] == nil) {
            _isWorking = YES;
            [NSThread detachNewThreadSelector:@selector(work) toTarget:self withObject:nil];
        }
    }
}

- (void)forgetSizes
{
    @synchronized (self) {
        /* What is being looked up may still count what is here by now. */
        [_sizes autorelease];
        _sizes = [[NSMutableDictionary alloc] init];
    }
}

- (void)work
{
    BOOL isDone = NO;
    while (!isDone) {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        BTCatalogEntry *entry = nil;
        NSMutableDictionary *sizes = nil;
        @synchronized (self) {
            entry = [[_wish retain] autorelease];
            sizes = [[_sizes retain] autorelease];
            if (entry == nil || [self sizeForEntry:entry] != nil) {
                _isWorking = NO;
                isDone = YES;
            }
        }
        if (!isDone) {
            BTDownloadSize *size = _finder(entry)
                ?: [[[BTDownloadSize alloc] initWithProgram:-1 support:0 parts:0] autorelease];
            @synchronized (self) {
                [sizes setObject:size forKey:keyFor(entry)];
            }
            [self performSelectorOnMainThread:@selector(tellDelegate) withObject:nil waitUntilDone:NO];
        }
        [pool release];
    }
}

- (void)tellDelegate
{
    [_delegate sizeLookupDidFindSize:self];
}

@end
