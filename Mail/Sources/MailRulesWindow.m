/* MailRulesWindow: the rules list and editor (see MailRulesWindow.h). */
#import "MailRulesWindow.h"
#import "MailAccount.h"
#import "MailStore.h"
#import "MailUtil.h"
#import "MailSieve.h"
#import "MailViews.h"
#import "MailPreferences.h"
#import "AppearanceMetrics.h"
#include <dispatch/dispatch.h>

/* ---- the editor of one rule (modal) ---- */

/* the editor's widths: labels on the left, the controls in a column right of them; a condition's line has its
 * field, its operator, its text, and - and + to take it away or add one under it */
#define ED_W 720.0
#define ED_LABEL_W 90.0
#define ED_FIELD_W 150.0
#define ED_OP_W 145.0
#define ED_PM_W 22.0
#define ED_MAX_CONDITIONS 8

/* laid out from the top, so lines can come and go under the ones above */
@interface MailRuleEditorView : NSView
@end

@implementation MailRuleEditorView
- (BOOL) isFlipped
{
	return YES;
}
@end

@interface MailRuleEditor : NSObject
{
@public
	NSPanel *panel;
	NSView *cv;
	NSPopUpButton *accountPop, *matchPop, *actionPop, *mailboxPop, *colorPop, *soundPop;
	NSTextField *forLabel, *ifLabel, *thenLabel, *note;
	NSButton *okButton, *cancelButton;
	NSMutableArray *conditionRows;	/* {Field, Operator, Text, Minus, Plus}: the views of each condition */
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

static NSButton *
small_button(NSView *v, NSString *title, id target, SEL action, NSString *tip)
{
	NSButton *b = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, ED_PM_W, METRICS_BUTTON_HEIGHT)] autorelease];
	[b setTitle: title];
	[b setBezelStyle: NSRoundedBezelStyle];
	[b setTarget: target];
	[b setAction: action];
	[b setToolTip: tip];
	[v addSubview: b];
	return b;
}

- (id) initWithAccounts: (NSArray *)a
{
	if ((self = [super init]) == nil)
		return nil;
	accounts = [a retain];
	conditionRows = [[NSMutableArray alloc] init];
	NSRect v = [[NSScreen mainScreen] visibleFrame];
	panel = [[NSPanel alloc] initWithContentRect: NSMakeRect(floor(NSMidX(v) - ED_W / 2), floor(NSMidY(v)), ED_W, 300)
	    styleMask: NSTitledWindowMask backing: NSBackingStoreBuffered defer: NO];
	[panel setTitle: NSLocalizedString(@"Rule", nil)];
	[panel setHidesOnDeactivate: NO];
	cv = [[MailRuleEditorView alloc] initWithFrame: NSMakeRect(0, 0, ED_W, 300)];
	[panel setContentView: cv];
	forLabel = [label(cv, NSLocalizedString(@"For mail to:", nil), NSZeroRect) retain];
	accountPop = [popup(cv, NSZeroRect, self, @selector(accountChanged:)) retain];
	[accountPop addItemWithTitle: NSLocalizedString(@"Every account", nil)];
	NSEnumerator *e = [accounts objectEnumerator];
	MailAccount *acc;
	while ((acc = [e nextObject]) != nil) {
		[accountPop addItemWithTitle: [acc email]];
	}
	ifLabel = [label(cv, NSLocalizedString(@"If:", nil), NSZeroRect) retain];
	matchPop = [popup(cv, NSZeroRect, nil, NULL) retain];
	[matchPop addItemWithTitle: NSLocalizedString(@"any of these conditions is met", nil)];
	[matchPop addItemWithTitle: NSLocalizedString(@"all of these conditions are met", nil)];
	thenLabel = [label(cv, NSLocalizedString(@"Then:", nil), NSZeroRect) retain];
	actionPop = [popup(cv, NSZeroRect, self, @selector(actionChanged:)) retain];
	[actionPop addItemWithTitle: NSLocalizedString(@"Move to mailbox", nil)];
	[actionPop addItemWithTitle: NSLocalizedString(@"Mark as Read", nil)];
	[actionPop addItemWithTitle: NSLocalizedString(@"Flag", nil)];
	[actionPop addItemWithTitle: NSLocalizedString(@"Move to Trash", nil)];
	[actionPop addItemWithTitle: NSLocalizedString(@"Set the Color", nil)];
	[actionPop addItemWithTitle: NSLocalizedString(@"Copy to mailbox", nil)];
	[actionPop addItemWithTitle: NSLocalizedString(@"Play a Sound", nil)];
	/* in one place, by the action: the mailbox, the color or the sound */
	mailboxPop = [popup(cv, NSZeroRect, nil, NULL) retain];
	colorPop = [popup(cv, NSZeroRect, nil, NULL) retain];
	[colorPop addItemsWithTitles: MailMessageColorNames()];
	soundPop = [popup(cv, NSZeroRect, self, @selector(soundChosen:)) retain];
	NSArray *sounds = MailSoundNames();
	if ([sounds count]) {
		[soundPop addItemsWithTitles: sounds];
	} else {
		[soundPop addItemWithTitle: NSLocalizedString(@"(no sounds installed)", nil)];
		[soundPop setEnabled: NO];
	}
	note = [label(cv, @"", NSZeroRect) retain];
	[note setAlignment: NSLeftTextAlignment];
	[note setFont: METRICS_FONT_SYSTEM_REGULAR_11];
	[note setTextColor: [NSColor colorWithCalibratedRed: 0.75 green: 0.1 blue: 0.1 alpha: 1]];
	okButton = [MailPushButton(@"OK", self, @selector(ok:)) retain];
	[okButton setKeyEquivalent: @"\r"];
	cancelButton = [MailPushButton(NSLocalizedString(@"Cancel", nil), self, @selector(cancel:)) retain];
	[cancelButton setKeyEquivalent: @"\e"];
	[cv addSubview: okButton];
	[cv addSubview: cancelButton];
	return self;
}

