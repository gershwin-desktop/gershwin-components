/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/** What installing a program downloads, as far as that is known before. */
@interface BTDownloadSize : NSObject
{
    long long _program;
    long long _support;
    long long _parts;
    NSDate *_changeDate;
}

/**
 * Bytes, 0 for what is here already and a negative number for what no
 * server told.  support is the software all Windows programs share, parts
 * are the ones known to be required.
 */
- (id)initWithProgram:(long long)program support:(long long)support parts:(long long)parts;

@property (nonatomic, readonly) long long program;
/** When the installer was changed on its server, or nil. */
@property (nonatomic, retain) NSDate *changeDate;
/** The sum, or a negative number when one of them is not known. */
- (long long)total;
/**
 * One line for the person: the sum, and what it consists of when that is
 * more than the program.  Says "at least", because some parts show only in
 * the installed files.
 */
- (NSString *)text;

@end
