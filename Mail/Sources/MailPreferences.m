/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "MailPreferences.h"
#import "MailViews.h"
#import "MailStore.h"
#import "MailUtil.h"
#import "MailSession.h"
#import "AppearanceMetrics.h"
#include "MailNotify.h"
#include <dispatch/dispatch.h>

NSString *const MailPrefsGeneral = @"General";
NSString *const MailPrefsAccounts = @"Accounts";
NSString *const MailPrefsRules = @"Rules";
NSString *const MailPrefsViewing = @"Viewing";
NSString *const MailPrefsComposing = @"Composing";
NSString *const MailPrefsFonts = @"Fonts & Colors";
NSString *const MailPrefsSignatures = @"Signatures";
NSString *const MailPreferencesChanged = @"MailPreferencesChanged";

#define PREFS_W 560.0		/* every pane is as wide, so only the height changes between them */
#define LABEL_RIGHT 200.0	/* the labels end here, right aligned; their controls start a gap later */
#define POPUP_W 220.0

static const int check_minutes[] = { 1, 2, 5, 15, 30, 60 };
static const int sync_days[] = { 7, 30, 90, 365 };
static const int undo_seconds[] = { 0, 5, 10, 20, 30 };
static const int list_sizes[] = { 11, 12, 13, 14 };
static const int message_sizes[] = { 11, 12, 13, 14, 16, 18 };

NSTimeInterval
MailCheckInterval(void)
{
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	NSTimeInterval t = [d objectForKey: @"MailCheckInterval"] ? [d doubleForKey: @"MailCheckInterval"] : 120.0;
	return MAX(60.0, t);
}

/* name -> file of every sound in the Library/Sounds folders, the user's first */
static NSDictionary *
sound_files(void)
{
	NSMutableDictionary *found = [NSMutableDictionary dictionary];
	NSArray *exts = [NSArray arrayWithObjects: @"wav", @"aiff", @"aif", @"au", @"snd", @"ogg", @"flac", nil];
	NSEnumerator *de = [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSAllDomainsMask, YES) objectEnumerator];
	NSString *lib;
	while ((lib = [de nextObject]) != nil) {
		NSString *dir = [lib stringByAppendingPathComponent: @"Sounds"];
		NSEnumerator *fe = [[[NSFileManager defaultManager] directoryContentsAtPath: dir] objectEnumerator];
		NSString *f;
		while ((f = [fe nextObject]) != nil) {
			NSString *name = [f stringByDeletingPathExtension];
			if ([exts containsObject: [[f pathExtension] lowercaseString]] && [found objectForKey: name] == nil) {
				[found setObject: [dir stringByAppendingPathComponent: f] forKey: name];
			}
		}
	}
	return found;
}

static NSString *
new_mail_sound_name(void)
{
	NSString *s = [[NSUserDefaults standardUserDefaults] stringForKey: @"MailNewMailSound"];
	return s != nil ? s : @"Glass";
}

static void
play_sound_named(NSString *name)
{
	NSString *path = [sound_files() objectForKey: name];
	if (path == nil) {
		return;
	}
	NSSound *snd = [[[NSSound alloc] initWithContentsOfFile: path byReference: YES] autorelease];
	[snd play];
}

NSArray *
MailSoundNames(void)
{
	return [[sound_files() allKeys] sortedArrayUsingSelector: @selector(caseInsensitiveCompare:)];
}

void
MailPlaySoundNamed(NSString *name)
{
	if ([name length] > 0) {
		play_sound_named(name);
	}
}

void
MailPlayNewMailSound(void)
{
	NSString *name = new_mail_sound_name();
	if ([name length] > 0) {
		play_sound_named(name);
	}
}

static BOOL
default_on(NSString *key)
{
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	return [d objectForKey: key] == nil || [d boolForKey: key];
}

/* "Bob Miller, Carol Jones and 2 others": who sent the new messages, each once */
static NSString *
senders_line(NSArray *msgs)
{
	NSMutableArray *names = [NSMutableArray array];
	NSEnumerator *e = [msgs objectEnumerator];
	MailMessageInfo *m;
	while ((m = [e nextObject]) != nil) {
		NSString *n = [m sender];
		if ([n length] && ![names containsObject: n]) {
			[names addObject: n];
		}
	}
	if ([names count] <= 2) {
		return [names componentsJoinedByString: @" and "];
	}
	NSUInteger more = [names count] - 2;
	return [NSString stringWithFormat: @"%@, %@ and %lu %@", [names objectAtIndex: 0], [names objectAtIndex: 1],
	    (unsigned long)more, more == 1 ? @"other" : @"others"];
}

void
MailNotifyNewMail(NSArray *msgs)
{
	/* while Mail is in front the list shows it already; the sound still says it came */
	if ([msgs count] == 0 || !default_on(@"MailNotifyNewMail") || [NSApp isActive]) {
		return;
	}
	MailMessageInfo *first = [msgs objectAtIndex: 0];
	NSString *summary, *body;
	if ([msgs count] == 1) {
		summary = [[first sender] length] ? [first sender] : @"New Message";
		body = [[first subject] length] ? [first subject] : @"(no subject)";
	} else {
		summary = [NSString stringWithFormat: @"%lu New Messages", (unsigned long)[msgs count]];
		body = [NSString stringWithFormat: @"From %@", senders_line(msgs)];
	}
	NSString *icon = [[NSBundle mainBundle] pathForResource: @"Mail" ofType: @"png"];
	char *s = strdup([summary UTF8String]), *b = strdup([body UTF8String]), *i = strdup(icon ? [icon UTF8String] : "");
	if (s == NULL || b == NULL || i == NULL) {
		free(s);
		free(b);
		free(i);
		return;
	}
	/* the bus is asked on a queue of its own: a slow or missing notification server never holds up the window */
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
		mail_notify_send("Mail", i, s, b);
		free(s);
		free(b);
		free(i);
	});
}

