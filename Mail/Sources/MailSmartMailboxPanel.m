/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* MailSmartMailboxPanel: the smart mailbox editor (see MailSmartMailboxPanel.h). */
#import "MailSmartMailboxPanel.h"
#import "MailUtil.h"
#import "MailViews.h"
#import "AppearanceMetrics.h"

#define MAX_ROWS 10

@interface MailSmartMailboxEditor : NSObject
{
@public
	NSPanel *panel;
	NSTextField *nameLabel, *nameField, *intro, *note;
	NSButton *ok, *cancel;
	NSMutableArray *rows;	/* each an array: field pop-up, "contains", value field, -, + */
}
- (void) addRowAfter: (NSInteger)i field: (MailSmartField)f value: (NSString *)v;
- (void) layout;
@end

@implementation MailSmartMailboxEditor

static NSTextField *
plain_label(NSString *s, NSFont *font)
{
	NSTextField *l = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 10, 18)] autorelease];
	[l setStringValue: s];
	[l setEditable: NO];
	[l setSelectable: NO];
	[l setBezeled: NO];
	[l setDrawsBackground: NO];
	[l setFont: font];
	return l;
}

static NSString *const field_titles[] = {
	GSLocalizedStaticString(@"From", @""), GSLocalizedStaticString(@"To or Cc", @""), GSLocalizedStaticString(@"Subject", @""), GSLocalizedStaticString(@"Any text", @""),
	GSLocalizedStaticString(@"Message is unread", @""), GSLocalizedStaticString(@"Message is read", @""), GSLocalizedStaticString(@"Message is flagged", @""), GSLocalizedStaticString(@"Message has attachments", @""),
	GSLocalizedStaticString(@"Date received is before", @""), GSLocalizedStaticString(@"Date received is on or after", @""),
};

- (id) init
{
	if ((self = [super init]) == nil) {
		return nil;
	}
	rows = [[NSMutableArray alloc] init];
	panel = [[NSPanel alloc] initWithContentRect: NSMakeRect(0, 0, 600, 200) styleMask: NSTitledWindowMask
	    backing: NSBackingStoreBuffered defer: NO];
	[panel setHidesOnDeactivate: NO];
	NSView *cv = [panel contentView];
	nameLabel = [plain_label(NSLocalizedString(@"Smart Mailbox Name:", nil), METRICS_FONT_SYSTEM_REGULAR_13) retain];
	[nameLabel setAlignment: NSRightTextAlignment];
	[cv addSubview: nameLabel];
	nameField = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 10, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
	[nameField setFont: METRICS_FONT_SYSTEM_REGULAR_13];
	[cv addSubview: nameField];
	intro = [plain_label(NSLocalizedString(@"Contains messages that match all of the following conditions:", nil), METRICS_FONT_SYSTEM_REGULAR_13)
	    retain];
	[cv addSubview: intro];
	note = [plain_label(@"", METRICS_FONT_SYSTEM_REGULAR_11) retain];
	[note setTextColor: [NSColor colorWithCalibratedRed: 0.75 green: 0.1 blue: 0.1 alpha: 1]];
	[cv addSubview: note];
	ok = [MailPushButton(@"OK", self, @selector(ok:)) retain];
	[ok setKeyEquivalent: @"\r"];
	cancel = [MailPushButton(NSLocalizedString(@"Cancel", nil), self, @selector(cancel:)) retain];
	[cancel setKeyEquivalent: @"\e"];
	[cv addSubview: ok];
	[cv addSubview: cancel];
	return self;
}

- (void) dealloc
{
	[panel release]; [nameLabel release]; [nameField release]; [intro release]; [note release];
	[ok release]; [cancel release]; [rows release];
	[super dealloc];
}

- (NSInteger) indexOfRowWith: (id)control
{
	NSUInteger i;
	for (i = 0; i < [rows count]; i++) {
		if ([[rows objectAtIndex: i] indexOfObjectIdenticalTo: control] != NSNotFound) {
			return (NSInteger)i;
		}
	}
	return -1;
}

/* "contains" and the text for the fields that take one; the dates their own hint */
- (void) updateRow: (NSArray *)r
{
	MailSmartField f = (MailSmartField)[[r objectAtIndex: 0] indexOfSelectedItem];
	NSTextField *value = [r objectAtIndex: 2];
	[[r objectAtIndex: 1] setHidden: f > MailSmartText];
	[value setHidden: !MailSmartFieldTakesValue(f)];
	[[value cell] setPlaceholderString: f >= MailSmartBefore ? NSLocalizedString(@"YYYY-MM-DD", nil) : @""];
}