- (void) dealloc
{
	[panel release]; [cv release]; [accountPop release]; [matchPop release]; [actionPop release]; [mailboxPop release];
	[colorPop release]; [soundPop release]; [forLabel release]; [ifLabel release]; [thenLabel release]; [note release];
	[okButton release]; [cancelButton release]; [conditionRows release]; [accounts release];
	[super dealloc];
}

/* every line from the top on the desktop's metrics (22 px lines 8 px apart, pop-ups 20 px high in them); the panel
 * grows and shrinks with the conditions, its top staying where it is */
- (void) layout
{
	const CGFloat side = METRICS_CONTENT_SIDE_MARGIN, cx = side + ED_LABEL_W + METRICS_SPACE_8, cw = ED_W - side - cx;
	const CGFloat rowH = METRICS_TEXT_INPUT_FIELD_HEIGHT, step = rowH + METRICS_SPACE_8;
	const CGFloat popY = (rowH - METRICS_BUTTON_HEIGHT) / 2, popH = METRICS_BUTTON_HEIGHT;
	CGFloat y = METRICS_CONTENT_TOP_MARGIN;
	[forLabel setFrame: NSMakeRect(side, y + 2, ED_LABEL_W, 18)];
	[accountPop setFrame: NSMakeRect(cx, y + popY, cw, popH)];
	y += step;
	[ifLabel setFrame: NSMakeRect(side, y + 2, ED_LABEL_W, 18)];
	[matchPop setFrame: NSMakeRect(cx, y + popY, cw, popH)];
	/* with one condition there is nothing to choose between */
	[matchPop setEnabled: [conditionRows count] > 1];
	y += step;
	NSUInteger i;
	for (i = 0; i < [conditionRows count]; i++) {
		NSDictionary *r = [conditionRows objectAtIndex: i];
		CGFloat x = cx;
		[[r objectForKey: @"Field"] setFrame: NSMakeRect(x, y + popY, ED_FIELD_W, popH)];
		x += ED_FIELD_W + METRICS_SPACE_8;
		[[r objectForKey: @"Operator"] setFrame: NSMakeRect(x, y + popY, ED_OP_W, popH)];
		x += ED_OP_W + METRICS_SPACE_8;
		CGFloat tw = ED_W - side - 2 * ED_PM_W - 2 * 4 - x;
		[[r objectForKey: @"Text"] setFrame: NSMakeRect(x, y, tw, rowH)];
		x += tw + 4;
		[[r objectForKey: @"Minus"] setFrame: NSMakeRect(x, y + popY, ED_PM_W, popH)];
		[[r objectForKey: @"Minus"] setEnabled: [conditionRows count] > 1];
		[[r objectForKey: @"Minus"] setTag: i];
		x += ED_PM_W + 4;
		[[r objectForKey: @"Plus"] setFrame: NSMakeRect(x, y + popY, ED_PM_W, popH)];
		[[r objectForKey: @"Plus"] setEnabled: [conditionRows count] < ED_MAX_CONDITIONS];
		[[r objectForKey: @"Plus"] setTag: i];
		y += step;
	}
	y += METRICS_SPACE_8;
	[thenLabel setFrame: NSMakeRect(side, y + 2, ED_LABEL_W, 18)];
	[actionPop setFrame: NSMakeRect(cx, y + popY, cw, popH)];
	y += step;
	[mailboxPop setFrame: NSMakeRect(cx, y + popY, cw, popH)];
	[colorPop setFrame: NSMakeRect(cx, y + popY, cw, popH)];
	[soundPop setFrame: NSMakeRect(cx, y + popY, cw, popH)];
	y += rowH + METRICS_SPACE_12;
	[note setFrame: NSMakeRect(side, y, ED_W - 2 * side, 18)];
	y += 18 + METRICS_SPACE_12;
	CGFloat H = y + METRICS_BUTTON_HEIGHT + METRICS_CONTENT_BOTTOM_MARGIN;
	NSRect f = [panel frame];
	NSRect content = [panel contentRectForFrameRect: f];
	content.origin.y = NSMaxY(content) - H;
	content.size.height = H;
	[panel setFrame: [panel frameRectForContentRect: content] display: YES];
	[cv setFrame: NSMakeRect(0, 0, ED_W, H)];
	MailPlaceButtons([NSArray arrayWithObjects: okButton, cancelButton, nil], ED_W - side, y);
	[cv setNeedsDisplay: YES];
}

