/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "MailAddressPanel.h"
#import "MailContacts.h"
#import "MailCompose.h"
#import "AppearanceMetrics.h"
#import <AddressBook/AddressBook.h>
#import <AddressBook/AddressBookUI.h>

#define PANEL_W 600.0
#define PANEL_H 400.0
#define SIDE METRICS_CONTENT_SIDE_MARGIN
#define FOOT_H (METRICS_BUTTON_VERT_INTERSPACE + METRICS_BUTTON_HEIGHT + METRICS_CONTENT_BOTTOM_MARGIN)

/* laid out from the top */
@interface MailAddressPanelView : NSView
@end

@implementation MailAddressPanelView
- (BOOL) isFlipped
{
	return YES;
}
@end

static NSButton *
panel_button(NSString *title, id target, SEL action)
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

@implementation MailAddressPanel

- (id) init
{
	if ((self = [super init]) == nil) {
		return nil;
	}
	panel = [[NSPanel alloc] initWithContentRect: NSMakeRect(0, 0, PANEL_W, PANEL_H)
	    styleMask: NSTitledWindowMask | NSClosableWindowMask | NSResizableWindowMask
	    backing: NSBackingStoreBuffered defer: YES];
	[panel setTitle: NSLocalizedString(@"Addresses", nil)];
	[panel setReleasedWhenClosed: NO];
	[panel setHidesOnDeactivate: NO];
	[panel setFloatingPanel: NO];
	[panel setDelegate: self];
	[panel setMinSize: [panel frameRectForContentRect: NSMakeRect(0, 0, 440, 260)].size];
	NSView *cv = [[[MailAddressPanelView alloc] initWithFrame: NSMakeRect(0, 0, PANEL_W, PANEL_H)] autorelease];
	[panel setContentView: cv];

	picker = [[ABPeoplePickerView alloc] initWithFrame: NSMakeRect(SIDE, METRICS_CONTENT_TOP_MARGIN,
	    PANEL_W - 2 * SIDE, PANEL_H - METRICS_CONTENT_TOP_MARGIN - FOOT_H)];
	[picker addProperty: kABEmailProperty];
	[picker setColumnTitle: NSLocalizedString(@"Email", nil) forProperty: kABEmailProperty];
	[picker setAllowsGroupSelection: YES];
	[picker setAllowsMultipleSelection: YES];
	[picker setAutosaveName: @"MailAddressPanel"];
	[picker setTarget: self];
	[picker setNameDoubleAction: @selector(newMessage:)];
	[picker setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
	[cv addSubview: picker];
	NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
	[nc addObserver: self selector: @selector(selectionChanged:)
	    name: ABPeoplePickerNameSelectionDidChangeNotification object: picker];
	[nc addObserver: self selector: @selector(selectionChanged:)
	    name: ABPeoplePickerGroupSelectionDidChangeNotification object: picker];

	CGFloat y = PANEL_H - METRICS_CONTENT_BOTTOM_MARGIN - METRICS_BUTTON_HEIGHT;
	NSButton *open = panel_button(NSLocalizedString(@"Open Address Book", nil), self, @selector(openAddressBook:));
	[open setFrameOrigin: NSMakePoint(SIDE, y)];
	[open setAutoresizingMask: NSViewMinYMargin];
	[cv addSubview: open];
	writeButton = [panel_button(NSLocalizedString(@"New Message", nil), self, @selector(newMessage:)) retain];
	[writeButton setFrameOrigin: NSMakePoint(PANEL_W - SIDE - NSWidth([writeButton frame]), y)];
	[writeButton setAutoresizingMask: NSViewMinXMargin | NSViewMinYMargin];
	[cv addSubview: writeButton];
	/* To, Cc and Bcc, left of New Message, as in Previous Recipients */
	NSMutableArray *adds = [NSMutableArray array];
	NSArray *fields = [NSArray arrayWithObjects: NSLocalizedString(@"Bcc", nil), NSLocalizedString(@"Cc", nil), NSLocalizedString(@"To", nil), nil];
	CGFloat x = NSMinX([writeButton frame]) - METRICS_BUTTON_HORIZ_INTERSPACE;
	NSUInteger k;
	for (k = 0; k < [fields count]; k++) {
		NSButton *b = panel_button([[fields objectAtIndex: k] stringByAppendingString: @":"], self, @selector(addToMessage:));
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
	[[NSNotificationCenter defaultCenter] removeObserver: self];
	[panel setDelegate: nil];
	[picker setTarget: nil];
	[panel release];
	[sessions release];
	[picker release];
	[addButtons release];
	[writeButton release];
	[super dealloc];
}

- (void) setSessions: (NSArray *)s
{
	ASSIGN(sessions, s);
	[self updateButtons];
}

/* the people chosen, or else the members of the groups chosen, as "Name <addr>" */
- (NSArray *) chosenAddresses
{
	NSArray *people = [picker selectedRecords];
	if ([people count] > 0) {
		return MailContactAddresses(people, nil);
	}
	return MailContactAddresses(nil, [picker selectedGroups]);
}

- (void) updateButtons
{
	BOOL any = [[self chosenAddresses] count] > 0;
	[writeButton setEnabled: any && [sessions count] > 0];
	BOOL writing = [MailCompose frontmost] != nil;
	NSEnumerator *e = [addButtons objectEnumerator];
	NSButton *b;
	while ((b = [e nextObject]) != nil) {
		[b setEnabled: any && writing];
	}
}

- (void) selectionChanged: (NSNotification *)n
{
	[self updateButtons];
}

/* a message window may have opened or closed while the panel was elsewhere */
- (void) windowDidBecomeKey: (NSNotification *)n
{
	[self updateButtons];
}

- (void) show
{
	if (![panel isVisible] && ![panel setFrameUsingName: @"MailAddressPanel"]) {
		[panel center];
	}
	[panel setFrameAutosaveName: @"MailAddressPanel"];
	[self updateButtons];
	[panel makeKeyAndOrderFront: nil];
}

- (void) addToMessage: (NSButton *)sender
{
	MailCompose *c = [MailCompose frontmost];
	NSArray *list = [self chosenAddresses];
	if (c == nil || [list count] == 0) {
		NSBeep();
		return;
	}
	[c addAddresses: list toField: [sender tag]];
}

- (void) newMessage: (id)sender
{
	NSArray *list = [self chosenAddresses];
	if ([list count] == 0 || [sessions count] == 0) {
		NSBeep();
		return;
	}
	[MailCompose newMessageWithSessions: sessions to: [list componentsJoinedByString: @", "]];
}

- (void) openAddressBook: (id)sender
{
	NSArray *records = [picker selectedRecords];
	if ([records count] > 0) {
		[picker selectInAddressBook: sender];
	} else if (![[NSWorkspace sharedWorkspace] launchApplication: @"AddressBook"]) {
		NSBeep();
	}
}

@end