- (void) fieldChanged: (id)sender
{
	NSInteger i = [self indexOfRowWith: sender];
	if (i < 0) {
		return;
	}
	NSArray *r = [rows objectAtIndex: i];
	[self updateRow: r];
	[self layout];
	if (![[r objectAtIndex: 2] isHidden]) {
		[panel makeFirstResponder: [r objectAtIndex: 2]];
	}
}

- (void) addRowAfter: (NSInteger)i field: (MailSmartField)f value: (NSString *)v
{
	NSView *cv = [panel contentView];
	NSPopUpButton *pop = [[[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 200, METRICS_BUTTON_HEIGHT) pullsDown: NO]
	    autorelease];
	NSUInteger k;
	for (k = 0; k < sizeof(field_titles) / sizeof(field_titles[0]); k++) {
		[pop addItemWithTitle: NSLocalizedString(field_titles[k], nil)];
	}
	[pop selectItemAtIndex: f];
	[pop setTarget: self];
	[pop setAction: @selector(fieldChanged:)];
	NSTextField *contains = plain_label(@"contains", METRICS_FONT_SYSTEM_REGULAR_13);
	NSTextField *value = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 10, METRICS_TEXT_INPUT_FIELD_HEIGHT)]
	    autorelease];
	[value setFont: METRICS_FONT_SYSTEM_REGULAR_13];
	[value setStringValue: v ? v : @""];
	NSButton *minus = MailPushButton(@"-", self, @selector(removeRow:));
	NSButton *plus = MailPushButton(@"+", self, @selector(addRow:));
	NSArray *r = [NSArray arrayWithObjects: pop, contains, value, minus, plus, nil];
	NSEnumerator *e = [r objectEnumerator];
	NSView *view;
	while ((view = [e nextObject]) != nil) {
		[cv addSubview: view];
	}
	[rows insertObject: r atIndex: (NSUInteger)(i + 1)];
	[self updateRow: r];
}

- (void) addRow: (id)sender
{
	if ([rows count] >= MAX_ROWS) {
		return;
	}
	[self addRowAfter: [self indexOfRowWith: sender] field: MailSmartFrom value: nil];
	[self layout];
}

- (void) removeRow: (id)sender
{
	NSInteger i = [self indexOfRowWith: sender];
	if (i < 0 || [rows count] <= 1) {
		return;
	}
	[[rows objectAtIndex: i] makeObjectsPerformSelector: @selector(removeFromSuperview)];
	[rows removeObjectAtIndex: i];
	[self layout];
}

/* from the top: the name, the sentence, a row per condition, then the note and the buttons; the panel as high as
 * they need, its top left where it was */
- (void) layout
{
	const CGFloat W = 600, side = METRICS_CONTENT_SIDE_MARGIN, rowH = METRICS_TEXT_INPUT_FIELD_HEIGHT;
	const CGFloat step = rowH + METRICS_SPACE_8, popY = (rowH - METRICS_BUTTON_HEIGHT) / 2, small = 28;
	CGFloat H = METRICS_CONTENT_TOP_MARGIN + rowH + METRICS_SPACE_16 + 18 + METRICS_SPACE_8 + [rows count] * step +
	    METRICS_SPACE_8 + 18 + METRICS_SPACE_12 + METRICS_BUTTON_HEIGHT + METRICS_CONTENT_BOTTOM_MARGIN;
	NSRect old = [panel frame];
	NSRect nf = [panel frameRectForContentRect: NSMakeRect(0, 0, W, H)];
	nf.origin.x = old.origin.x;
	nf.origin.y = NSMaxY(old) - nf.size.height;
	[panel setFrame: nf display: NO];

	CGFloat y = H - METRICS_CONTENT_TOP_MARGIN - rowH;
	const CGFloat lw = 150;
	[nameLabel setFrame: NSMakeRect(side, y + 2, lw, 18)];
	[nameField setFrame: NSMakeRect(side + lw + METRICS_SPACE_8, y, W - 2 * side - lw - METRICS_SPACE_8, rowH)];
	y -= METRICS_SPACE_16 + 18;
	[intro setFrame: NSMakeRect(side, y, W - 2 * side, 18)];
	y -= METRICS_SPACE_8 + rowH;
	NSEnumerator *e = [rows objectEnumerator];
	NSArray *r;
	const CGFloat px = side, pw = 220, cx = px + pw + METRICS_SPACE_8, cw = 64;
	const CGFloat bx = W - side - 2 * small - 4, vx = cx + cw, vw = bx - METRICS_SPACE_8 - vx;
	while ((r = [e nextObject]) != nil) {
		NSPopUpButton *pop = [r objectAtIndex: 0];
		[pop setFrame: NSMakeRect(px, y + popY, pw, METRICS_BUTTON_HEIGHT)];
		[[r objectAtIndex: 1] setFrame: NSMakeRect(cx, y + 2, cw, 18)];
		/* the dates' field starts where "contains" would */
		BOOL date = [pop indexOfSelectedItem] >= MailSmartBefore;
		[[r objectAtIndex: 2] setFrame: date ? NSMakeRect(cx, y, bx - METRICS_SPACE_8 - cx, rowH) : NSMakeRect(vx, y, vw, rowH)];
		[[r objectAtIndex: 3] setFrame: NSMakeRect(bx, y + popY, small, METRICS_BUTTON_HEIGHT)];
		[[r objectAtIndex: 4] setFrame: NSMakeRect(bx + small + 4, y + popY, small, METRICS_BUTTON_HEIGHT)];
		[[r objectAtIndex: 3] setEnabled: [rows count] > 1];
		[[r objectAtIndex: 4] setEnabled: [rows count] < MAX_ROWS];
		y -= step;
	}
	CGFloat by = METRICS_CONTENT_BOTTOM_MARGIN;
	[note setFrame: NSMakeRect(side, by + METRICS_BUTTON_HEIGHT + METRICS_SPACE_12, W - 2 * side, 18)];
	MailPlaceButtons([NSArray arrayWithObjects: ok, cancel, nil], W - side, by);
	[[panel contentView] setNeedsDisplay: YES];
}

