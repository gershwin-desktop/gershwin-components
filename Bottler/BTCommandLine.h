/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BTTask.h"

typedef NS_ENUM(int, BTExitStatus) {
    BTExitDone = 0,
    BTExitFailed = 1,
    BTExitCanceled = 2
};

/** Bottler used from a terminal: messages, questions and the exit status. */
@interface BTCommandLine : NSObject <BTTaskDelegate>
{
    NSString *_openPath;
    NSString *_catalogName;
    NSString *_applicationPath;
    NSString *_program;
    BOOL _isSilent;
    BOOL _startsProgram;
    BOOL _installsMissing;
    BOOL _keepsUnfinished;
    BOOL _wantsHelp;
    BOOL _endsPrograms;
    BOOL _isOpenedWithFile;
    BTTask *_task;
    int _shownPercent;
}

/** arguments without the name of the program; nil when they make no sense. */
- (id)initWithArguments:(NSArray *)arguments error:(NSError **)error;

@property (nonatomic, readonly) NSString *openPath;
@property (nonatomic, readonly) NSString *catalogName;
@property (nonatomic, readonly) NSString *program;
@property (nonatomic, readonly) BOOL isSilent;
@property (nonatomic, readonly) BOOL startsProgram;
@property (nonatomic, readonly) BOOL installsMissing;
@property (nonatomic, readonly) BOOL keepsUnfinished;
@property (nonatomic, readonly) BOOL wantsHelp;
/** NO for everything that is done in the terminal. */
@property (nonatomic, readonly) BOOL usesWindows;
/** The desktop started Bottler with a file, which AppKit hands over itself. */
@property (nonatomic, readonly) BOOL isOpenedWithFile;
/** What to install as the arguments say; nil for the list. */
@property (nonatomic, readonly) BTTask *task;

+ (NSString *)usage;

/** Does in the terminal what the arguments say; takes minutes. */
- (BTExitStatus)run;
/** From any thread. */
- (void)cancel;

@end
