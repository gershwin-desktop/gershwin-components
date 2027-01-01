/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "BTDownloadSize.h"
#import "BTInstallation.h"
#import "BTProgramNeighbors.h"

typedef NS_ENUM(NSInteger, BTAnswer) {
    /** The button on the right, also with Return. */
    BTAnswerDefault,
    /** Also with Escape. */
    BTAnswerCancel,
    BTAnswerOther
};

/**
 * What a window asks or says about one program: a bold sentence, a helpful
 * one and the buttons.  Knows nothing of windows, so the texts can be tested
 * without a display.
 */
@interface BTQuestion : NSObject
{
    NSString *_title;
    NSString *_text;
    NSString *_defaultButton;
    NSString *_cancelButton;
    NSString *_otherButton;
    NSArray *_choices;
}

@property (nonatomic, readonly) NSString *title;
@property (nonatomic, readonly) NSString *text;
@property (nonatomic, readonly) NSString *defaultButton;
/** nil when there is only one way to go on; Escape then means the default. */
@property (nonatomic, readonly) NSString *cancelButton;
@property (nonatomic, readonly) NSString *otherButton;
/** What a pop-up menu offers, the first one chosen; nil for none. */
@property (nonatomic, readonly) NSArray *choices;
/** The name of the button. */
- (NSString *)buttonForAnswer:(BTAnswer)answer;

/** Before the download of the size that all Windows programs share; all: with the program, or nil. */
+ (instancetype)preparationQuestionInstallingRuntime:(BOOL)installingRuntime;
+ (instancetype)supportQuestionWithSize:(long long)size withProgram:(BTDownloadSize *)all;
/** Before the download of an installer that was changed after the list. */
+ (instancetype)changedInstallerQuestionForName:(NSString *)name size:(long long)size date:(NSDate *)date;
/** The other button installs a file that is not the one of the list; the default one cancels. */
+ (instancetype)unexpectedFileQuestionForName:(NSString *)name;
/** Before the download of a program that did not work in our test; the same answers. */
/** The default installs it for this person, without the administrator. */
+ (instancetype)administratorQuestion;
+ (instancetype)failedProgramQuestionForName:(NSString *)name;
/** Whether the program needs the folder it lies in; the other button takes the file alone. */
+ (instancetype)folderQuestionForFile:(NSString *)fileName neighbors:(BTProgramNeighbors *)neighbors;
/** Whether to install these BTPartMatch objects; the other button skips them. */
+ (instancetype)questionForParts:(NSArray *)parts name:(NSString *)name;
/** Which of these BTProgramChoice objects to open. */
+ (instancetype)questionForPrograms:(NSArray *)programs name:(NSString *)name;
/** The default button opens the program; with lacksFiles the other one shows the log. */
+ (instancetype)readyMessageForName:(NSString *)name lacksFiles:(BOOL)lacksFiles;
/** The other button shows the log. */
+ (instancetype)failureMessageForName:(NSString *)name error:(NSError *)error;
/** For an application whose shared software could not be completed. */
+ (instancetype)openingFailureMessageForName:(NSString *)name error:(NSError *)error;

/** One title for each BTProgramChoice, all different. */
+ (NSArray *)titlesForPrograms:(NSArray *)programs;

@end