static NSTextField *
form_label(NSView *v, NSString *text, CGFloat y, CGFloat controlHeight)
{
	NSTextField *l = [[[NSTextField alloc] initWithFrame: NSZeroRect] autorelease];
	[l setStringValue: text];
	[l setFont: METRICS_FONT_SYSTEM_REGULAR_13];
	[l setEditable: NO];
	[l setSelectable: NO];
	[l setBezeled: NO];
	[l setDrawsBackground: NO];
	[l setAlignment: NSRightTextAlignment];
	[l sizeToFit];
	CGFloat h = NSHeight([l frame]);
	[l setFrame: NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, y + floor((controlHeight - h) / 2),
	    LABEL_RIGHT - METRICS_CONTENT_SIDE_MARGIN, h)];
	[v addSubview: l];
	return l;
}

static NSTextField *
form_note(NSView *v, NSString *text, CGFloat y)
{
	NSTextField *l = [[[NSTextField alloc] initWithFrame: NSMakeRect(LABEL_RIGHT + METRICS_SPACE_8, y,
	    PREFS_W - LABEL_RIGHT - METRICS_SPACE_8 - METRICS_CONTENT_SIDE_MARGIN, 30)] autorelease];
	[l setStringValue: text];
	[l setFont: METRICS_FONT_SYSTEM_REGULAR_11];
	[l setTextColor: [NSColor colorWithCalibratedWhite: 0.45 alpha: 1]];
	[l setEditable: NO];
	[l setSelectable: NO];
	[l setBezeled: NO];
	[l setDrawsBackground: NO];
	[[l cell] setWraps: YES];
	[v addSubview: l];
	return l;
}

@implementation MailPreferences

- (id) initWithOwner: (id)o
{
	if ((self = [super init]) == nil) {
		return nil;
	}
	owner = o;
	panes = [[NSMutableDictionary alloc] init];
	window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, PREFS_W, 180)
	    styleMask: NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask
	    backing: NSBackingStoreBuffered defer: NO];
	[window setReleasedWhenClosed: NO];
	NSToolbar *tb = [[[NSToolbar alloc] initWithIdentifier: @"MailPreferencesToolbar"] autorelease];
	[tb setDelegate: (id)self];
	[tb setAllowsUserCustomization: NO];
	[tb setDisplayMode: NSToolbarDisplayModeIconAndLabel];
	[window setToolbar: tb];
	return self;
}

- (void) dealloc
{
	[window release]; [panes release]; [shown release];
	[signatures release]; [signatureTable release]; [signatureText release]; [removeSignatureButton release];
	[super dealloc];
}

/* ---- the toolbar ---- */

- (NSArray *) paneIdentifiers
{
	return [NSArray arrayWithObjects: MailPrefsGeneral, MailPrefsAccounts, MailPrefsRules, MailPrefsFonts,
	    MailPrefsViewing, MailPrefsComposing, MailPrefsSignatures, nil];
}

- (NSArray *) toolbarAllowedItemIdentifiers: (NSToolbar *)t { return [self paneIdentifiers]; }
- (NSArray *) toolbarDefaultItemIdentifiers: (NSToolbar *)t { return [self paneIdentifiers]; }
- (NSArray *) toolbarSelectableItemIdentifiers: (NSToolbar *)t { return [self paneIdentifiers]; }

- (NSToolbarItem *) toolbar: (NSToolbar *)t itemForItemIdentifier: (NSString *)ident willBeInsertedIntoToolbar: (BOOL)f
{
	NSToolbarItem *it = [[[NSToolbarItem alloc] initWithItemIdentifier: ident] autorelease];
	[it setLabel: ident];
	/* "Fonts & Colors" by its first word */
	NSString *first = [[[ident componentsSeparatedByString: @" "] objectAtIndex: 0] lowercaseString];
	[it setImage: MailIcon([@"pref-" stringByAppendingString: first])];
	[it setTarget: self];
	[it setAction: @selector(paneClicked:)];
	return it;
}

- (void) paneClicked: (NSToolbarItem *)sender
{
	[self showPane: [sender itemIdentifier]];
}

/* ---- the panes ---- */

/* a popup of titles; the one whose value (tag) matches is chosen */
- (NSPopUpButton *) popupIn: (NSView *)v label: (NSString *)label y: (CGFloat)y titles: (NSArray *)titles
    tags: (const int *)tags selecting: (int)value action: (SEL)action
{
	form_label(v, label, y, METRICS_BUTTON_HEIGHT);
	NSPopUpButton *p = [[[NSPopUpButton alloc] initWithFrame: NSMakeRect(LABEL_RIGHT + METRICS_SPACE_8, y, POPUP_W,
	    METRICS_BUTTON_HEIGHT) pullsDown: NO] autorelease];
	[p setFont: METRICS_FONT_SYSTEM_REGULAR_13];
	NSUInteger i;
	for (i = 0; i < [titles count]; i++) {
		[p addItemWithTitle: [titles objectAtIndex: i]];
		[[p lastItem] setTag: tags ? tags[i] : (int)i];
	}
	[p selectItemWithTag: value];
	if ([p indexOfSelectedItem] < 0) {
		[p selectItemAtIndex: 0];
	}
	[p setTarget: self];
	[p setAction: action];
	[v addSubview: p];
	return p;
}

