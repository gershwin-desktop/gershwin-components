/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "MailActivityWindow.h"
#import "MailSession.h"
#import "MailAccount.h"
#import "MailUtil.h"

static NSString *
count_text(NSUInteger n)
{
	static NSNumberFormatter *f;
	if (f == nil) {
		f = [[NSNumberFormatter alloc] init];
		[f setNumberStyle: NSNumberFormatterDecimalStyle];
	}
	return [f stringFromNumber: [NSNumber numberWithUnsignedInteger: n]];
}

@implementation MailActivityWindow

- (id) init
{
	if ((self = [super init]) == nil) {
		return nil;
	}
	panel = [[BWProgressPanel alloc] initWithRowDelegate: nil autosaveName: @"MailActivity"];
	[panel setTitle: NSLocalizedString(@"Activity", nil)];
	[[NSNotificationCenter defaultCenter] addObserver: self selector: @selector(statusChanged:)
	    name: MailStatusChanged object: nil];
	return self;
}

- (void) dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver: self];
	[panel close];
	[panel release];
	[sessions release];
	[super dealloc];
}

/* a row per account, or one that says there are none */
- (void) buildRows
{
	NSSize size = [BWProgressRow preferredSize];
	NSMutableArray *rows = [NSMutableArray array];
	NSUInteger i;
	for (i = 0; i < MAX((NSUInteger)1, [sessions count]); i++) {
		BWProgressRow *row = [[[BWProgressRow alloc] initWithFrame:
		    NSMakeRect(0, 0, size.width, size.height)] autorelease];
		[row setIcon: [NSApp applicationIconImage]];
		[row setDelegate: self];
		[rows addObject: row];
	}
	if ([sessions count] == 0) {
		BWProgressRow *row = [rows objectAtIndex: 0];
		[row setProgressHidden: YES];
		[row setTitle: NSLocalizedString(@"No accounts", nil)];
	}
	[panel setRows: rows];
	[self refresh];
}

/* what each account is doing. While it works: what happens above the bar, the account and how far it got under
 * it. Otherwise the account above and its state under, the two lines in the middle of the row. */
- (void) refresh
{
	NSUInteger i;
	for (i = 0; i < [sessions count]; i++) {
		MailSession *s = [sessions objectAtIndex: i];
		BWProgressRow *row = [[panel rows] objectAtIndex: i];
		NSString *email = [[s account] email] ? [[s account] email] : @"";
		BOOL busy = [s isBusy];
		NSUInteger total = [s progressTotal];
		BOOL counted = busy && [s progressWhat] != nil && total > 0;
		[row setProgressHidden: !busy];
		/* once pressed, the work is ending: nothing more to stop */
		[row setStopEnabled: busy && ![s wasStopped]];
		if (counted) {
			[row setMaxValue: total];
			[row setDoubleValue: MIN([s progressDone], total)];
		} else {
			[row setIndeterminate: YES];
		}
		NSString *head, *line;
		NSColor *lineColor = nil;
		if (counted) {
			head = [s progressWhat];
			line = [NSString stringWithFormat: NSLocalizedString(@"%@ - %@ of %@ messages", nil), email,
			    count_text(MIN([s progressDone], total)), count_text(total)];
		} else if (busy) {
			head = [s status] ? [s status] : NSLocalizedString(@"Working...", nil);
			line = email;
		} else {
			head = email;
			if ([s lastError]) {
				line = [s lastError];
				lineColor = [NSColor colorWithCalibratedRed: 0.75 green: 0.10 blue: 0.10 alpha: 1];
			} else if ([s wasStopped]) {
				line = NSLocalizedString(@"Stopped", nil);
			} else if ([s lastFinished]) {
				line = [NSString stringWithFormat: NSLocalizedString(@"Up to date, last checked %@", nil), MailColumnDate([s lastFinished])];
			} else {
				line = NSLocalizedString(@"Waiting to check for mail", nil);
			}
		}
		[row setTitle: head];
		[row setStatus: line];
		[row setStatusColor: lineColor];
	}
}

- (void) progressRowDidRequestStop: (BWProgressRow *)row
{
	NSUInteger i = [[panel rows] indexOfObjectIdenticalTo: row];
	if (i < [sessions count]) {
		[[sessions objectAtIndex: i] stopWork];
	}
}

- (void) setSessions: (NSArray *)s
{
	ASSIGN(sessions, s);
	[self buildRows];
}

- (void) statusChanged: (NSNotification *)n
{
	if ([panel isVisible]) {
		[self refresh];
	}
}

- (void) show
{
	[self buildRows];
	[panel makeKeyAndOrderFront: nil];
}

@end