/* a condition's line under the one at index (at the end for NSNotFound) */
- (void) addCondition: (NSDictionary *)c after: (NSUInteger)index
{
	NSPopUpButton *field = popup(cv, NSZeroRect, nil, NULL);
	[field addItemsWithTitles: MailRuleFieldNames()];
	[field selectItemAtIndex: c ? [[c objectForKey: @"Field"] intValue] : MailRuleFrom];
	NSPopUpButton *op = popup(cv, NSZeroRect, nil, NULL);
	[op addItemsWithTitles: MailRuleOperatorNames()];
	[op selectItemAtIndex: c ? [[c objectForKey: @"Operator"] intValue] : MailRuleContains];
	NSTextField *text = [[[NSTextField alloc] initWithFrame: NSZeroRect] autorelease];
	[text setFont: METRICS_FONT_SYSTEM_REGULAR_13];
	[text setStringValue: c ? [c objectForKey: @"Text"] : @""];
	[cv addSubview: text];
	NSButton *minus = small_button(cv, @"-", self, @selector(removeCondition:), NSLocalizedString(@"Remove this condition", nil));
	NSButton *plus = small_button(cv, @"+", self, @selector(addConditionBelow:), NSLocalizedString(@"Add a condition", nil));
	NSDictionary *row = [NSDictionary dictionaryWithObjectsAndKeys: field, @"Field", op, @"Operator", text, @"Text",
	    minus, NSLocalizedString(@"Minus", nil), plus, NSLocalizedString(@"Plus", nil), nil];
	if (index == NSNotFound || index >= [conditionRows count]) {
		[conditionRows addObject: row];
	} else {
		[conditionRows insertObject: row atIndex: index + 1];
	}
	/* Tab goes through the texts in order */
	NSUInteger k;
	for (k = 0; k + 1 < [conditionRows count]; k++) {
		[[[conditionRows objectAtIndex: k] objectForKey: @"Text"] setNextKeyView:
		    [[conditionRows objectAtIndex: k + 1] objectForKey: @"Text"]];
	}
}

