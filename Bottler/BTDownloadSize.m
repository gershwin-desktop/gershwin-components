/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTDownloadSize.h"

@implementation BTDownloadSize

@synthesize program = _program;
@synthesize changeDate = _changeDate;

- (id)initWithProgram:(long long)program support:(long long)support parts:(long long)parts
{
    self = [super init];
    if (self != nil) {
        _program = program;
        _support = support;
        _parts = parts;
    }
    return self;
}

- (void)dealloc
{
    [_changeDate release];
    [super dealloc];
}

- (long long)total
{
    return _program < 0 || _support < 0 || _parts < 0 ? -1 : _program + _support + _parts;
}

/* A small download is still one. */
static long long megabytes(long long bytes)
{
    return MAX(1, (bytes + 500000) / 1000000);
}

- (NSString *)text
{
    NSMutableArray *items = [NSMutableArray array];
    if (_program != 0) {
        [items addObject:_program < 0 ? NSLocalizedString(@"program unknown", @"Item of a download whose size is not known")
            : [NSString stringWithFormat:NSLocalizedString(@"program %lld MB", @"Item of a download"), megabytes(_program)]];
    }
    if (_support != 0) {
        [items addObject:[NSString stringWithFormat:
            NSLocalizedString(@"Windows support %lld MB", @"Item of a download"), megabytes(_support)]];
    }
    if (_parts != 0) {
        [items addObject:_parts < 0 ? NSLocalizedString(@"required parts unknown", @"Item of a download whose size is not known")
            : [NSString stringWithFormat:NSLocalizedString(@"required parts %lld MB", @"Item of a download"), megabytes(_parts)]];
    }
    NSString *text = [self total] < 0 ? NSLocalizedString(@"Download: size unknown", @"What installing a program downloads")
        : [NSString stringWithFormat:
            NSLocalizedString(@"Download: at least %lld MB", @"What installing a program downloads"), megabytes([self total])];
    return [items count] < 2 ? text
        : [text stringByAppendingFormat:@" (%@)", [items componentsJoinedByString:@", "]];
}

@end
