/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What went wrong, told in the standard alert. */

#import <AppKit/AppKit.h>

/* a message with an OK button; information may be nil */
void MailShowAlert(NSString *message, NSString *information);

/* posted when the user asks for new mail: an error that is still there is then worth telling again */
extern NSString *const MailUserChecksMail;

/* Tells the errors of the accounts' sessions as they come up. An account is checked every few minutes, so an error
 * is told once and not at every check, until the account has worked again or the user asks for new mail. */
@interface MailErrorAlerts : NSObject
{
	NSArray *sessions;
	NSMutableDictionary *told;	/* the error last told, by the account's address */
	BOOL scheduled;
}
- (void) setSessions: (NSArray *)s;
@end
