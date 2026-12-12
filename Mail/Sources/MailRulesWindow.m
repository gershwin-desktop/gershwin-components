/* MailRulesWindow: the rules list and editor (see MailRulesWindow.h). */
#import "MailRulesWindow.h"
#import "MailAccount.h"
#import "MailStore.h"
#import "MailUtil.h"
#import "MailSieve.h"
#import "MailViews.h"
#import "AppearanceMetrics.h"
#include <dispatch/dispatch.h>

/* ---- the editor of one rule (modal) ---- */

@interface MailRuleEditor : NSObject
{
@public
	NSPanel *panel;
	NSPopUpButton *accountPop, *fieldPop, *actionPop, *mailboxPop, *colorPop;
	NSTextField *textField, *note;
	NSArray *accounts;
}
@end

@implementation MailRuleEditor

static NSTextField *
label(NSView *v, NSString *s, NSRect r)
{
	NSTextField *l = [[[NSTextField alloc] initWithFrame: r] autorelease];
	[l setStringValue: s];
	[l setEditable: NO];
	[l setSelectable: NO];
	[l setBezeled: NO];
	[l setDrawsBackground: NO];
	[l setFont: METRICS_FONT_SYSTEM_REGULAR_13];
	[l setAlignment: NSRightTextAlignment];
	[v addSubview: l];
	return l;
}

static NSPopUpButton *
popup(NSView *v, NSRect r, id target, SEL action)
{
	NSPopUpButton *p = [[[NSPopUpButton alloc] initWithFrame: r pullsDown: NO] autorelease];
	[p setTarget: target];
	[p setAction: action];
	[v addSubview: p];
	return p;
}

- (id) initWithAccounts: (NSArray *)a
{
	if ((self = [super init]) == nil)
		return nil;
	accounts = [a retain];
	/* rows of a label and its control on the desktop's metrics: 22 px rows 8 px apart, pop-ups 20 px high in them */
	const CGFloat side = METRICS_CONTENT_SIDE_MARGIN, lw = 90, cx = side + lw + METRICS_SPACE_8, cw = 320;
	const CGFloat W = cx + cw + side, rowH = METRICS_TEXT_INPUT_FIELD_HEIGHT, step = rowH + METRICS_SPACE_8;
	const CGFloat popY = (rowH - METRICS_BUTTON_HEIGHT) / 2, popH = METRICS_BUTTON_HEIGHT;
	const CGFloat H = METRICS_CONTENT_TOP_MARGIN + 5 * step + METRICS_SPACE_12 + 18 + METRICS_SPACE_12 + METRICS_BUTTON_HEIGHT +
	    METRICS_CONTENT_BOTTOM_MARGIN;
	NSRect v = [[NSScreen mainScreen] visibleFrame];
	panel = [[NSPanel alloc] initWithContentRect: NSMakeRect(floor(NSMidX(v) - W / 2), floor(NSMidY(v) - H / 2), W, H)
	    styleMask: NSTitledWindowMask backing: NSBackingStoreBuffered defer: NO];
	[panel setTitle: @"Rule"];
	[panel setHidesOnDeactivate: NO];
	NSView *cv = [panel contentView];
	CGFloat y = H - METRICS_CONTENT_TOP_MARGIN - rowH;
	label(cv, @"For mail to:", NSMakeRect(side, y + 2, lw, 18));
	accountPop = [popup(cv, NSMakeRect(cx, y + popY, cw, popH), self, @selector(accountChanged:)) retain];
	[accountPop addItemWithTitle: @"Every account"];
	NSEnumerator *e = [accounts objectEnumerator];
	MailAccount *acc;
	while ((acc = [e nextObject]) != nil) {
		[accountPop addItemWithTitle: [acc email]];
	}
	y -= step;
	label(cv, @"If:", NSMakeRect(side, y + 2, lw, 18));
	fieldPop = [popup(cv, NSMakeRect(cx, y + popY, 150, popH), nil, NULL) retain];
	[fieldPop addItemWithTitle: @"From"];
	[fieldPop addItemWithTitle: @"To or Cc"];
	[fieldPop addItemWithTitle: @"Subject"];
	[fieldPop addItemWithTitle: @"Any of these"];
	NSTextField *contains = label(cv, @"contains", NSMakeRect(cx + 150 + METRICS_SPACE_8, y + 2, 80, 18));
	[contains setAlignment: NSLeftTextAlignment];
	y -= step;
	textField = [[NSTextField alloc] initWithFrame: NSMakeRect(cx, y, cw, rowH)];
	[textField setFont: METRICS_FONT_SYSTEM_REGULAR_13];
	[cv addSubview: textField];
	y -= step;
	label(cv, @"Then:", NSMakeRect(side, y + 2, lw, 18));
	actionPop = [popup(cv, NSMakeRect(cx, y + popY, cw, popH), self, @selector(actionChanged:)) retain];
	[actionPop addItemWithTitle: @"Move to mailbox"];
	[actionPop addItemWithTitle: @"Mark as Read"];
	[actionPop addItemWithTitle: @"Flag"];
	[actionPop addItemWithTitle: @"Move to Trash"];
	[actionPop addItemWithTitle: @"Set the Color"];
	[actionPop addItemWithTitle: @"Copy to mailbox"];
	y -= step;
	mailboxPop = [popup(cv, NSMakeRect(cx, y + popY, cw, popH), nil, NULL) retain];
	/* in the same place: the color, for a rule that sets one */
	colorPop = [popup(cv, NSMakeRect(cx, y + popY, cw, popH), nil, NULL) retain];
	[colorPop addItemsWithTitles: MailMessageColorNames()];
	CGFloat by = METRICS_CONTENT_BOTTOM_MARGIN;
	note = [label(cv, @"", NSMakeRect(side, by + METRICS_BUTTON_HEIGHT + METRICS_SPACE_12, W - 2 * side, 18)) retain];
	[note setAlignment: NSLeftTextAlignment];
	[note setFont: METRICS_FONT_SYSTEM_REGULAR_11];
	[note setTextColor: [NSColor colorWithCalibratedRed: 0.75 green: 0.1 blue: 0.1 alpha: 1]];
	NSButton *ok = MailPushButton(@"OK", self, @selector(ok:));
	[ok setKeyEquivalent: @"\r"];
	NSButton *cancel = MailPushButton(@"Cancel", self, @selector(cancel:));
	[cancel setKeyEquivalent: @"\e"];
	MailPlaceButtons([NSArray arrayWithObjects: ok, cancel, nil], W - side, by);
	[cv addSubview: ok];
	[cv addSubview: cancel];
	return self;
}

