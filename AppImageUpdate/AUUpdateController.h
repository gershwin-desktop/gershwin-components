/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "AURequest.h"
#import "BWLogWindowController.h"
#import "BWProgressRow.h"

@class AUUpdateController;

@protocol AUUpdateControllerDelegate <NSObject>
/* The update is over and everything it had to say was answered. */
- (void)updateControllerDidFinish:(AUUpdateController *)controller;
/* The user asked to update the same file again. */
- (void)updateController:(AUUpdateController *)controller didAskToRetry:(AURequest *)request;
- (void)updateControllerDidAskForLog:(AUUpdateController *)controller;
@end

/* One update with its progress window and the alerts that end it. */
@interface AUUpdateController : NSObject <BWProgressRowDelegate, NSWindowDelegate>

- (instancetype)initWithRequest:(AURequest *)request
                     helperPath:(NSString *)helperPath
                  logController:(BWLogWindowController *)logController;

@property (nonatomic, assign) id<AUUpdateControllerDelegate> delegate;
@property (nonatomic, readonly) AURequest *request;

- (void)start;
- (void)showProgress;

/* "14 of 80 MB - About 5 seconds"; the time is left out while unknown
   (negative). */
+ (NSString *)statusOfBytes:(long long)done
                    ofTotal:(long long)total
           secondsRemaining:(NSTimeInterval)seconds;

@end
