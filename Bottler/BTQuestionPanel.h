/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "BTQuestion.h"

@class BTQuestionPanel;

@protocol BTQuestionPanelDelegate <NSObject>
/** A button was pressed; the panel stays until it is closed. */
- (void)questionPanel:(BTQuestionPanel *)panel didAnswer:(BTAnswer)answer;
@end

/**
 * Looks like an alert, but does not stop the rest of the application:
 * other tasks go on while the person thinks.
 */
@interface BTQuestionPanel : NSPanel
{
    BTQuestion *_question;
    id<BTQuestionPanelDelegate> _answerDelegate;
    NSPopUpButton *_choiceButton;
    NSMutableDictionary *_buttons;
}

/** The delegate is not retained. */
- (id)initWithQuestion:(BTQuestion *)question icon:(NSImage *)icon delegate:(id<BTQuestionPanelDelegate>)delegate;

@property (nonatomic, readonly) BTQuestion *question;
/** Which of the question's choices the pop-up menu shows. */
- (NSUInteger)chosenIndex;
- (NSPopUpButton *)menuButton;
/** nil when the question has no such answer. */
- (NSButton *)buttonForAnswer:(BTAnswer)answer;
/** In front of everything and ready for the keyboard. */
- (void)ask;

@end