- (NSButton *) checkboxIn: (NSView *)v title: (NSString *)title y: (CGFloat)y on: (BOOL)on action: (SEL)action
{
	NSButton *b = [[[NSButton alloc] initWithFrame: NSMakeRect(LABEL_RIGHT + METRICS_SPACE_8, y,
	    PREFS_W - LABEL_RIGHT - METRICS_SPACE_8 - METRICS_CONTENT_SIDE_MARGIN, 18)] autorelease];
	[b setButtonType: NSSwitchButton];
	[b setTitle: title];
	[b setFont: METRICS_FONT_SYSTEM_REGULAR_13];
	[b setState: on ? NSOnState : NSOffState];
	[b setTarget: self];
	[b setAction: action];
	[v addSubview: b];
	return b;
}

/* the rows are placed from the top of a pane taller than they need; this takes the pane down to the content
 * bottom margin under its lowest row, so every pane has the same margins whatever its rows */
static NSView *
fit_pane(NSView *v)
{
	CGFloat low = NSHeight([v frame]);
	NSEnumerator *e = [[v subviews] objectEnumerator];
	NSView *sub;
	while ((sub = [e nextObject]) != nil) {
		low = MIN(low, NSMinY([sub frame]));
	}
	CGFloat shift = low - METRICS_CONTENT_BOTTOM_MARGIN;
	e = [[v subviews] objectEnumerator];
	while ((sub = [e nextObject]) != nil) {
		NSRect f = [sub frame];
		f.origin.y -= shift;
		[sub setFrame: f];
	}
	[v setFrameSize: NSMakeSize(NSWidth([v frame]), NSHeight([v frame]) - shift)];
	return v;
}

- (NSView *) generalPane
{
	const CGFloat H = 400;
	NSView *v = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, PREFS_W, H)] autorelease];
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	CGFloat y = H - METRICS_CONTENT_TOP_MARGIN - METRICS_BUTTON_HEIGHT;

	NSArray *checks = [NSArray arrayWithObjects: @"Every minute", @"Every 2 minutes", @"Every 5 minutes",
	    @"Every 15 minutes", @"Every 30 minutes", @"Every hour", nil];
	checkPopup = [self popupIn: v label: @"Check for new mail:" y: y titles: checks tags: check_minutes
	    selecting: (int)(MailCheckInterval() / 60) action: @selector(checkChanged:)];
	y -= METRICS_BUTTON_HEIGHT + METRICS_SPACE_12;

	NSMutableArray *sounds = [NSMutableArray arrayWithObject: @"None"];
	[sounds addObjectsFromArray: [[sound_files() allKeys] sortedArrayUsingSelector: @selector(caseInsensitiveCompare:)]];
	soundPopup = [self popupIn: v label: @"New mail sound:" y: y titles: sounds tags: NULL selecting: -1
	    action: @selector(soundChanged:)];
	NSString *name = new_mail_sound_name();
	[soundPopup selectItemWithTitle: [name length] && [sounds containsObject: name] ? name : @"None"];
	y -= METRICS_BUTTON_HEIGHT + METRICS_SPACE_12;

	NSPopUpButton *dock = [self popupIn: v label: @"Dock unread count:" y: y
	    titles: [NSArray arrayWithObjects: @"Inbox Only", @"All Mailboxes", nil] tags: NULL selecting: -1
	    action: @selector(dockCountChanged:)];
	[dock selectItemAtIndex: [[d stringForKey: @"MailDockCount"] isEqualToString: @"all"] ? 1 : 0];
	y -= METRICS_BUTTON_HEIGHT + METRICS_SPACE_12;

	downloadsPopup = [self popupIn: v label: @"Downloads folder:" y: y titles: [NSArray array] tags: NULL selecting: -1
	    action: @selector(downloadsChanged:)];
	[self fillDownloads];
	y -= 18 + METRICS_SPACE_16;

	form_label(v, @"Notifications:", y, 18);
	notifyBox = [self checkboxIn: v title: @"Show new mail on the desktop" y: y on: default_on(@"MailNotifyNewMail")
	    action: @selector(notifyChanged:)];
	y -= METRICS_BUTTON_HEIGHT + METRICS_SPACE_12;

	NSInteger days = [d integerForKey: @"MailSyncDays"];
	NSArray *spans = [NSArray arrayWithObjects: @"The last week", @"The last 30 days", @"The last 3 months",
	    @"The last year", nil];
	daysPopup = [self popupIn: v label: @"Download messages from:" y: y titles: spans tags: sync_days
	    selecting: (int)(days > 0 ? days : 30) action: @selector(daysChanged:)];
	y -= 30 + METRICS_SPACE_8;
	form_note(v, @"When a mailbox is opened for the first time. Older messages come with Get Older Messages.", y);
	return v;
}

