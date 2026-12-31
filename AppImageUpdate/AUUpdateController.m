/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AUUpdateController.h"
#import "AUAlert.h"
#import "AUError.h"
#import "AUHelper.h"
#import "AUUpdater.h"
#import "BWProgressEstimate.h"
#import "BWProgressPanel.h"

@implementation AUUpdateController
{
    AURequest *_request;
    BWLogWindowController *_log;
    BWProgressPanel *_panel;
    AUUpdater *_updater;
    BWProgressEstimate *_estimate;
    __unsafe_unretained id<AUUpdateControllerDelegate> _delegate;
}

@synthesize delegate = _delegate;
@synthesize request = _request;

- (instancetype)initWithRequest:(AURequest *)request
                     helperPath:(NSString *)helperPath
                  logController:(BWLogWindowController *)logController
{
    self = [super init];
    if (self) {
        _request = request;
        _log = logController;
        _updater = [[AUUpdater alloc] initWithRequest:request
                                               helper:[[AUHelper alloc] initWithPath:helperPath]];
    }
    return self;
}

/* The thread the worker runs in sends the progress here; the modes keep the
   row moving while another update shows an alert. */
- (void)onMain:(void (^)(void))block
{
    [self performSelectorOnMainThread:@selector(run:)
                           withObject:[block copy]
                        waitUntilDone:NO
                                modes:@[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode,
                                         NSEventTrackingRunLoopMode ]];
}

- (void)run:(void (^)(void))block
{
    block();
}

- (void)start
{
    _panel = [[BWProgressPanel alloc] initWithRowDelegate:self
                                             autosaveName:@"AppImageUpdateProgress"];
    [_panel setDelegate:self];
    BWProgressRow *row = [_panel row];
    [row setTitle:[NSString stringWithFormat:NSLocalizedString(@"Updating %@", @""),
                                             [_request displayName]]];
    [row setIcon:AUFileIcon([_request targetPath], 32)];
    [_panel orderFront:nil];

    __unsafe_unretained AUUpdateController *controller = self;
    [_updater setStatusChanged:^(NSString *status) {
        [controller onMain:^{
            [controller->_panel.row setStatus:status];
        }];
    }];
    [_updater setProgressChanged:^(double fraction, long long length) {
        [controller onMain:^{
            [controller showFraction:fraction length:length];
        }];
    }];
    [_updater setLog:^(NSString *line) {
        [controller onMain:^{
            [controller->_log appendLog:[line stringByAppendingString:@"\n"]];
        }];
    }];

    [_log appendLog:[NSString stringWithFormat:@"\n=== %@ ===\n", [_request path]]];
    [NSThread detachNewThreadSelector:@selector(work) toTarget:self withObject:nil];
}

- (void)work
{
    @autoreleasepool {
        AUOutcome outcome = [_updater update];
        /* Only the default mode: an alert never opens on top of another. */
        [self performSelectorOnMainThread:@selector(finish:)
                               withObject:@(outcome)
                            waitUntilDone:NO
                                    modes:@[ NSDefaultRunLoopMode ]];
    }
}

+ (NSString *)statusOfBytes:(long long)done
                    ofTotal:(long long)total
           secondsRemaining:(NSTimeInterval)seconds
{
    double unit = total >= 1000000000 ? 1e9 : (total >= 1000000 ? 1e6 : 1e3);
    NSString *name = unit == 1e9 ? @"GB" : (unit == 1e6 ? @"MB" : @"kB");
    NSString *format = unit == 1e9 ? @"%.1f %@ %@ %.1f %@" : @"%.0f %@ %@ %.0f %@";
    NSString *amount = [NSString stringWithFormat:format, done / unit, name,
                        NSLocalizedString(@"of", @"Between the amount done and the total"),
                        total / unit, name];
    NSString *time = [BWProgressEstimate descriptionOfSecondsRemaining:seconds];
    return time == nil ? amount : [NSString stringWithFormat:@"%@ - %@", amount, time];
}

- (void)showFraction:(double)fraction length:(long long)length
{
    BWProgressRow *row = [_panel row];
    if (_estimate == nil) {
        _estimate = [[BWProgressEstimate alloc] initWithTotal:(double)length
                                                    startTime:[NSDate timeIntervalSinceReferenceDate]];
        [row setMaxValue:(double)length];
    }
    double done = fraction * (double)length;
    [_estimate setDone:done atTime:[NSDate timeIntervalSinceReferenceDate]];
    [row setDoubleValue:done];
    [row setStatus:[AUUpdateController statusOfBytes:(long long)done
                                             ofTotal:length
                                    secondsRemaining:[_estimate secondsRemaining]]];
}

- (void)showProgress
{
    [_panel makeKeyAndOrderFront:nil];
}

- (void)progressRowDidRequestStop:(BWProgressRow *)row
{
    [row setStopEnabled:NO];
    [row setStatus:NSLocalizedString(@"Stopping...", @"")];
    [_updater cancel];
}

/* Closing only puts the window away; Window > Progress brings it back. */
- (BOOL)windowShouldClose:(id)sender
{
    [_panel orderOut:nil];
    return NO;
}

- (NSString *)resultName
{
    return [[_updater resultPath] lastPathComponent];
}

- (NSString *)keptInformation
{
    NSString *previous = [_updater previousPath];
    return previous != nil
        ? [NSString stringWithFormat:NSLocalizedString(@"The previous version was kept as “%@”.", @""),
                                     [previous lastPathComponent]]
        : @"";
}

