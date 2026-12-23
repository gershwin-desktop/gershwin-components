/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTTaskController.h"

@implementation BTTaskController

@synthesize task = _task;
@synthesize delegate = _delegate;
@synthesize launchesWhenReady = _launchesWhenReady;
@synthesize installsMissing = _installsMissing;

- (id)initWithTask:(BTTask *)task
{
    self = [super init];
    if (self != nil) {
        _task = [task retain];
        [_task setDelegate:self];
    }
    return self;
}

- (void)dealloc
{
    [_task setDelegate:nil];
    [_task release];
    [super dealloc];
}

- (void)start
{
}

- (void)cancel
{
    [_task cancel];
}

- (void)showProgress
{
}

- (void)showLog
{
}

#pragma mark - What the task tells and asks

- (void)task:(BTTask *)task didBegin:(NSString *)status
{
    (void)task;
    (void)status;
}

- (void)task:(BTTask *)task didDownload:(long long)done of:(long long)total
{
    (void)task;
    (void)done;
    (void)total;
}

- (void)taskDidLearnName:(BTTask *)task
{
    (void)task;
}

- (BOOL)task:(BTTask *)task mayDownloadSupportOfSize:(long long)size
{
    (void)task;
    (void)size;
    return NO;
}

- (BTPartsAnswer)task:(BTTask *)task askForParts:(NSArray *)parts
{
    (void)task;
    (void)parts;
    return BTPartsCancel;
}

- (BTProgramChoice *)task:(BTTask *)task chooseProgram:(NSArray *)choices
{
    (void)task;
    (void)choices;
    return nil;
}

@end
