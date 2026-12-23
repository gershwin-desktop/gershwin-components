/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTTestedPrograms.h"

static BOOL isComplete(id entry)
{
    if (![entry isKindOfClass:[NSDictionary class]]) {
        return NO;
    }
    for (NSString *key in @[BTTestedProgramVersion, BTTestedWineVersion, BTTestedDate]) {
        if (![[entry objectForKey:key] isKindOfClass:[NSString class]]) {
            return NO;
        }
    }
    NSDictionary *environment = [entry objectForKey:BTTestedEnvironment];
    if (![environment isKindOfClass:[NSDictionary class]]) {
        return NO;
    }
    for (NSString *name in environment) {
        if (![[environment objectForKey:name] isKindOfClass:[NSString class]]) {
            return NO;
        }
    }
    return YES;
}

@implementation BTTestedPrograms

- (id)initWithPath:(NSString *)path error:(NSError **)error
{
    self = [super init];
    if (self == nil) {
        return nil;
    }
    _entries = [[NSDictionary alloc] initWithContentsOfFile:path];
    BOOL isUsable = _entries != nil;
    for (NSString *identifier in _entries) {
        isUsable = isUsable && isComplete([_entries objectForKey:identifier]);
    }
    if (!isUsable) {
        if (error != NULL) {
            NSString *text = [NSString stringWithFormat:
                NSLocalizedString(@"The file \"%@\" is missing or damaged.", @"Error with a file name"),
                [path lastPathComponent]];
            *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadCorruptFileError
                                     userInfo:@{ NSLocalizedDescriptionKey: text }];
        }
        [self release];
        return nil;
    }
    return self;
}

- (void)dealloc
{
    [_entries release];
    [super dealloc];
}

- (NSDictionary *)environmentForIdentifier:(NSString *)identifier
{
    return [[_entries objectForKey:identifier] objectForKey:BTTestedEnvironment];
}

@end
