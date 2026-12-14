/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "MailPreviousRecipients.h"
#import "MailStore.h"
#import "MailCompose.h"
#import "MailUtil.h"
#import "AppearanceMetrics.h"

#define PANEL_W 560.0
#define PANEL_H 400.0
#define SIDE METRICS_CONTENT_SIDE_MARGIN
#define SEARCH_W 200.0
/* the search line at the top, the buttons at the foot, the desktop's margins around them */
#define HEAD_H (METRICS_CONTENT_TOP_MARGIN + METRICS_TEXT_INPUT_FIELD_HEIGHT + METRICS_SPACE_8)
#define FOOT_H (METRICS_BUTTON_VERT_INTERSPACE + METRICS_BUTTON_HEIGHT + METRICS_CONTENT_BOTTOM_MARGIN)

/* laid out from the top */
@interface MailRecipientsView : NSView
@end

@implementation MailRecipientsView
- (BOOL) isFlipped
{
	return YES;
}
@end

static NSButton *
recipients_button(NSString *title, id target, SEL action)
{
	NSButton *b = [[[NSButton alloc] initWithFrame: NSZeroRect] autorelease];
	[b setTitle: title];
	[b setBezelStyle: NSRoundedBezelStyle];
	[b sizeToFit];
	CGFloat w = MAX(METRICS_BUTTON_MIN_WIDTH, NSWidth([b frame]) + 2 * METRICS_BUTTON_TITLE_MIN_MARGIN);
	[b setFrame: NSMakeRect(0, 0, w, METRICS_BUTTON_HEIGHT)];
	[b setTarget: target];
	[b setAction: action];
	return b;
}

static NSTableColumn *
recipients_column(NSString *ident, NSString *title, CGFloat width)
{
	NSTableColumn *c = [[[NSTableColumn alloc] initWithIdentifier: ident] autorelease];
	[[c headerCell] setStringValue: title];
	[c setWidth: width];
	[c setMinWidth: 60];
	[c setEditable: NO];
	[c setResizingMask: NSTableColumnAutoresizingMask | NSTableColumnUserResizingMask];
	[[c dataCell] setFont: METRICS_FONT_SYSTEM_REGULAR_13];
	[[c dataCell] setLineBreakMode: NSLineBreakByTruncatingTail];
	return c;
}

@implementation MailPreviousRecipients