- (void) dealloc
{
	[panel release]; [accountPop release]; [fieldPop release]; [actionPop release]; [mailboxPop release]; [colorPop release];
	[textField release]; [note release]; [accounts release];
	[super dealloc];
}

/* the mailboxes of the chosen account (a move needs one) */
- (void) accountChanged: (id)sender
{
	NSString *keep = [[mailboxPop selectedItem] representedObject];
	[mailboxPop removeAllItems];
	NSInteger i = [accountPop indexOfSelectedItem];
	if (i <= 0) {
		[mailboxPop addItemWithTitle: @"(choose one account to move or copy mail)"];
		[mailboxPop setEnabled: NO];
		return;
	}
	MailAccount *a = [accounts objectAtIndex: i - 1];
	NSEnumerator *e = [[[MailStore sharedStore] mailboxesForAccount: [a identifier]] objectEnumerator];
	MailMailbox *m;
	while ((m = [e nextObject]) != nil) {
		if (![m selectable] || [[m special] isEqualToString: @"inbox"])
			continue;
		[mailboxPop addItemWithTitle: [m displayName]];
		[[mailboxPop lastItem] setRepresentedObject: [m name]];
		if ([[m name] isEqualToString: keep])
			[mailboxPop selectItem: [mailboxPop lastItem]];
	}
	[self actionChanged: nil];
}

/* Move and Copy: a mailbox of the chosen account */
- (BOOL) actionTakesMailbox
{
	NSInteger a = [actionPop indexOfSelectedItem];
	return a == MailRuleMove || a == MailRuleCopy;
}

- (void) actionChanged: (id)sender
{
	BOOL colors = [actionPop indexOfSelectedItem] == MailRuleColor;
	[mailboxPop setEnabled: [self actionTakesMailbox] && [accountPop indexOfSelectedItem] > 0];
	[mailboxPop setHidden: colors];
	[colorPop setHidden: !colors];
}

