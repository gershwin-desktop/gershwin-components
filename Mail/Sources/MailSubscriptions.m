/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "MailSubscriptions.h"
#import "MailSession.h"
#import "MailAccount.h"
#import "MailUtil.h"
#import "MailViews.h"
#import "AppearanceMetrics.h"

#define PANEL_W 420.0
#define PANEL_H 400.0
#define SIDE METRICS_CONTENT_SIDE_MARGIN
#define CHECK_W 34.0
/* the account line at the top; the check box and Done at the foot */
#define HEAD_H (METRICS_CONTENT_TOP_MARGIN + METRICS_TEXT_INPUT_FIELD_HEIGHT + METRICS_SPACE_8)
#define FOOT_H (METRICS_SPACE_8 + 18.0 + METRICS_BUTTON_VERT_INTERSPACE + METRICS_BUTTON_HEIGHT + \
    METRICS_CONTENT_BOTTOM_MARGIN)

/* laid out from the top */
@interface MailSubscriptionsView : NSView
@end

@implementation MailSubscriptionsView
- (BOOL) isFlipped
{
	return YES;
}
@end

@implementation MailSubscriptions

- (id) init
{
	if ((self = [super init]) == nil) {
		return nil;
	}
	panel = [[NSPanel alloc] initWithContentRect: NSMakeRect(0, 0, PANEL_W, PANEL_H)
	    styleMask: NSTitledWindowMask | NSClosableWindowMask | NSResizableWindowMask
	    backing: NSBackingStoreBuffered defer: YES];
	[panel setTitle: NSLocalizedString(@"Subscriptions", nil)];
	[panel setReleasedWhenClosed: NO];
	[panel setHidesOnDeactivate: NO];
	[panel setFloatingPanel: NO];
	[panel setDelegate: self];
	[panel setMinSize: [panel frameRectForContentRect: NSMakeRect(0, 0, 320, 240)].size];
	NSView *cv = [[[MailSubscriptionsView alloc] initWithFrame: NSMakeRect(0, 0, PANEL_W, PANEL_H)] autorelease];
	[panel setContentView: cv];

	NSTextField *label = [[[NSTextField alloc] initWithFrame: NSZeroRect] autorelease];
	[label setStringValue: NSLocalizedString(@"Account:", nil)];
	[label setFont: METRICS_FONT_SYSTEM_REGULAR_13];
	[label setEditable: NO];
	[label setSelectable: NO];
	[label setBezeled: NO];
	[label setBordered: NO];
	[label setDrawsBackground: NO];
	[label sizeToFit];
	[label setFrameOrigin: NSMakePoint(SIDE, METRICS_CONTENT_TOP_MARGIN + (METRICS_TEXT_INPUT_FIELD_HEIGHT - NSHeight([label frame])) / 2)];
	[cv addSubview: label];
	CGFloat px = NSMaxX([label frame]) + METRICS_SPACE_8;
	accountPopup = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(px, METRICS_CONTENT_TOP_MARGIN,
	    PANEL_W - SIDE - px, METRICS_TEXT_INPUT_FIELD_HEIGHT) pullsDown: NO];
	[accountPopup setTarget: self];
	[accountPopup setAction: @selector(accountChosen:)];
	[accountPopup setAutoresizingMask: NSViewWidthSizable];
	[cv addSubview: accountPopup];

	NSScrollView *sv = [[[NSScrollView alloc] initWithFrame: NSMakeRect(SIDE, HEAD_H, PANEL_W - 2 * SIDE,
	    PANEL_H - HEAD_H - FOOT_H)] autorelease];
	[sv setHasVerticalScroller: YES];
	[sv setBorderType: NSBezelBorder];
	[sv setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
	table = [[NSTableView alloc] initWithFrame: [[sv contentView] bounds]];
	NSTableColumn *on = [[[NSTableColumn alloc] initWithIdentifier: @"on"] autorelease];
	[[on headerCell] setStringValue: @""];
	[on setWidth: CHECK_W];
	[on setMinWidth: CHECK_W];
	[on setMaxWidth: CHECK_W];
	NSButtonCell *check = [[[NSButtonCell alloc] init] autorelease];
	[check setButtonType: NSSwitchButton];
	[check setTitle: @""];
	[on setDataCell: check];
	NSTableColumn *name = [[[NSTableColumn alloc] initWithIdentifier: @"name"] autorelease];
	[[name headerCell] setStringValue: NSLocalizedString(@"Mailbox", nil)];
	[name setEditable: NO];
	[name setWidth: NSWidth([sv frame]) - CHECK_W - 24];
	[[name dataCell] setFont: METRICS_FONT_SYSTEM_REGULAR_13];
	[[name dataCell] setLineBreakMode: NSLineBreakByTruncatingTail];
	[table addTableColumn: on];
	[table addTableColumn: name];
	[table setUsesAlternatingRowBackgroundColors: YES];
	[table setRowHeight: 20];
	[table setDataSource: (id)self];
	[table setDelegate: (id)self];
	[sv setDocumentView: table];
	[table sizeLastColumnToFit];
	[cv addSubview: sv];

	CGFloat by = PANEL_H - METRICS_CONTENT_BOTTOM_MARGIN - METRICS_BUTTON_HEIGHT;
	onlySubscribed = [[NSButton alloc] initWithFrame: NSMakeRect(SIDE, by - METRICS_BUTTON_VERT_INTERSPACE - 18,
	    PANEL_W - 2 * SIDE, 18)];
	[onlySubscribed setButtonType: NSSwitchButton];
	[onlySubscribed setTitle: NSLocalizedString(@"Show only subscribed mailboxes", nil)];
	[onlySubscribed setFont: METRICS_FONT_SYSTEM_REGULAR_13];
	[onlySubscribed setTarget: self];
	[onlySubscribed setAction: @selector(onlySubscribedChanged:)];
	[onlySubscribed setAutoresizingMask: NSViewWidthSizable | NSViewMinYMargin];
	[onlySubscribed setToolTip: NSLocalizedString(@"The Inbox and the mailboxes used for Sent, Drafts, Junk, Trash and Archive are always shown", nil)];
	[cv addSubview: onlySubscribed];
	NSButton *done = MailPushButton(NSLocalizedString(@"Done", nil), self, @selector(done:));
	[done setKeyEquivalent: @"\r"];
	MailPlaceButtons([NSArray arrayWithObject: done], PANEL_W - SIDE, by);
	[done setAutoresizingMask: NSViewMinXMargin | NSViewMinYMargin];
	[cv addSubview: done];

	[[NSNotificationCenter defaultCenter] addObserver: self selector: @selector(mailboxesChanged:)
	    name: MailMailboxesChanged object: nil];
	return self;
}

