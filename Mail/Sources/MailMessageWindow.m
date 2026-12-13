/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "MailMessageWindow.h"
#import "MailWindow.h"
#import "MailViews.h"
#import "MailStore.h"
#import "MailMessage.h"
#import "MailCompose.h"
#import "MailSession.h"
#import "AppearanceMetrics.h"

/* the toolbar, in the order of the viewer's: what to do with the message, then answering it */
static const struct { NSString *icon, *label, *tip; } items[] = {
	{ @"delete", GSLocalizedStaticString(@"Delete", @""), GSLocalizedStaticString(@"Move this message to the Trash", @"") },
	{ @"junk", GSLocalizedStaticString(@"Junk", @""), GSLocalizedStaticString(@"Mark this message as junk mail", @"") },
	{ nil, nil, nil },
	{ @"reply", GSLocalizedStaticString(@"Reply", @""), GSLocalizedStaticString(@"Reply to the sender", @"") },
	{ @"replyall", GSLocalizedStaticString(@"Reply All", @""), GSLocalizedStaticString(@"Reply to the sender and all recipients", @"") },
	{ @"forward", GSLocalizedStaticString(@"Forward", @""), GSLocalizedStaticString(@"Forward the message", @"") },
	{ nil, nil, nil },
	{ @"print", GSLocalizedStaticString(@"Print", @""), GSLocalizedStaticString(@"Print this message", @"") },
};
#define ITEM_COUNT (sizeof(items) / sizeof(items[0]))

/* an item's action (a selector is no constant a static table can hold on this runtime) */
static SEL
item_action(unsigned i)
{
	switch (i) {
	case 0: return @selector(deleteMessages:);
	case 1: return @selector(markJunk:);
	case 3: return @selector(reply:);
	case 4: return @selector(replyAll:);
	case 5: return @selector(forward:);
	case 7: return @selector(printMessage:);
	default: return NULL;
	}
}

static NSMutableArray *open_windows;	/* each keeps itself until its window closes */

@implementation MailMessageWindow

+ (MailMessageWindow *) keyMessageWindow
{
	NSEnumerator *e = [open_windows objectEnumerator];
	MailMessageWindow *w;
	while ((w = [e nextObject]) != nil) {
		if ([w->window isKeyWindow]) {
			return w;
		}
	}
	return nil;
}

+ (MailMessageWindow *) openMessage: (MailMessageInfo *)m parsed: (MailParsedMessage *)p viewer: (MailWindow *)v
    near: (NSRect)near
{
	MailMessageWindow *w = [[[self alloc] initWithMessage: m parsed: p viewer: v near: near] autorelease];
	if (open_windows == nil) {
		open_windows = [[NSMutableArray alloc] init];
	}
	[open_windows addObject: w];
	[w->window makeKeyAndOrderFront: nil];
	return w;
}