- (void) ok: (id)s
{
	if ([[[textField stringValue] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] length] == 0) {
		[note setStringValue: @"Enter the text to look for."];
		return;
	}
	if ([self actionTakesMailbox] && ([accountPop indexOfSelectedItem] <= 0 ||
	    [[mailboxPop selectedItem] representedObject] == nil)) {
		[note setStringValue: [actionPop indexOfSelectedItem] == MailRuleCopy
		    ? @"Copying needs one account and one of its mailboxes." : @"Moving needs one account and one of its mailboxes."];
		return;
	}
	[NSApp stopModalWithCode: NSOKButton];
}

- (void) cancel: (id)s { [NSApp stopModalWithCode: NSCancelButton]; }

- (BOOL) runFor: (MailRule *)r
{
	NSUInteger ai = r->account ? [[accounts valueForKey: @"identifier"] indexOfObject: r->account] : NSNotFound;
	[accountPop selectItemAtIndex: ai == NSNotFound ? 0 : (NSInteger)ai + 1];
	[self accountChanged: nil];
	NSInteger mi = r->mailbox ? [mailboxPop indexOfItemWithRepresentedObject: r->mailbox] : -1;
	if (mi >= 0)
		[mailboxPop selectItemAtIndex: mi];
	[fieldPop selectItemAtIndex: r->field];
	[actionPop selectItemAtIndex: r->action];
	[colorPop selectItemAtIndex: r->color >= 1 && r->color <= [colorPop numberOfItems] ? r->color - 1 : 0];
	[textField setStringValue: r->text ? r->text : @""];
	[self actionChanged: nil];
	[NSApp activateIgnoringOtherApps: YES];
	[panel makeKeyAndOrderFront: nil];
	[panel makeFirstResponder: textField];
	[panel display];
	NSInteger rc = [NSApp runModalForWindow: panel];
	[panel orderOut: nil];
	if (rc != NSOKButton)
		return NO;
	NSInteger ac = [accountPop indexOfSelectedItem];
	ASSIGN(r->account, ac > 0 ? [[accounts objectAtIndex: ac - 1] identifier] : nil);
	r->field = (MailRuleField)[fieldPop indexOfSelectedItem];
	r->action = (MailRuleAction)[actionPop indexOfSelectedItem];
	ASSIGN(r->text, [[textField stringValue] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]]);
	r->color = r->action == MailRuleColor ? (int)[colorPop indexOfSelectedItem] + 1 : 0;
	ASSIGN(r->mailbox, [self actionTakesMailbox] ? [[mailboxPop selectedItem] representedObject] : nil);
	return YES;
}

@end

/* ---- the list ---- */

@implementation MailRulesWindow