- (void) dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver: self];
	[panel setDelegate: nil];
	[table setDataSource: nil];
	[table setDelegate: nil];
	[panel release];
	[sessions release];
	[accountPopup release];
	[table release];
	[onlySubscribed release];
	[rows release];
	[super dealloc];
}

- (MailSession *) session
{
	NSInteger i = [accountPopup indexOfSelectedItem];
	return i >= 0 && (NSUInteger)i < [sessions count] ? [sessions objectAtIndex: i] : nil;
}

/* the chosen account's mailboxes as the server last listed them, by name; the Inbox is always there */
- (void) reload
{
	MailSession *s = [self session];
	NSMutableArray *r = [NSMutableArray array];
	NSEnumerator *e = [[s serverMailboxes] objectEnumerator];
	NSDictionary *d;
	while ((d = [e nextObject]) != nil) {
		if (![[d objectForKey: @"Name"] isEqualToString: @"INBOX"]) {
			[r addObject: d];
		}
	}
	[r sortUsingFunction: (NSInteger (*)(id, id, void *))MailCompareMailboxEntries context: NULL];
	ASSIGN(rows, r);
	[table reloadData];
	NSSet *subs = [s subscribedMailboxes];
	[onlySubscribed setState: MailShowsSubscribedOnly([[s account] identifier], subs) ? NSOnState : NSOffState];
	/* a server without subscriptions has nothing to choose from */
	[onlySubscribed setEnabled: s != nil && subs != nil];
	[table setEnabled: s != nil && subs != nil];
}