- (NSView *) viewingPane
{
	const CGFloat H = 400;
	NSView *v = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, PREFS_W, H)] autorelease];
	CGFloat y = H - METRICS_CONTENT_TOP_MARGIN - METRICS_BUTTON_HEIGHT;
	BOOL classic = ![[[NSUserDefaults standardUserDefaults] stringForKey: @"MailLayout"] isEqualToString: @"widescreen"];
	NSArray *layouts = [NSArray arrayWithObjects: @"List above message", @"List beside message", nil];
	layoutPopup = [self popupIn: v label: @"Layout:" y: y titles: layouts tags: NULL selecting: classic ? 0 : 1
	    action: @selector(layoutChanged:)];
	y -= 18 + METRICS_SPACE_16;
	form_label(v, @"Message list:", y, 18);
	conversationsBox = [self checkboxIn: v title: @"Organize by conversation" y: y
	    on: default_on(@"MailConversations") action: @selector(conversationsChanged:)];
	y -= 18 + METRICS_SPACE_8;
	unreadBoldBox = [self checkboxIn: v title: @"Show unread messages in bold" y: y
	    on: [[NSUserDefaults standardUserDefaults] boolForKey: @"MailUnreadBold"] action: @selector(unreadBoldChanged:)];
	y -= 18 + METRICS_SPACE_16;
	form_label(v, @"Messages:", y, 18);
	plainBox = [self checkboxIn: v title: @"Prefer plain text to formatted text" y: y
	    on: default_on(@"MailPreferPlainText") action: @selector(plainChanged:)];
	y -= 18 + METRICS_SPACE_8;
	[self checkboxIn: v title: @"Use Smart Addresses (names only in the header)" y: y
	    on: default_on(@"MailSmartAddresses") action: @selector(smartAddressesChanged:)];
	return v;
}

- (NSView *) fontsPane
{
	const CGFloat H = 400;
	NSView *v = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, PREFS_W, H)] autorelease];
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	CGFloat y = H - METRICS_CONTENT_TOP_MARGIN - METRICS_BUTTON_HEIGHT;
	NSArray *sizes = [NSArray arrayWithObjects: @"11 points", @"12 points", @"13 points", @"14 points", nil];
	int listSize = [d integerForKey: @"MailListFontSize"] ? (int)[d integerForKey: @"MailListFontSize"] : 12;
	listSizePopup = [self popupIn: v label: @"Message list text:" y: y titles: sizes tags: list_sizes
	    selecting: listSize action: @selector(listSizeChanged:)];
	y -= METRICS_BUTTON_HEIGHT + METRICS_SPACE_12;
	NSArray *msizes = [NSArray arrayWithObjects: @"11 points", @"12 points", @"13 points", @"14 points", @"16 points",
	    @"18 points", nil];
	int messageSize = [d integerForKey: @"MailMessageFontSize"] ? (int)[d integerForKey: @"MailMessageFontSize"] : 13;
	messageSizePopup = [self popupIn: v label: @"Message text:" y: y titles: msizes tags: message_sizes
	    selecting: messageSize action: @selector(messageSizeChanged:)];
	y -= 18 + METRICS_SPACE_16;
	fixedBox = [self checkboxIn: v title: @"Use a fixed-width font for message text" y: y
	    on: [d boolForKey: @"MailFixedWidthText"] action: @selector(fixedChanged:)];
	y -= 18 + METRICS_SPACE_12;
	form_label(v, @"Quoted text:", y, 18);
	quotesBox = [self checkboxIn: v title: @"Color quoted text by level" y: y on: default_on(@"MailColorQuotes")
	    action: @selector(quotesChanged:)];
	return v;
}

- (NSView *) composingPane
{
	const CGFloat H = 400;
	NSView *v = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, PREFS_W, H)] autorelease];
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	CGFloat y = H - METRICS_CONTENT_TOP_MARGIN - METRICS_BUTTON_HEIGHT;
	NSArray *formats = [NSArray arrayWithObjects: @"Rich Text", @"Plain Text", nil];
	formatPopup = [self popupIn: v label: @"Message format:" y: y titles: formats tags: NULL
	    selecting: default_on(@"MailComposeRich") ? 0 : 1 action: @selector(formatChanged:)];
	y -= METRICS_BUTTON_HEIGHT + METRICS_SPACE_12;
	NSArray *undos = [NSArray arrayWithObjects: @"Off", @"5 seconds", @"10 seconds", @"20 seconds", @"30 seconds", nil];
	int undo = [d objectForKey: @"MailUndoSendDelay"] ? (int)[d integerForKey: @"MailUndoSendDelay"] : 5;
	undoPopup = [self popupIn: v label: @"Undo Send delay:" y: y titles: undos tags: undo_seconds selecting: undo
	    action: @selector(undoChanged:)];
	y -= 18 + METRICS_SPACE_16;
	form_label(v, @"Spelling:", y, 18);
	spellingBox = [self checkboxIn: v title: @"Check spelling as you type" y: y on: default_on(@"MailCheckSpelling")
	    action: @selector(spellingChanged:)];
	y -= 18 + METRICS_SPACE_16;
	form_label(v, @"Addressing:", y, 18);
	bccMyselfBox = [self checkboxIn: v title: @"Automatically Bcc myself" y: y on: [d boolForKey: @"MailBccMyself"]
	    action: @selector(bccMyselfChanged:)];
	y -= 18 + METRICS_SPACE_16;
	form_label(v, @"Responding:", y, 18);
	quoteOriginalBox = [self checkboxIn: v title: @"Quote the text of the original message" y: y
	    on: default_on(@"MailQuoteOriginal") action: @selector(quoteOriginalChanged:)];
	y -= 18 + METRICS_SPACE_8;
	sameFormatBox = [self checkboxIn: v title: @"Use the same message format as the original message" y: y
	    on: default_on(@"MailReplySameFormat") action: @selector(sameFormatChanged:)];
	return v;
}