- (void) addConditionBelow: (id)sender
{
	if ([conditionRows count] >= ED_MAX_CONDITIONS) {
		return;
	}
	[self addCondition: nil after: (NSUInteger)[sender tag]];
	[self layout];
	[panel makeFirstResponder: [[conditionRows objectAtIndex: [sender tag] + 1] objectForKey: @"Text"]];
}

- (void) removeCondition: (id)sender
{
	NSInteger i = [sender tag];
	if ([conditionRows count] <= 1 || i < 0 || (NSUInteger)i >= [conditionRows count]) {
		return;
	}
	NSDictionary *r = [conditionRows objectAtIndex: i];
	NSEnumerator *e = [r objectEnumerator];
	NSView *view;
	while ((view = [e nextObject]) != nil) {
		[view removeFromSuperview];
	}
	[conditionRows removeObjectAtIndex: i];
	[self layout];
}

/* the mailboxes of the chosen account (a move needs one) */
- (void) accountChanged: (id)sender
{
	NSString *keep = [[mailboxPop selectedItem] representedObject];
	[mailboxPop removeAllItems];
	NSInteger i = [accountPop indexOfSelectedItem];
	if (i <= 0) {
		[mailboxPop addItemWithTitle: NSLocalizedString(@"(choose one account to move or copy mail)", nil)];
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
	NSInteger a = [actionPop indexOfSelectedItem];
	[mailboxPop setEnabled: [self actionTakesMailbox] && [accountPop indexOfSelectedItem] > 0];
	[mailboxPop setHidden: a == MailRuleColor || a == MailRuleSound];
	[colorPop setHidden: a != MailRuleColor];
	[soundPop setHidden: a != MailRuleSound];
}

/* a sound is heard as it is chosen, as the sound pop-ups of the time did */
- (void) soundChosen: (id)sender
{
	MailPlaySoundNamed([soundPop titleOfSelectedItem]);
}

- (void) ok: (id)s
{
	NSEnumerator *e = [conditionRows objectEnumerator];
	NSDictionary *r;
	while ((r = [e nextObject]) != nil) {
		if ([[[[r objectForKey: @"Text"] stringValue] stringByTrimmingCharactersInSet:
		    [NSCharacterSet whitespaceCharacterSet]] length] == 0) {
			[note setStringValue: NSLocalizedString(@"Enter the text each condition looks for.", nil)];
			[panel makeFirstResponder: [r objectForKey: @"Text"]];
			return;
		}
	}
	if ([self actionTakesMailbox] && ([accountPop indexOfSelectedItem] <= 0 ||
	    [[mailboxPop selectedItem] representedObject] == nil)) {
		[note setStringValue: [actionPop indexOfSelectedItem] == MailRuleCopy
		    ? NSLocalizedString(@"Copying needs one account and one of its mailboxes.", nil) : NSLocalizedString(@"Moving needs one account and one of its mailboxes.", nil)];
		return;
	}
	if ([actionPop indexOfSelectedItem] == MailRuleSound && ![soundPop isEnabled]) {
		[note setStringValue: NSLocalizedString(@"There are no sounds to play.", nil)];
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
	NSEnumerator *ce = [r->conditions objectEnumerator];
	NSDictionary *c;
	while ((c = [ce nextObject]) != nil) {
		[self addCondition: c after: NSNotFound];
	}
	if ([conditionRows count] == 0) {
		[self addCondition: nil after: NSNotFound];
	}
	[matchPop selectItemAtIndex: r->matchAll ? 1 : 0];
	[actionPop selectItemAtIndex: r->action];
	[colorPop selectItemAtIndex: r->color >= 1 && r->color <= [colorPop numberOfItems] ? r->color - 1 : 0];
	if (r->sound != nil && [soundPop itemWithTitle: r->sound] != nil) {
		[soundPop selectItemWithTitle: r->sound];
	}
	[self actionChanged: nil];
	[self layout];
	[panel center];
	[NSApp activateIgnoringOtherApps: YES];
	[panel makeKeyAndOrderFront: nil];
	[panel makeFirstResponder: [[conditionRows objectAtIndex: 0] objectForKey: @"Text"]];
	[panel display];
	NSInteger rc = [NSApp runModalForWindow: panel];
	[panel orderOut: nil];
	if (rc != NSOKButton)
		return NO;
	NSInteger ac = [accountPop indexOfSelectedItem];
	ASSIGN(r->account, ac > 0 ? [[accounts objectAtIndex: ac - 1] identifier] : nil);
	NSMutableArray *conds = [NSMutableArray array];
	NSEnumerator *re = [conditionRows objectEnumerator];
	NSDictionary *row;
	while ((row = [re nextObject]) != nil) {
		[conds addObject: MailRuleCondition((MailRuleField)[[row objectForKey: @"Field"] indexOfSelectedItem],
		    (MailRuleOperator)[[row objectForKey: @"Operator"] indexOfSelectedItem],
		    [[[row objectForKey: @"Text"] stringValue] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]])];
	}
	ASSIGN(r->conditions, conds);
	r->matchAll = [matchPop indexOfSelectedItem] == 1;
	r->action = (MailRuleAction)[actionPop indexOfSelectedItem];
	r->color = r->action == MailRuleColor ? (int)[colorPop indexOfSelectedItem] + 1 : 0;
	ASSIGN(r->sound, r->action == MailRuleSound ? [soundPop titleOfSelectedItem] : nil);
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
	[panel setTitle: NSLocalizedString(@"Rules", nil)];
	[panel setReleasedWhenClosed: NO];
	[panel setHidesOnDeactivate: NO];
	[panel setMinSize: NSMakeSize(W, 220)];
	NSView *cv = [panel contentView];
	NSTextField *hint = [[[NSTextField alloc] initWithFrame: NSMakeRect(side, hintY, W - 2 * side, 18)] autorelease];
	[hint setStringValue: NSLocalizedString(@"Rules apply to new mail as it arrives in an Inbox.", nil)];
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
	[[on headerCell] setStringValue: NSLocalizedString(@"On", nil)];
	[on setWidth: 30];
	NSButtonCell *check = [[[NSButtonCell alloc] init] autorelease];
	[check setButtonType: NSSwitchButton];
	[check setTitle: @""];
	[on setDataCell: check];
	NSTableColumn *what = [[[NSTableColumn alloc] initWithIdentifier: @"rule"] autorelease];
	[[what headerCell] setStringValue: NSLocalizedString(@"Rule", nil)];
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
	NSButton *add = MailPushButton(NSLocalizedString(@"Add…", nil), self, @selector(add:));
	NSButton *edit = MailPushButton(NSLocalizedString(@"Edit…", nil), self, @selector(edit:));
	NSButton *remove = MailPushButton(NSLocalizedString(@"Remove", nil), self, @selector(remove:));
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
	NSButton *srv = MailPushButton(NSLocalizedString(@"Put on Server…", nil), self, @selector(putOnServer:));
	MailPlaceButtons([NSArray arrayWithObject: srv], W - side, by);
	[srv setAutoresizingMask: NSViewMinXMargin];
	[srv setToolTip: NSLocalizedString(@"Run these rules on the server too (Sieve), even while Mail is closed", nil)];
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
		NSRunAlertPanel(NSLocalizedString(@"Cannot Save the Rules", nil), NSLocalizedString(@"Rules.plist could not be written.", nil), @"OK", nil, nil);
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

- (void) addRuleLike: (MailRule *)r
{
	if (r == nil) {
		return;
	}
	[self reload];
	MailRuleEditor *ed = [[[MailRuleEditor alloc] initWithAccounts: accounts] autorelease];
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
	if (NSRunAlertPanel(NSLocalizedString(@"Put the Rules on the Server?", nil), NSLocalizedString(@"Each account's server will run these rules (and the blocked senders) on new mail even while Mail is closed, as a Sieve script named mail that replaces the active one. Servers with ManageSieve only (Dovecot, Fastmail; not Gmail or iCloud).", nil), NSLocalizedString(@"Put on Server", nil), NSLocalizedString(@"Cancel", nil), nil) != NSAlertDefaultReturn) {
		return;
	}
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
			[report addObject: [NSString stringWithFormat: @"%@: %@", [acc email], ok ? NSLocalizedString(@"on the server", nil) : err]];
		}
		NSString *msg = [[report componentsJoinedByString: @"\n"] retain];
		MailRunOnMain(^{
			NSRunAlertPanel(NSLocalizedString(@"Rules on the Server", nil), @"%@", @"OK", nil, nil, msg);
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