- (void) setSessions: (NSArray *)s
{
	ASSIGN(sessions, s);
	NSInteger keep = [accountPopup indexOfSelectedItem];
	[accountPopup removeAllItems];
	NSEnumerator *e = [sessions objectEnumerator];
	MailSession *ms;
	while ((ms = [e nextObject]) != nil) {
		NSString *title = [[ms account] email] ? [[ms account] email] : @"";
		/* two accounts of the same address are told apart by their place in the list */
		while ([accountPopup itemWithTitle: title] != nil) {
			title = [title stringByAppendingString: @" "];
		}
		[accountPopup addItemWithTitle: title];
	}
	if (keep >= 0 && keep < [accountPopup numberOfItems]) {
		[accountPopup selectItemAtIndex: keep];
	}
	[accountPopup setEnabled: [sessions count] > 1];
	if ([panel isVisible]) {
		[self reload];
	}
}

- (void) showAccount: (NSUInteger)index
{
	if (index < (NSUInteger)[accountPopup numberOfItems]) {
		[accountPopup selectItemAtIndex: index];
	}
	if (![panel isVisible] && ![panel setFrameUsingName: @"MailSubscriptions"]) {
		[panel center];
	}
	[panel setFrameAutosaveName: @"MailSubscriptions"];
	[self reload];
	[panel makeKeyAndOrderFront: nil];
	/* what the server has now, not what it had at the last listing */
	[[self session] refreshMailboxes];
}

- (void) accountChosen: (id)sender
{
	[self reload];
	[[self session] refreshMailboxes];
}

- (void) mailboxesChanged: (NSNotification *)n
{
	if ([panel isVisible] && [n object] == [self session]) {
		[self reload];
	}
}

- (void) onlySubscribedChanged: (id)sender
{
	MailSession *s = [self session];
	if (s == nil) {
		return;
	}
	MailSetShowsSubscribedOnly([[s account] identifier], [onlySubscribed state] == NSOnState);
	[s refreshMailboxes];
}

- (void) done: (id)sender
{
	[panel performClose: sender];
}

/* ---- the table ---- */

- (NSInteger) numberOfRowsInTableView: (NSTableView *)tv
{
	return [rows count];
}

- (id) tableView: (NSTableView *)tv objectValueForTableColumn: (NSTableColumn *)col row: (NSInteger)row
{
	NSDictionary *d = [rows objectAtIndex: row];
	NSString *name = [d objectForKey: @"Name"];
	if ([[col identifier] isEqualToString: @"on"]) {
		return [NSNumber numberWithBool: [[[self session] subscribedMailboxes] containsObject: name]];
	}
	return MailMailboxEntryTitle(d);
}

- (void) tableView: (NSTableView *)tv setObjectValue: (id)value forTableColumn: (NSTableColumn *)col row: (NSInteger)row
{
	if (![[col identifier] isEqualToString: @"on"] || row < 0 || (NSUInteger)row >= [rows count]) {
		return;
	}
	[[self session] setSubscribed: [value boolValue] toMailbox: [[rows objectAtIndex: row] objectForKey: @"Name"]];
	[tv reloadData];
}

/* a mailbox that cannot hold messages is only a folder of others: its name in grey */
- (void) tableView: (NSTableView *)tv willDisplayCell: (id)cell forTableColumn: (NSTableColumn *)col row: (NSInteger)row
{
	if ([[col identifier] isEqualToString: @"name"] && [cell respondsToSelector: @selector(setTextColor:)]) {
		BOOL selectable = [[[rows objectAtIndex: row] objectForKey: @"Selectable"] boolValue];
		[cell setTextColor: selectable ? [NSColor controlTextColor] : [NSColor grayColor]];
	}
}

@end
