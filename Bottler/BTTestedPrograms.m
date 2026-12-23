/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTTestedPrograms.h"

static BOOL hasTexts(id dictionary, NSArray *keys)
{
    if (![dictionary isKindOfClass:[NSDictionary class]]) {
        return NO;
    }
    for (NSString *key in keys) {
        if (![[dictionary objectForKey:key] isKindOfClass:[NSString class]]) {
            return NO;
        }
    }
    return YES;
}

static BOOL isComplete(id entry)
{
    if (!hasTexts(entry, @[BTTestedProgramVersion, BTTestedWineVersion, BTTestedDate])) {
        return NO;
    }
    if ([entry objectForKey:BTTestedWorks] != nil) {
        return [[entry objectForKey:BTTestedWorks] isEqual:@"YES"] && [entry objectForKey:BTTestedFails] == nil;
    }
    if (!hasTexts(entry, @[BTTestedReason])) {
        return NO;
    }
    NSDictionary *environment = [entry objectForKey:BTTestedEnvironment];
    if (environment != nil && !([environment isKindOfClass:[NSDictionary class]]
                                && hasTexts(environment, [environment allKeys]))) {
        return NO;
    }
    NSArray *hidden = [entry objectForKey:BTTestedHiddenLibraries];
    if (hidden != nil && ![hidden isKindOfClass:[NSArray class]]) {
        return NO;
    }
    for (id name in hidden) {
        if (![name isKindOfClass:[NSString class]]) {
            return NO;
        }
    }
    NSArray *parts = [entry objectForKey:BTTestedParts];
    if (parts != nil && ![parts isKindOfClass:[NSArray class]]) {
        return NO;
    }
    for (id part in parts) {
        if (!hasTexts(part, @[BTTestedPartEntry, BTTestedPartTitle, BTTestedPartMegabytes])) {
            return NO;
        }
    }
    if ([entry objectForKey:BTTestedFails] != nil) {
        return [[entry objectForKey:BTTestedFails] isEqual:@"YES"];
    }
    return [environment count] > 0 || [hidden count] > 0 || [parts count] > 0;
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

- (NSArray *)identifiersThatFail:(BOOL)fails
{
    NSMutableArray *identifiers = [NSMutableArray array];
    for (NSString *identifier in _entries) {
        if (([[_entries objectForKey:identifier] objectForKey:BTTestedFails] != nil) == fails) {
            [identifiers addObject:identifier];
        }
    }
    return identifiers;
}

- (NSArray *)failedIdentifiers
{
    return [self identifiersThatFail:YES];
}

- (NSArray *)workingIdentifiers
{
    return [self identifiersThatFail:NO];
}

- (NSDictionary *)environmentForIdentifier:(NSString *)identifier
{
    return [[_entries objectForKey:identifier] objectForKey:BTTestedEnvironment];
}

- (NSArray *)hiddenLibrariesForIdentifier:(NSString *)identifier
{
    return [[_entries objectForKey:identifier] objectForKey:BTTestedHiddenLibraries];
}

- (NSArray *)partsForIdentifier:(NSString *)identifier
{
    NSMutableArray *parts = [NSMutableArray array];
    for (NSDictionary *part in [[_entries objectForKey:identifier] objectForKey:BTTestedParts]) {
        NSString *title = [part objectForKey:BTTestedPartTitle];
        [parts addObject:[BTPartMatch matchWithTitle:[[NSBundle mainBundle] localizedStringForKey:title value:nil table:nil]
                                               entry:[part objectForKey:BTTestedPartEntry]
                                           megabytes:[[part objectForKey:BTTestedPartMegabytes] longLongValue]]];
    }
    return parts;
}

@end