- (id) init
{
	if ((self = [super init]) == nil) {
		return nil;
	}
	panel = [[NSPanel alloc] initWithContentRect: NSMakeRect(0, 0, PANEL_W, PANEL_H)
	    styleMask: NSTitledWindowMask | NSClosableWindowMask | NSResizableWindowMask
	    backing: NSBackingStoreBuffered defer: YES];
	[panel setTitle: NSLocalizedString(@"Previous Recipients", nil)];
	[panel setReleasedWhenClosed: NO];
	[panel setHidesOnDeactivate: NO];
	[panel setFloatingPanel: NO];
	[panel setDelegate: self];
	[panel setMinSize: [panel frameRectForContentRect: NSMakeRect(0, 0, 420, 240)].size];
	NSView *cv = [[[MailRecipientsView alloc] initWithFrame: NSMakeRect(0, 0, PANEL_W, PANEL_H)] autorelease];
	[panel setContentView: cv];

	count = [[NSTextField alloc] initWithFrame: NSMakeRect(SIDE, METRICS_CONTENT_TOP_MARGIN + 2,
	    PANEL_W - 2 * SIDE - SEARCH_W - METRICS_SPACE_8, 18)];
	[count setFont: METRICS_FONT_SYSTEM_REGULAR_13];
	[count setEditable: NO];
	[count setSelectable: NO];
	[count setBezeled: NO];
	[count setBordered: NO];
	[count setDrawsBackground: NO];
	[count setAutoresizingMask: NSViewWidthSizable];
	[cv addSubview: count];

	search = [[NSSearchField alloc] initWithFrame: NSMakeRect(PANEL_W - SIDE - SEARCH_W, METRICS_CONTENT_TOP_MARGIN,
	    SEARCH_W, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
	[search setDelegate: (id)self];
	[search setAutoresizingMask: NSViewMinXMargin];
	[cv addSubview: search];

	NSScrollView *sv = [[[NSScrollView alloc] initWithFrame: NSMakeRect(SIDE, HEAD_H, PANEL_W - 2 * SIDE,
	    PANEL_H - HEAD_H - FOOT_H)] autorelease];
	[sv setHasVerticalScroller: YES];
	[sv setBorderType: NSBezelBorder];
	[sv setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
	table = [[NSTableView alloc] initWithFrame: [[sv contentView] bounds]];
	[table addTableColumn: recipients_column(NSLocalizedString(@"Name", nil), NSLocalizedString(@"Name", nil), 170)];
	[table addTableColumn: recipients_column(NSLocalizedString(@"Address", nil), NSLocalizedString(@"Address", nil), 200)];
	[table addTableColumn: recipients_column(@"Date", NSLocalizedString(@"Last Used", nil), 110)];
	[table setColumnAutoresizingStyle: NSTableViewUniformColumnAutoresizingStyle];
	[table setUsesAlternatingRowBackgroundColors: YES];
	[table setAllowsMultipleSelection: YES];
	[table setAllowsEmptySelection: YES];
	[table setRowHeight: 18];
	[table setDataSource: (id)self];
	[table setDelegate: (id)self];
	[table setTarget: self];
	[table setDoubleAction: @selector(newMessage:)];
	[sv setDocumentView: table];
	[table sizeLastColumnToFit];
	[cv addSubview: sv];

	CGFloat y = PANEL_H - METRICS_CONTENT_BOTTOM_MARGIN - METRICS_BUTTON_HEIGHT;
	removeButton = [recipients_button(NSLocalizedString(@"Remove From List", nil), self, @selector(removeFromList:)) retain];
	[removeButton setFrameOrigin: NSMakePoint(SIDE, y)];
	[removeButton setAutoresizingMask: NSViewMinYMargin];
	[cv addSubview: removeButton];
	writeButton = [recipients_button(NSLocalizedString(@"New Message", nil), self, @selector(newMessage:)) retain];
	[writeButton setFrameOrigin: NSMakePoint(PANEL_W - SIDE - NSWidth([writeButton frame]), y)];
	[writeButton setAutoresizingMask: NSViewMinXMargin | NSViewMinYMargin];
	[cv addSubview: writeButton];
	/* To, Cc and Bcc, as the address panel of the time had them, left of New Message */
	NSMutableArray *adds = [NSMutableArray array];
	NSArray *fields = [NSArray arrayWithObjects: @"Bcc", @"Cc", @"To", nil];
	CGFloat x = NSMinX([writeButton frame]) - METRICS_BUTTON_HORIZ_INTERSPACE;
	NSUInteger k;
	for (k = 0; k < [fields count]; k++) {
		NSButton *b = recipients_button([[fields objectAtIndex: k] stringByAppendingString: @":"], self, @selector(addToMessage:));
		[b setFrame: NSMakeRect(x - 56, y, 56, METRICS_BUTTON_HEIGHT)];
		[b setTag: (NSInteger)([fields count] - 1 - k)];	/* 0 To, 1 Cc, 2 Bcc */
		[b setToolTip: [NSString stringWithFormat: NSLocalizedString(@"Add the chosen people to %@ of the message being written", nil),
		    [fields objectAtIndex: k]]];
		[b setAutoresizingMask: NSViewMinXMargin | NSViewMinYMargin];
		[cv addSubview: b];
		[adds insertObject: b atIndex: 0];
		x -= 56 + 6;
	}
	addButtons = [adds retain];
	return self;
}

- (void) dealloc
{
	[panel setDelegate: nil];
	[table setDataSource: nil];
	[table setDelegate: nil];
	[panel release];
	[sessions release];
	[all release];
	[shown release];
	[table release];
	[search release];
	[count release];
	[removeButton release];
	[writeButton release];
	[addButtons release];
	[super dealloc];
}

- (void) setSessions: (NSArray *)s
{
	ASSIGN(sessions, s);
	[self updateButtons];
}

/* the people whose name or address holds the search's text */
- (void) filter
{
	NSString *q = [[search stringValue] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
	if ([q length] == 0) {
		ASSIGN(shown, all);
	} else {
		NSMutableArray *r = [NSMutableArray array];
		NSEnumerator *e = [all objectEnumerator];
		NSDictionary *p;
		while ((p = [e nextObject]) != nil) {
			if ([[p objectForKey: @"Name"] rangeOfString: q options: NSCaseInsensitiveSearch].location != NSNotFound ||
			    [[p objectForKey: @"Address"] rangeOfString: q options: NSCaseInsensitiveSearch].location != NSNotFound) {
				[r addObject: p];
			}
		}
		ASSIGN(shown, r);
	}
	[table deselectAll: nil];
	[table reloadData];
	NSUInteger n = [shown count];
	[count setStringValue: [all count] == 0 ? NSLocalizedString(@"Nobody written to yet", nil) : n == 1 ? NSLocalizedString(@"1 person", nil)
	    : [NSString stringWithFormat: NSLocalizedString(@"%lu people", nil), (unsigned long)n]];
	[self updateButtons];
}

- (void) reload
{
	ASSIGN(all, [[MailStore sharedStore] previousRecipients]);
	[self filter];
}

- (void) updateButtons
{
	BOOL any = [[table selectedRowIndexes] count] > 0;
	[removeButton setEnabled: any];
	[writeButton setEnabled: any && [sessions count] > 0];
	BOOL writing = [MailCompose frontmost] != nil;
	NSEnumerator *e = [addButtons objectEnumerator];
	NSButton *b;
	while ((b = [e nextObject]) != nil) {
		[b setEnabled: any && writing];
	}
}

/* a message window may have opened or closed while the list was elsewhere */
- (void) windowDidBecomeKey: (NSNotification *)n
{
	[self updateButtons];
}

- (void) addToMessage: (NSButton *)sender
{
	MailCompose *c = [MailCompose frontmost];
	NSArray *people = [self selectedPeople];
	if (c == nil || [people count] == 0) {
		NSBeep();
		return;
	}
	NSMutableArray *list = [NSMutableArray array];
	NSEnumerator *e = [people objectEnumerator];
	NSDictionary *p;
	while ((p = [e nextObject]) != nil) {
		[list addObject: MailFormatAddress([p objectForKey: @"Name"], [p objectForKey: @"Address"])];
	}
	[c addAddresses: list toField: [sender tag]];
}

- (void) show
{
	if (![panel isVisible] && ![panel setFrameUsingName: @"MailPreviousRecipients"]) {
		[panel center];
	}
	[panel setFrameAutosaveName: @"MailPreviousRecipients"];
	[self reload];
	[panel makeKeyAndOrderFront: nil];
	[panel makeFirstResponder: search];
}

/* the chosen people, as "Name <addr>" */
- (NSArray *) selectedPeople
{
	NSMutableArray *r = [NSMutableArray array];
	NSIndexSet *rows = [table selectedRowIndexes];
	NSUInteger i;
	for (i = [rows firstIndex]; i != NSNotFound; i = [rows indexGreaterThanIndex: i]) {
		if (i < [shown count]) {
			[r addObject: [shown objectAtIndex: i]];
		}
	}
	return r;
}

- (void) removeFromList: (id)sender
{
	NSArray *people = [self selectedPeople];
	if ([people count] == 0) {
		return;
	}
	[[MailStore sharedStore] forgetRecipients: [people valueForKey: @"Address"]];
	[self reload];
}

- (void) newMessage: (id)sender
{
	NSArray *people = [self selectedPeople];
	if ([people count] == 0 || [sessions count] == 0) {
		return;
	}
	NSMutableArray *to = [NSMutableArray array];
	NSEnumerator *e = [people objectEnumerator];
	NSDictionary *p;
	while ((p = [e nextObject]) != nil) {
		[to addObject: MailFormatAddress([p objectForKey: @"Name"], [p objectForKey: @"Address"])];
	}
	[MailCompose newMessageWithSessions: sessions to: [to componentsJoinedByString: @", "]];
}

/* ---- the search ---- */

- (void) controlTextDidChange: (NSNotification *)n
{
	[self filter];
}

/* ---- the table ---- */

- (NSInteger) numberOfRowsInTableView: (NSTableView *)t
{
	return [shown count];
}

- (id) tableView: (NSTableView *)t objectValueForTableColumn: (NSTableColumn *)c row: (NSInteger)row
{
	if (row < 0 || (NSUInteger)row >= [shown count]) {
		return nil;
	}
	NSDictionary *p = [shown objectAtIndex: row];
	if ([[c identifier] isEqual: @"Date"]) {
		return MailListDate([p objectForKey: @"Date"]);
	}
	return [p objectForKey: [c identifier]];
}

- (void) tableViewSelectionDidChange: (NSNotification *)n
{
	[self updateButtons];
}

@end