- (id) initWithAccounts: (NSArray *)a
{
	if ((self = [super init]) == nil)
		return nil;
	accounts = [a retain];
	rules = [[NSMutableArray alloc] initWithArray: [MailRule loadRules]];
	/* what rules do above the list, Add, Edit and Remove under it on the left, Put on Server on the right */
	const CGFloat W = 560, H = 320, side = METRICS_CONTENT_SIDE_MARGIN;
	const CGFloat by = METRICS_CONTENT_BOTTOM_MARGIN, listY = by + METRICS_BUTTON_HEIGHT + METRICS_SPACE_12;
	const CGFloat hintY = H - METRICS_CONTENT_TOP_MARGIN - 18;
	NSRect v = [[NSScreen mainScreen] visibleFrame];
	panel = [[NSPanel alloc] initWithContentRect: NSMakeRect(floor(NSMidX(v) - W / 2), floor(NSMidY(v) - H / 2), W, H)
	    styleMask: NSTitledWindowMask | NSClosableWindowMask | NSResizableWindowMask backing: NSBackingStoreBuffered defer: NO];
	[panel setTitle: @"Rules"];
	[panel setReleasedWhenClosed: NO];
	[panel setHidesOnDeactivate: NO];
	[panel setMinSize: NSMakeSize(W, 220)];
	NSView *cv = [panel contentView];
	NSTextField *hint = [[[NSTextField alloc] initWithFrame: NSMakeRect(side, hintY, W - 2 * side, 18)] autorelease];
	[hint setStringValue: @"Rules apply to new mail as it arrives in an Inbox."];
	[hint setEditable: NO];
	[hint setSelectable: NO];
	[hint setBezeled: NO];
	[hint setDrawsBackground: NO];
	[hint setFont: METRICS_FONT_SYSTEM_REGULAR_11];
	[hint setTextColor: [NSColor colorWithCalibratedWhite: 0.45 alpha: 1]];
	[hint setAutoresizingMask: NSViewWidthSizable | NSViewMinYMargin];
	[cv addSubview: hint];
	NSScrollView *sv = [[[NSScrollView alloc] initWithFrame: NSMakeRect(side, listY, W - 2 * side,
	    hintY - METRICS_SPACE_8 - listY)] autorelease];
	[sv setHasVerticalScroller: YES];
	[sv setBorderType: NSBezelBorder];
	[sv setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
	table = [[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, [sv contentSize].width, [sv contentSize].height)];
	NSTableColumn *on = [[[NSTableColumn alloc] initWithIdentifier: @"on"] autorelease];
	[[on headerCell] setStringValue: @"On"];
	[on setWidth: 30];
	NSButtonCell *check = [[[NSButtonCell alloc] init] autorelease];
	[check setButtonType: NSSwitchButton];
	[check setTitle: @""];
	[on setDataCell: check];
	NSTableColumn *what = [[[NSTableColumn alloc] initWithIdentifier: @"rule"] autorelease];
	[[what headerCell] setStringValue: @"Rule"];
	[what setWidth: [sv contentSize].width - 36];
	[what setEditable: NO];
	[table addTableColumn: on];
	[table addTableColumn: what];
	[table setRowHeight: 22];
	[table setDataSource: (id)self];
	[table setDelegate: (id)self];
	[table setTarget: self];
	[table setDoubleAction: @selector(edit:)];
	[sv setDocumentView: table];
	[cv addSubview: sv];
	NSButton *add = MailPushButton(@"Add…", self, @selector(add:));
	NSButton *edit = MailPushButton(@"Edit…", self, @selector(edit:));
	NSButton *remove = MailPushButton(@"Remove", self, @selector(remove:));
	CGFloat x = side;
	NSButton *btns[3] = { add, edit, remove };
	unsigned i;
	for (i = 0; i < 3; i++) {
		[btns[i] setFrameOrigin: NSMakePoint(x, by)];
		[cv addSubview: btns[i]];
		x += NSWidth([btns[i] frame]) + METRICS_BUTTON_HORIZ_INTERSPACE;
	}
	editButton = [edit retain];
	removeButton = [remove retain];
	NSButton *srv = MailPushButton(@"Put on Server…", self, @selector(putOnServer:));
	MailPlaceButtons([NSArray arrayWithObject: srv], W - side, by);
	[srv setAutoresizingMask: NSViewMinXMargin];
	[srv setToolTip: @"Run these rules on the server too (Sieve), even while Mail is closed"];
	[cv addSubview: srv];
	return self;
}

- (void) dealloc
{
	[panel release]; [table release]; [editButton release]; [removeButton release]; [rules release]; [accounts release]; [paneView release];
	[super dealloc];
}

- (void) setAccounts: (NSArray *)a { ASSIGN(accounts, a); }

- (void) save
{
	if (![MailRule saveRules: rules])
		NSRunAlertPanel(@"Cannot Save the Rules", @"Rules.plist could not be written.", @"OK", nil, nil);
	[table reloadData];
	[self tableViewSelectionDidChange: nil];
}

- (NSView *) paneView
{
	if (paneView == nil) {
		paneView = [[panel contentView] retain];
		[panel setContentView: [[[NSView alloc] initWithFrame: [paneView frame]] autorelease]];
	}
	return paneView;
}

- (void) reload
{
	[rules setArray: [MailRule loadRules]];
	[table reloadData];
	[self tableViewSelectionDidChange: nil];
}

- (void) show
{
	[self reload];
	[NSApp activateIgnoringOtherApps: YES];
	[panel makeKeyAndOrderFront: nil];
	[panel display];
}

- (NSInteger) numberOfRowsInTableView: (NSTableView *)t { return (NSInteger)[rules count]; }

- (id) tableView: (NSTableView *)t objectValueForTableColumn: (NSTableColumn *)c row: (NSInteger)r
{
	if (r < 0 || r >= (NSInteger)[rules count])
		return nil;
	MailRule *rule = [rules objectAtIndex: r];
	if ([[c identifier] isEqual: @"on"])
		return [NSNumber numberWithBool: rule->enabled];
	NSString *who = @"";
	if (rule->account != nil && [accounts count] > 1)
		who = [NSString stringWithFormat: @"  (%@)", rule->account];
	return [[rule summary] stringByAppendingString: who];
}

/* the checkbox */
- (void) tableView: (NSTableView *)t setObjectValue: (id)v forTableColumn: (NSTableColumn *)c row: (NSInteger)r
{
	if (r < 0 || r >= (NSInteger)[rules count] || ![[c identifier] isEqual: @"on"])
		return;
	((MailRule *)[rules objectAtIndex: r])->enabled = [v boolValue];
	[self save];
}

- (void) tableViewSelectionDidChange: (NSNotification *)n
{
	BOOL any = [table selectedRow] >= 0;
	[editButton setEnabled: any];
	[removeButton setEnabled: any];
}

- (void) add: (id)sender
{
	MailRuleEditor *ed = [[[MailRuleEditor alloc] initWithAccounts: accounts] autorelease];
	MailRule *r = [[[MailRule alloc] init] autorelease];
	if ([ed runFor: r]) {
		[rules addObject: r];
		[self save];
	}
}

- (void) edit: (id)sender
{
	NSInteger i = [table selectedRow];
	if (i < 0 || i >= (NSInteger)[rules count])
		return;
	MailRuleEditor *ed = [[[MailRuleEditor alloc] initWithAccounts: accounts] autorelease];
	if ([ed runFor: [rules objectAtIndex: i]])
		[self save];
}

/* every account's rules and blocked senders as its Sieve script, over ManageSieve */
- (void) putOnServer: (id)sender
{
	if (NSRunAlertPanel(@"Put the Rules on the Server?", @"Each account's server will run these rules (and the blocked senders) "
	    "on new mail even while Mail is closed, as a Sieve script named mail that replaces the active one. Servers with "
	    "ManageSieve only (Dovecot, Fastmail; not Gmail or iCloud).", @"Put on Server", @"Cancel", nil) != NSAlertDefaultReturn)
		return;
	NSArray *rs = [[rules copy] autorelease];
	NSArray *blocked = [[MailStore sharedStore] blockedAddresses];
	NSArray *accs = [[accounts copy] autorelease];
	NSMutableArray *scripts = [NSMutableArray array];
	NSEnumerator *e = [accs objectEnumerator];
	MailAccount *a;
	while ((a = [e nextObject]) != nil) {
		NSString *trash = nil;
		NSEnumerator *me = [[[MailStore sharedStore] mailboxesForAccount: [a identifier]] objectEnumerator];
		MailMailbox *m;
		while ((m = [me nextObject]) != nil)
			if ([[m special] isEqualToString: @"trash"])
				trash = [m name];
		[scripts addObject: MailSieveScript(rs, [a identifier], blocked, trash)];
	}
	[scripts retain];
	[accs retain];
	dispatch_async(dispatch_get_global_queue(0, 0), ^{
		NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
		NSMutableArray *report = [NSMutableArray array];
		NSUInteger i;
		for (i = 0; i < [accs count]; i++) {
			NSString *err = nil;
			MailAccount *acc = [accs objectAtIndex: i];
			BOOL ok = MailSieveUpload(acc, [scripts objectAtIndex: i], &err);
			[report addObject: [NSString stringWithFormat: @"%@: %@", [acc email], ok ? @"on the server" : err]];
		}
		NSString *msg = [[report componentsJoinedByString: @"\n"] retain];
		MailRunOnMain(^{
			NSRunAlertPanel(@"Rules on the Server", @"%@", @"OK", nil, nil, msg);
			[msg release];
			[scripts release];
			[accs release];
		});
		[pool release];
	});
}

- (void) remove: (id)sender
{
	NSInteger i = [table selectedRow];
	if (i < 0 || i >= (NSInteger)[rules count])
		return;
	[rules removeObjectAtIndex: i];
	[table deselectAll: nil];
	[self save];
}

@end