- (NSArray *) conditions
{
	NSMutableArray *out = [NSMutableArray array];
	NSEnumerator *e = [rows objectEnumerator];
	NSArray *r;
	while ((r = [e nextObject]) != nil) {
		MailSmartField f = (MailSmartField)[[r objectAtIndex: 0] indexOfSelectedItem];
		NSString *v = MailSmartFieldTakesValue(f) ? [[r objectAtIndex: 2] stringValue] : @"";
		[out addObject: [NSDictionary dictionaryWithObjectsAndKeys: [NSNumber numberWithInt: f], @"Field",
		    [v stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]], NSLocalizedString(@"Value", nil), nil]];
	}
	return out;
}

- (void) ok: (id)sender
{
	if ([[[nameField stringValue] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] length] == 0) {
		[note setStringValue: NSLocalizedString(@"Enter a name for the smart mailbox.", nil)];
		[panel makeFirstResponder: nameField];
		return;
	}
	NSUInteger i;
	NSArray *conds = [self conditions];
	for (i = 0; i < [conds count]; i++) {
		NSDictionary *c = [conds objectAtIndex: i];
		MailSmartField f = (MailSmartField)[[c objectForKey: @"Field"] intValue];
		NSString *v = [c objectForKey: @"Value"];
		NSTextField *field = [[rows objectAtIndex: i] objectAtIndex: 2];
		if (MailSmartFieldTakesValue(f) && [v length] == 0) {
			[note setStringValue: NSLocalizedString(@"Enter the text to look for in each condition.", nil)];
			[panel makeFirstResponder: field];
			return;
		}
		if (f >= MailSmartBefore && [NSCalendarDate dateWithString: v calendarFormat: @"%Y-%m-%d"] == nil) {
			[note setStringValue: [NSString stringWithFormat: NSLocalizedString(@"\"%@\" is not a date (YYYY-MM-DD).", nil), v]];
			[panel makeFirstResponder: field];
			return;
		}
	}
	[NSApp stopModalWithCode: NSOKButton];
}

- (void) cancel: (id)sender
{
	[NSApp stopModalWithCode: NSCancelButton];
}

@end

BOOL
MailEditSmartMailbox(NSString *title, NSString **name, NSString **query)
{
	MailSmartMailboxEditor *ed = [[[MailSmartMailboxEditor alloc] init] autorelease];
	[ed->panel setTitle: title];
	[ed->nameField setStringValue: *name ? *name : @""];
	NSEnumerator *e = [MailSmartConditions(*query) objectEnumerator];
	NSDictionary *c;
	while ((c = [e nextObject]) != nil) {
		[ed addRowAfter: (NSInteger)[ed->rows count] - 1 field: (MailSmartField)[[c objectForKey: @"Field"] intValue]
		    value: [c objectForKey: @"Value"]];
	}
	if ([ed->rows count] == 0) {
		[ed addRowAfter: -1 field: MailSmartFrom value: nil];
	}
	[ed layout];
	[ed->panel center];
	[NSApp activateIgnoringOtherApps: YES];
	[ed->panel makeKeyAndOrderFront: nil];
	[ed->panel makeFirstResponder: ed->nameField];
	NSInteger rc = [NSApp runModalForWindow: ed->panel];
	[ed->panel orderOut: nil];
	if (rc != NSOKButton) {
		return NO;
	}
	*name = [[ed->nameField stringValue] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
	*query = MailSmartQuery([ed conditions]);
	return YES;
}
