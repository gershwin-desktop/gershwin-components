/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTProgramFolder.h"
#import "BTTask.h"

@class BTStandInTask;

/** Runs on the thread of the task and returns the path or an error. */
typedef NSString *(^BTStandInScript)(BTStandInTask *task, NSError **error);

/** Tells and asks what a script says, and installs nothing. */
@interface BTStandInTask : BTTask
{
    BTStandInScript _script;
    NSArray *_standInMissingFiles;
    BOOL _hasFinishedInstaller;
    BOOL _hasEnded;
}

- (id)initWithName:(NSString *)name script:(BTStandInScript)script;
@property (nonatomic, copy) NSArray *standInMissingFiles;
@property (readonly) BOOL hasFinishedInstaller;
@property (readonly) BOOL hasEnded;

+ (NSError *)cancellation;
+ (BTPartMatch *)partWithTitle:(NSString *)title size:(long long)size;
+ (BTMissingFile *)missingFileNamed:(NSString *)name;

@end

/** What the task itself uses when it learns the name. */
@interface BTTask (Name)
- (void)setName:(NSString *)name;
@end