- (void)finish:(NSNumber *)number
{
    [_panel setDelegate:nil];
    [_panel orderOut:nil];
    NSString *name = [_request displayName];
    AUOutcome outcome = [number integerValue];

    if (outcome == AUOutcomeFailed) {
        [self finishWithError:[_updater error]];
        return;
    }
    if (outcome == AUOutcomeUpToDate) {
        /* The newest version may be a file beside the one the user chose. */
        NSString *newest = [AURequest displayNameOfFile:[_updater resultPath]];
        AURunAlert([NSString stringWithFormat:NSLocalizedString(@"“%@” is up to date.", @""), newest],
                   NSLocalizedString(@"You already have the newest version.", @""),
                   [_updater resultPath], @[ NSLocalizedString(@"OK", @"") ]);
        [_delegate updateControllerDidFinish:self];
        return;
    }
    if (outcome == AUOutcomeUpdatedUnsigned || outcome == AUOutcomeUpdatedOtherKey) {
        NSString *why = outcome == AUOutcomeUpdatedUnsigned
            ? NSLocalizedString(@"Your current version is signed by its publisher, but the new one "
                                @"is not. It may not be from the same publisher.", @"")
            : NSLocalizedString(@"The new version is signed by someone else than your current one. "
                                @"It may not be from the same publisher.", @"");
        NSInteger choice =
            AURunAlert([NSString stringWithFormat:NSLocalizedString(
                           @"Keep the new version of “%@”?", @""), name],
                       why, [_updater resultPath],
                       @[ NSLocalizedString(@"Keep Current Version", @""),
                          NSLocalizedString(@"Use New Version", @"") ]);
        if (choice == NSAlertFirstButtonReturn) {
            if (![_updater revert]) {
                AURunAlert(NSLocalizedString(@"The previous version could not be restored.", @""),
                           [NSString stringWithFormat:NSLocalizedString(
                               @"It is still in the folder, as “%@”.", @""),
                               [[_updater previousPath] lastPathComponent]],
                           [_updater previousPath], @[ NSLocalizedString(@"OK", @"") ]);
            }
            [_delegate updateControllerDidFinish:self];
            return;
        }
    }

    NSString *result = [_updater resultPath];
    NSArray *buttons = [AURequest offersToOpenFile:result]
        ? @[ NSLocalizedString(@"Open", @""), NSLocalizedString(@"Show", @""),
             NSLocalizedString(@"OK", @"") ]
        : @[ NSLocalizedString(@"OK", @"") ];
    NSInteger choice =
        AURunAlert([NSString stringWithFormat:NSLocalizedString(@"“%@” has been updated.", @""), name],
                   [NSString stringWithFormat:@"%@\n%@",
                       [NSString stringWithFormat:NSLocalizedString(@"The new version is “%@”.", @""),
                           [self resultName]],
                       [self keptInformation]],
                   result, buttons);
    /* A lone OK is the first button too. */
    if ([buttons count] == 1) {
        [_delegate updateControllerDidFinish:self];
        return;
    }
    if (choice == NSAlertFirstButtonReturn) {
        if (![[NSWorkspace sharedWorkspace] openFile:result]) {
            AURunAlert([NSString stringWithFormat:NSLocalizedString(@"“%@” could not be opened.", @""),
                           [self resultName]],
                       NSLocalizedString(@"Open it from the folder instead.", @""), result,
                       @[ NSLocalizedString(@"OK", @"") ]);
        }
    } else if (choice == NSAlertSecondButtonReturn) {
        [[NSWorkspace sharedWorkspace] selectFile:result
                         inFileViewerRootedAtPath:[result stringByDeletingLastPathComponent]];
    }
    [_delegate updateControllerDidFinish:self];
}

- (void)finishWithError:(NSError *)error
{
    /* The user stopped it: nothing to say. */
    if ([error code] == AUErrorCanceled && [[error domain] isEqualToString:AUErrorDomain]) {
        [_delegate updateControllerDidFinish:self];
        return;
    }
    [_log appendLog:[NSString stringWithFormat:@"%@ %@\n", [error localizedDescription],
                                               [error localizedRecoverySuggestion]]];
    /* Only what a second try may change is offered again. */
    BOOL canRetry = [error code] == AUErrorNetwork || [error code] == AUErrorServer
        || [error code] == AUErrorDownload || [error code] == AUErrorNotWritable
        || [error code] == AUErrorNoSpace;
    NSMutableArray *buttons = [NSMutableArray array];
    [buttons addObject:NSLocalizedString(@"OK", @"")];
    if (canRetry) {
        [buttons addObject:NSLocalizedString(@"Try Again", @"")];
    }
    [buttons addObject:NSLocalizedString(@"Show Log", @"")];
    NSInteger choice = AURunAlert([error localizedDescription], [error localizedRecoverySuggestion],
                                  [_request targetPath], buttons);
    if (canRetry && choice == NSAlertSecondButtonReturn) {
        [_delegate updateController:self didAskToRetry:_request];
    } else if (choice == (canRetry ? NSAlertThirdButtonReturn : NSAlertSecondButtonReturn)) {
        [_delegate updateControllerDidAskForLog:self];
    }
    [_delegate updateControllerDidFinish:self];
}

@end