- (id) initWithMessage: (MailMessageInfo *)m parsed: (MailParsedMessage *)p viewer: (MailWindow *)v near: (NSRect)near
{
	if ((self = [super init]) == nil) {
		return nil;
	}
	viewer = v;
	message = [m retain];
	parsed = [p retain];
	buttons = [[NSMutableDictionary alloc] init];

	NSRect f = NSOffsetRect(near, 30, -30);
	f.size = NSMakeSize(MIN(760, NSWidth(f)), MIN(640, NSHeight(f)));
	f.origin.y = NSMaxY(near) - 30 - f.size.height;	/* the top a little below the viewer's */
	window = [[NSWindow alloc] initWithContentRect: f
	    styleMask: NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask | NSResizableWindowMask
	    backing: NSBackingStoreBuffered defer: NO];
	[window setTitle: [[m subject] length] ? [m subject] : NSLocalizedString(@"(no subject)", nil)];
	[window setReleasedWhenClosed: NO];
	[window setMinSize: NSMakeSize(360, 240)];
	[window setDelegate: self];

	/* each group (between the gaps of the table) the touching segments of one control; its tag is its first item */
	unsigned i, k;
	for (i = 0; i < ITEM_COUNT; i = k + 1) {
		NSMutableArray *icons = [NSMutableArray array], *tips = [NSMutableArray array];
		for (k = i; k < ITEM_COUNT && items[k].icon != nil; k++) {
			[icons addObject: items[k].icon];
			[tips addObject: NSLocalizedString(items[k].tip, nil)];
		}
		if ([icons count] == 0) {
			continue;
		}
		NSSegmentedControl *c = MailToolGroup(icons, tips, self, @selector(itemClicked:));
		[c setRefusesFirstResponder: YES];
		[c setTag: i];
		for (k = i; k < ITEM_COUNT && items[k].icon != nil; k++) {
			[buttons setObject: c forKey: items[k].icon];
			if (item_action(k) != NULL) {
				MailSetToolShortcut(c, k - i, NSStringFromSelector(item_action(k)), nil);
			}
		}
	}
	/* (a new name: the toolbar of one item per tool, with labels, is not brought back from the defaults) */
	NSToolbar *tb = [[[NSToolbar alloc] initWithIdentifier: @"MailMessageTools"] autorelease];
	[tb setAllowsUserCustomization: NO];
	[tb setAutosavesConfiguration: YES];
	if ([[NSUserDefaults standardUserDefaults] objectForKey: @"NSToolbar Config MailMessageTools"] == nil) {
		[tb setDisplayMode: NSToolbarDisplayModeIconOnly];
	}
	[tb setDelegate: self];
	[window setToolbar: tb];

	messageView = [[MailMessageView alloc] initWithFrame: [[window contentView] bounds]];
	[messageView setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
	[[window contentView] addSubview: messageView];
	[messageView showMessage: m body: [p body] attachments: [p attachments] html: [p htmlSource]
	    inlineParts: [p inlineParts]];
	[messageView setParsed: p];
	[self updateButtons];
	return self;
}

- (void) dealloc
{
	[window setDelegate: nil];
	[window release];
	[messageView release];
	[buttons release];
	[message release];
	[parsed release];
	[super dealloc];
}

- (void) windowWillClose: (NSNotification *)n
{
	[window setToolbar: nil];	/* its items point back here */
	[[self retain] autorelease];
	[open_windows removeObject: self];
}

/* the buttons follow what can be done, as the viewer's do: an account without a Junk mailbox has no Junk */
- (void) updateButtons
{
	unsigned i;
	for (i = 0; i < ITEM_COUNT; i++) {
		if (items[i].icon != nil) {
			BOOL on = [self validateAction: item_action(i)];
			NSSegmentedControl *c = [buttons objectForKey: items[i].icon];
			NSInteger seg = (NSInteger)i - [c tag];
			if ([c isEnabledForSegment: seg] != on) {
				[c setEnabled: on forSegment: seg];
				[c setImage: MailToolImage(items[i].icon, on) forSegment: seg];
			}
		}
	}
}

/* (as the window's delegate, after each event) */
- (void) windowDidUpdate: (NSNotification *)n
{
	[self updateButtons];
}

/* the mailbox the message is in, by its special name ("" for one of the user's own) */
- (NSString *) mailboxSpecial
{
	NSString *s = [[[MailStore sharedStore] mailboxWithID: [message mbid]] special];
	return s ? s : @"";
}

- (BOOL) validateAction: (SEL)a
{
	if (a == @selector(reply:) || a == @selector(replyAll:) || a == @selector(forward:) || a == @selector(forwardAsAttachment:) || a == @selector(redirect:) ||
	    a == @selector(printMessage:) || a == @selector(saveMessageAs:)) {
		return YES;
	}
	if (a == @selector(saveAttachments:)) {
		return [messageView hasAttachments];
	}
	if (a == @selector(deleteMessages:)) {
		return [viewer canMoveMessage: message toSpecial: @"trash"];
	}
	if (a == @selector(markJunk:)) {
		return [viewer canMoveMessage: message toSpecial: [[self mailboxSpecial] isEqualToString: @"junk"] ? @"inbox" : @"junk"];
	}
	if (a == @selector(archive:)) {
		NSString *s = [self mailboxSpecial];
		return ![s isEqualToString: @"archive"] && ![s isEqualToString: @"all"] &&
		    [viewer canMoveMessage: message toSpecial: @"archive"];
	}
	return NO;
}

- (BOOL) validateMenuItem: (NSMenuItem *)item
{
	return [self validateAction: [item action]];
}

- (void) reply: (id)sender
{
	[MailCompose replyTo: message parsed: parsed session: [viewer sessionForMessage: message]
	    sessions: [viewer sessions] replyAll: NO quoting: [messageView selectedText]];
}

- (void) replyAll: (id)sender
{
	[MailCompose replyTo: message parsed: parsed session: [viewer sessionForMessage: message]
	    sessions: [viewer sessions] replyAll: YES quoting: [messageView selectedText]];
}

- (void) forward: (id)sender
{
	[MailCompose forward: message parsed: parsed session: [viewer sessionForMessage: message] sessions: [viewer sessions]];
}

- (void) forwardAsAttachment: (id)sender
{
	[viewer forwardMessagesAsAttachment: [NSArray arrayWithObject: message]];
}

- (void) redirect: (id)sender
{
	[viewer redirectMessage: message parsed: parsed];
}

/* the message has gone from its mailbox: nothing is left to show */
- (void) moveTo: (NSString *)special action: (NSString *)name
{
	if ([viewer moveMessage: message toSpecial: special action: name]) {
		[window close];
	}
}

- (void) deleteMessages: (id)sender
{
	if ([[self mailboxSpecial] isEqualToString: @"trash"]) {
		if (NSRunAlertPanel(NSLocalizedString(@"Delete Permanently?", nil), NSLocalizedString(@"A message deleted from the Trash cannot be recovered.", nil),
		    NSLocalizedString(@"Delete", nil), NSLocalizedString(@"Cancel", nil), nil) != NSAlertDefaultReturn) {
			return;
		}
	}
	[self moveTo: @"trash" action: NSLocalizedString(@"Delete", nil)];
}

- (void) markJunk: (id)sender
{
	BOOL inJunk = [[self mailboxSpecial] isEqualToString: @"junk"];
	[self moveTo: inJunk ? @"inbox" : @"junk" action: inJunk ? NSLocalizedString(@"Not Junk", nil) : NSLocalizedString(@"Mark as Junk", nil)];
}

- (void) archive: (id)sender
{
	[self moveTo: @"archive" action: NSLocalizedString(@"Archive", nil)];
}

- (void) printMessage: (id)sender
{
	[viewer printMessage: message shown: [messageView textView] window: window];
}

- (void) saveAttachments: (id)sender
{
	[messageView saveAllAttachments: sender];
}

- (void) saveMessageAs: (id)sender
{
	[viewer saveMessage: message text: [[[messageView textView] textStorage] string]];
}

/* ---- the toolbar ---- */

/* a segment of a group: the item it stands for (the control's tag is the group's first item) */
- (void) itemClicked: (NSSegmentedControl *)sender
{
	NSInteger seg = [sender selectedSegment];
	if (seg < 0) {
		return;
	}
	/* the gui library leaves a momentary segment selected, as if it were a switch */
	[sender setSelected: NO forSegment: seg];
	unsigned i = (unsigned)([sender tag] + seg);
	SEL a = i < ITEM_COUNT ? item_action(i) : NULL;
	if (a != NULL && [sender isEnabledForSegment: seg]) {
		[self performSelector: a withObject: sender];
	}
}

- (NSToolbarItem *) toolbar: (NSToolbar *)t itemForItemIdentifier: (NSString *)ident willBeInsertedIntoToolbar: (BOOL)f
{
	unsigned i;
	for (i = 0; i < ITEM_COUNT; i++) {
		if (items[i].icon != nil && (i == 0 || items[i - 1].icon == nil) && [ident isEqualToString: items[i].icon]) {
			NSMutableArray *labels = [NSMutableArray array];
			unsigned k;
			for (k = i; k < ITEM_COUNT && items[k].icon != nil; k++) {
				[labels addObject: NSLocalizedString(items[k].label, nil)];
			}
			return MailToolbarItem(ident, [labels componentsJoinedByString: @", "], nil, [buttons objectForKey: ident]);
		}
	}
	return nil;
}

- (NSArray *) toolbarDefaultItemIdentifiers: (NSToolbar *)t
{
	NSMutableArray *a = [NSMutableArray array];
	unsigned i;
	for (i = 0; i < ITEM_COUNT; i++) {
		if (items[i].icon != nil && (i == 0 || items[i - 1].icon == nil)) {
			[a addObject: items[i].icon];
		} else if (items[i].icon == nil && i == ITEM_COUNT - 2) {
			[a addObject: NSToolbarFlexibleSpaceItemIdentifier];	/* Print at the far end */
		}
	}
	return a;
}

- (NSArray *) toolbarAllowedItemIdentifiers: (NSToolbar *)t
{
	return [self toolbarDefaultItemIdentifiers: t];
}

@end