/* the named signatures on the left, the chosen one's text on the right, Add and Remove under the list */
- (NSView *) signaturesPane
{
	const CGFloat H = 320, side = METRICS_CONTENT_SIDE_MARGIN, listW = 170;
	const CGFloat by = METRICS_CONTENT_BOTTOM_MARGIN, listY = by + METRICS_BUTTON_HEIGHT + METRICS_SPACE_12;
	const CGFloat hintY = H - METRICS_CONTENT_TOP_MARGIN - 18;
	NSView *v = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, PREFS_W, H)] autorelease];
	signatures = [[NSMutableArray alloc] init];
	NSEnumerator *e = [MailSignatures() objectEnumerator];
	NSDictionary *d;
	while ((d = [e nextObject]) != nil) {
		[signatures addObject: [[d mutableCopy] autorelease]];
	}
	NSTextField *hint = [[[NSTextField alloc] initWithFrame: NSMakeRect(side, hintY, PREFS_W - 2 * side, 18)] autorelease];
	[hint setStringValue: @"Choose a signature in a message, beside From. An account's own signature comes first."];
	[hint setEditable: NO];
	[hint setSelectable: NO];
	[hint setBezeled: NO];
	[hint setDrawsBackground: NO];
	[hint setFont: METRICS_FONT_SYSTEM_REGULAR_11];
	[hint setTextColor: [NSColor colorWithCalibratedWhite: 0.45 alpha: 1]];
	[v addSubview: hint];
	CGFloat listH = hintY - METRICS_SPACE_8 - listY;
	NSScrollView *ls = [[[NSScrollView alloc] initWithFrame: NSMakeRect(side, listY, listW, listH)] autorelease];
	[ls setHasVerticalScroller: YES];
	[ls setBorderType: NSBezelBorder];
	signatureTable = [[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, [ls contentSize].width, [ls contentSize].height)];
	NSTableColumn *name = [[[NSTableColumn alloc] initWithIdentifier: @"Name"] autorelease];
	[[name headerCell] setStringValue: @"Name"];
	[name setWidth: [ls contentSize].width - 4];
	[name setEditable: YES];
	[signatureTable addTableColumn: name];
	[signatureTable setRowHeight: 22];
	[signatureTable setDataSource: (id)self];
	[signatureTable setDelegate: (id)self];
	[ls setDocumentView: signatureTable];
	[v addSubview: ls];
	CGFloat tx = side + listW + METRICS_SPACE_12;
	NSScrollView *ts = [[[NSScrollView alloc] initWithFrame: NSMakeRect(tx, listY, PREFS_W - side - tx, listH)] autorelease];
	[ts setHasVerticalScroller: YES];
	[ts setBorderType: NSBezelBorder];
	signatureText = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, [ts contentSize].width, [ts contentSize].height)];
	[signatureText setRichText: NO];
	[signatureText setFont: METRICS_FONT_SYSTEM_REGULAR_13];
	[signatureText setTextContainerInset: NSMakeSize(4, 4)];
	[signatureText setVerticallyResizable: YES];
	[signatureText setAutoresizingMask: NSViewWidthSizable];
	[signatureText setDelegate: (id)self];
	[ts setDocumentView: signatureText];
	[v addSubview: ts];
	NSButton *add = MailPushButton(@"Add", self, @selector(addSignature:));
	removeSignatureButton = [MailPushButton(@"Remove", self, @selector(removeSignature:)) retain];
	[add setFrameOrigin: NSMakePoint(side, by)];
	[removeSignatureButton setFrameOrigin: NSMakePoint(side + NSWidth([add frame]) + METRICS_BUTTON_HORIZ_INTERSPACE, by)];
	[v addSubview: add];
	[v addSubview: removeSignatureButton];
	/* where a reply's signature goes, at the right edge, under the text it is about */
	NSButton *above = [[[NSButton alloc] initWithFrame: NSMakeRect(tx, by + (METRICS_BUTTON_HEIGHT - 18) / 2,
	    PREFS_W - side - tx, 18)] autorelease];
	[above setButtonType: NSSwitchButton];
	[above setTitle: @"Place signature above quoted text"];
	[above setFont: METRICS_FONT_SYSTEM_REGULAR_13];
	[above setState: default_on(@"MailSignatureAboveQuote") ? NSOnState : NSOffState];
	[above setTarget: self];
	[above setAction: @selector(signatureAboveChanged:)];
	[above sizeToFit];
	[above setFrameOrigin: NSMakePoint(PREFS_W - side - NSWidth([above frame]), by + (METRICS_BUTTON_HEIGHT - NSHeight([above frame])) / 2)];
	[v addSubview: above];
	[signatureTable reloadData];
	if ([signatures count]) {
		[signatureTable selectRowIndexes: [NSIndexSet indexSetWithIndex: 0] byExtendingSelection: NO];
	}
	[self tableViewSelectionDidChange: nil];
	return v;
}

- (void) saveSignatures
{
	MailSetSignatures(signatures);
	[self changed: @"MailSignatures"];
}

- (NSInteger) numberOfRowsInTableView: (NSTableView *)t
{
	return (NSInteger)[signatures count];
}

- (id) tableView: (NSTableView *)t objectValueForTableColumn: (NSTableColumn *)c row: (NSInteger)r
{
	return r >= 0 && r < (NSInteger)[signatures count] ? [[signatures objectAtIndex: r] objectForKey: @"Name"] : nil;
}

/* a new name, typed in the list; an empty one keeps the old */
- (void) tableView: (NSTableView *)t setObjectValue: (id)v forTableColumn: (NSTableColumn *)c row: (NSInteger)r
{
	NSString *n = [[v description] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if (r < 0 || r >= (NSInteger)[signatures count] || [n length] == 0) {
		return;
	}
	[[signatures objectAtIndex: r] setObject: n forKey: @"Name"];
	[self saveSignatures];
	/* Return then goes on to the next row (the first, after the last); the text beside would follow it */
	renamingSignature = YES;
	[self performSelector: @selector(renamedSignature) withObject: nil afterDelay: 0];
}

- (void) renamedSignature
{
	renamingSignature = NO;
}

- (BOOL) tableView: (NSTableView *)t shouldSelectRow: (NSInteger)r
{
	return !renamingSignature;
}

- (void) tableViewSelectionDidChange: (NSNotification *)n
{
	NSInteger r = [signatureTable selectedRow];
	BOOL any = r >= 0 && r < (NSInteger)[signatures count];
	NSString *text = any ? [[signatures objectAtIndex: r] objectForKey: @"Text"] : nil;
	[signatureText setString: text ? text : @""];
	[signatureText setEditable: any];
	[signatureText setBackgroundColor: any ? [NSColor whiteColor] : [NSColor colorWithCalibratedWhite: 0.95 alpha: 1]];
	[removeSignatureButton setEnabled: any];
}

/* the chosen signature keeps what is typed */
- (void) textDidChange: (NSNotification *)n
{
	NSInteger r = [signatureTable selectedRow];
	if ([n object] != signatureText || r < 0 || r >= (NSInteger)[signatures count]) {
		return;
	}
	[[signatures objectAtIndex: r] setObject: [[[signatureText string] copy] autorelease] forKey: @"Text"];
	[self saveSignatures];
}

/* a new signature, its name ready to be typed over */
- (void) addSignature: (id)sender
{
	NSString *name = [NSString stringWithFormat: @"Signature %lu", (unsigned long)[signatures count] + 1];
	[signatures addObject: [NSMutableDictionary dictionaryWithObjectsAndKeys: name, @"Name", @"", @"Text", nil]];
	[self saveSignatures];
	[signatureTable reloadData];
	NSInteger r = (NSInteger)[signatures count] - 1;
	[signatureTable selectRowIndexes: [NSIndexSet indexSetWithIndex: (NSUInteger)r] byExtendingSelection: NO];
	/* choosing a row in code tells the delegate nothing */
	[self tableViewSelectionDidChange: nil];
	[signatureTable editColumn: 0 row: r withEvent: nil select: YES];
	[[signatureTable currentEditor] selectAll: nil];
}

- (void) removeSignature: (id)sender
{
	NSInteger r = [signatureTable selectedRow];
	if (r < 0 || r >= (NSInteger)[signatures count]) {
		return;
	}
	[signatures removeObjectAtIndex: (NSUInteger)r];
	[self saveSignatures];
	[signatureTable reloadData];
	if ([signatures count]) {
		r = MIN(r, (NSInteger)[signatures count] - 1);
		[signatureTable selectRowIndexes: [NSIndexSet indexSetWithIndex: (NSUInteger)r] byExtendingSelection: NO];
	}
	[self tableViewSelectionDidChange: nil];
}

- (NSView *) paneFor: (NSString *)ident
{
	NSView *v = [panes objectForKey: ident];
	if (v != nil) {
		return v;
	}
	if ([ident isEqualToString: MailPrefsGeneral]) {
		v = fit_pane([self generalPane]);
	} else if ([ident isEqualToString: MailPrefsViewing]) {
		v = fit_pane([self viewingPane]);
	} else if ([ident isEqualToString: MailPrefsFonts]) {
		v = fit_pane([self fontsPane]);
	} else if ([ident isEqualToString: MailPrefsComposing]) {
		v = fit_pane([self composingPane]);
	} else if ([ident isEqualToString: MailPrefsSignatures]) {
		v = [self signaturesPane];
	} else if ([ident isEqualToString: MailPrefsAccounts]) {
		v = [owner accountsPaneView];
	} else if ([ident isEqualToString: MailPrefsRules]) {
		v = [owner rulesPaneView];
	}
	if (v != nil) {
		[panes setObject: v forKey: ident];
	}
	return v;
}

/* The window's frame for content of this height, keeping its top edge.  The
 * difference in height is what changes: the toolbar's height is in the frame
 * but not in the content. */
- (NSRect) frameForContentHeight: (CGFloat)h
{
	NSRect f = [window frame];
	CGFloat delta = h - NSHeight([[window contentView] frame]);
	f.origin.y -= delta;
	f.size.height += delta;
	return f;
}

/* the window keeps its top edge where it is while it takes the pane's height */
- (void) showLastPane
{
	NSString *ident = [[NSUserDefaults standardUserDefaults] stringForKey: @"MailPreferencesPane"];
	[self showPane: [[self paneIdentifiers] containsObject: ident] ? ident : MailPrefsGeneral];
}

- (void) showPane: (NSString *)ident
{
	NSView *v = [self paneFor: ident];
	if (v == nil) {
		return;
	}
	if ([owner respondsToSelector: @selector(preparePane:)]) {
		[owner preparePane: ident];
	}
	BOOL first = ![window isVisible];
	if (first) {
		/* the name is given only now: given earlier it would have saved the unplaced frame */
		if (![window setFrameUsingName: @"MailPreferences"]) {
			[window center];
		}
		[window setFrameAutosaveName: @"MailPreferences"];
	}
	if (![ident isEqualToString: shown] || first) {
		CGFloat h = NSHeight([v frame]);
		/* the old pane goes first, so it is not squeezed while the window shrinks */
		NSEnumerator *e = [[[[[window contentView] subviews] copy] autorelease] objectEnumerator];
		NSView *old;
		while ((old = [e nextObject]) != nil) {
			[old removeFromSuperview];
		}
		[window setFrame: [self frameForContentHeight: h] display: YES animate: !first];
		NSView *cv = [window contentView];
		[v setFrame: NSMakeRect(0, 0, NSWidth([cv frame]), NSHeight([cv frame]))];
		[v setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
		[cv addSubview: v];
		ASSIGN(shown, ident);
	}
	[self refreshControls];
	[[NSUserDefaults standardUserDefaults] setObject: ident forKey: @"MailPreferencesPane"];
	[[window toolbar] setSelectedItemIdentifier: ident];
	[window setTitle: ident];
	[NSApp activateIgnoringOtherApps: YES];
	[window makeKeyAndOrderFront: nil];
}

/* The View menu changes the layout and the conversations too: the controls
 * show what the defaults say whenever the window comes up. */
- (void) refreshControls
{
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	[layoutPopup selectItemAtIndex: [[d stringForKey: @"MailLayout"] isEqualToString: @"widescreen"] ? 1 : 0];
	[conversationsBox setState: default_on(@"MailConversations") ? NSOnState : NSOffState];
	[unreadBoldBox setState: [d boolForKey: @"MailUnreadBold"] ? NSOnState : NSOffState];
	[plainBox setState: default_on(@"MailPreferPlainText") ? NSOnState : NSOffState];
}

/* ---- the choices ---- */

- (void) changed: (NSString *)key
{
	[[NSNotificationCenter defaultCenter] postNotificationName: MailPreferencesChanged object: self
	    userInfo: [NSDictionary dictionaryWithObject: key forKey: @"Key"]];
}

- (void) checkChanged: (id)sender
{
	[[NSUserDefaults standardUserDefaults] setDouble: 60.0 * [[checkPopup selectedItem] tag] forKey: @"MailCheckInterval"];
	[self changed: @"MailCheckInterval"];
}

/* the folder in use first, then Downloads and Desktop when they are not it, then Other... */
- (void) fillDownloads
{
	NSString *home = NSHomeDirectory(), *current = MailDownloadsFolder();
	NSArray *places = [NSArray arrayWithObjects: current, [home stringByAppendingPathComponent: @"Downloads"],
	    [home stringByAppendingPathComponent: @"Desktop"], nil];
	NSMutableArray *seen = [NSMutableArray array];
	NSEnumerator *e = [places objectEnumerator];
	NSString *p;
	[downloadsPopup removeAllItems];
	while ((p = [e nextObject]) != nil) {
		BOOL dir = NO;
		if ([seen containsObject: p] || ![[NSFileManager defaultManager] fileExistsAtPath: p isDirectory: &dir] || !dir) {
			continue;
		}
		[seen addObject: p];
		[downloadsPopup addItemWithTitle: [[NSFileManager defaultManager] displayNameAtPath: p]];
		[[downloadsPopup lastItem] setRepresentedObject: p];
	}
	[[downloadsPopup menu] addItem: [NSMenuItem separatorItem]];
	[downloadsPopup addItemWithTitle: @"Other\u2026"];
	[downloadsPopup selectItemAtIndex: 0];
}

- (void) downloadsChanged: (id)sender
{
	NSString *p = [[downloadsPopup selectedItem] representedObject];
	if (p == nil) {
		NSOpenPanel *op = [NSOpenPanel openPanel];
		[op setTitle: @"Downloads Folder"];
		[op setPrompt: @"Select"];
		[op setCanChooseFiles: NO];
		[op setCanChooseDirectories: YES];
		[op setAllowsMultipleSelection: NO];
		if ([op runModalForDirectory: MailDownloadsFolder() file: nil types: nil] == NSOKButton && [[op filenames] count] > 0) {
			p = [[op filenames] objectAtIndex: 0];
		}
	}
	if (p != nil) {
		[[NSUserDefaults standardUserDefaults] setObject: p forKey: @"MailDownloadsFolder"];
	}
	[self fillDownloads];
}

- (void) dockCountChanged: (id)sender
{
	[[NSUserDefaults standardUserDefaults] setObject: [sender indexOfSelectedItem] == 1 ? @"all" : @"inbox" forKey: @"MailDockCount"];
	MailUpdateDockBadge();
}

- (void) soundChanged: (id)sender
{
	NSString *name = [soundPopup indexOfSelectedItem] > 0 ? [soundPopup titleOfSelectedItem] : @"";
	[[NSUserDefaults standardUserDefaults] setObject: name forKey: @"MailNewMailSound"];
	/* the sound is heard as it is chosen */
	if ([name length] > 0) {
		play_sound_named(name);
	}
}

- (void) notifyChanged: (id)sender
{
	[[NSUserDefaults standardUserDefaults] setBool: [notifyBox state] == NSOnState forKey: @"MailNotifyNewMail"];
}

- (void) listSizeChanged: (id)sender
{
	[[NSUserDefaults standardUserDefaults] setInteger: [[listSizePopup selectedItem] tag] forKey: @"MailListFontSize"];
	[self changed: @"MailListFontSize"];
}

- (void) stepMessageTextSize: (int)up
{
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	int now = [d objectForKey: @"MailMessageFontSize"] ? (int)[d integerForKey: @"MailMessageFontSize"] : 13;
	int n = (int)(sizeof message_sizes / sizeof message_sizes[0]), i, next = now;
	if (up > 0) {
		for (i = 0; i < n && next == now; i++) {
			if (message_sizes[i] > now) {
				next = message_sizes[i];
			}
		}
	} else {
		for (i = n - 1; i >= 0 && next == now; i--) {
			if (message_sizes[i] < now) {
				next = message_sizes[i];
			}
		}
	}
	if (next == now) {
		NSBeep();
		return;
	}
	[d setInteger: next forKey: @"MailMessageFontSize"];
	[messageSizePopup selectItemWithTag: next];
	[self changed: @"MailMessageFontSize"];
}

- (void) messageSizeChanged: (id)sender
{
	[[NSUserDefaults standardUserDefaults] setInteger: [[messageSizePopup selectedItem] tag] forKey: @"MailMessageFontSize"];
	[self changed: @"MailMessageFontSize"];
}

- (void) fixedChanged: (id)sender
{
	[[NSUserDefaults standardUserDefaults] setBool: [fixedBox state] == NSOnState forKey: @"MailFixedWidthText"];
	[self changed: @"MailFixedWidthText"];
}

- (void) quotesChanged: (id)sender
{
	[[NSUserDefaults standardUserDefaults] setBool: [quotesBox state] == NSOnState forKey: @"MailColorQuotes"];
	[self changed: @"MailColorQuotes"];
}

- (void) daysChanged: (id)sender
{
	[[NSUserDefaults standardUserDefaults] setInteger: [[daysPopup selectedItem] tag] forKey: @"MailSyncDays"];
}

- (void) layoutChanged: (id)sender
{
	[[NSUserDefaults standardUserDefaults] setObject: [layoutPopup indexOfSelectedItem] == 0 ? @"classic" : @"widescreen"
	    forKey: @"MailLayout"];
	[self changed: @"MailLayout"];
}

- (void) conversationsChanged: (id)sender
{
	[[NSUserDefaults standardUserDefaults] setBool: [conversationsBox state] == NSOnState forKey: @"MailConversations"];
	[self changed: @"MailConversations"];
}

- (void) unreadBoldChanged: (id)sender
{
	[[NSUserDefaults standardUserDefaults] setBool: [unreadBoldBox state] == NSOnState forKey: @"MailUnreadBold"];
	[self changed: @"MailUnreadBold"];
}

- (void) smartAddressesChanged: (id)sender
{
	[[NSUserDefaults standardUserDefaults] setBool: [sender state] == NSOnState forKey: @"MailSmartAddresses"];
	[self changed: @"MailSmartAddresses"];
}

- (void) plainChanged: (id)sender
{
	[[NSUserDefaults standardUserDefaults] setBool: [plainBox state] == NSOnState forKey: @"MailPreferPlainText"];
	[self changed: @"MailPreferPlainText"];
}

- (void) formatChanged: (id)sender
{
	[[NSUserDefaults standardUserDefaults] setBool: [formatPopup indexOfSelectedItem] == 0 forKey: @"MailComposeRich"];
}

- (void) undoChanged: (id)sender
{
	[[NSUserDefaults standardUserDefaults] setInteger: [[undoPopup selectedItem] tag] forKey: @"MailUndoSendDelay"];
}

- (void) bccMyselfChanged: (id)sender
{
	[[NSUserDefaults standardUserDefaults] setBool: [bccMyselfBox state] == NSOnState forKey: @"MailBccMyself"];
	[self changed: @"MailBccMyself"];
}

- (void) quoteOriginalChanged: (id)sender
{
	[[NSUserDefaults standardUserDefaults] setBool: [quoteOriginalBox state] == NSOnState forKey: @"MailQuoteOriginal"];
	[self changed: @"MailQuoteOriginal"];
}

- (void) signatureAboveChanged: (id)sender
{
	[[NSUserDefaults standardUserDefaults] setBool: [sender state] == NSOnState forKey: @"MailSignatureAboveQuote"];
	[self changed: @"MailSignatureAboveQuote"];
}

- (void) sameFormatChanged: (id)sender
{
	[[NSUserDefaults standardUserDefaults] setBool: [sameFormatBox state] == NSOnState forKey: @"MailReplySameFormat"];
	[self changed: @"MailReplySameFormat"];
}

- (void) spellingChanged: (id)sender
{
	[[NSUserDefaults standardUserDefaults] setBool: [spellingBox state] == NSOnState forKey: @"MailCheckSpelling"];
	[self changed: @"MailCheckSpelling"];
}

@end
