/* MailCompose: the compose window (see MailCompose.h). */
#import "MailCompose.h"
#import "MailContacts.h"
#import <AddressBook/AddressBook.h>
#import "MailViews.h"
#import "MailUtil.h"
#import "MailRichText.h"
#import "MailOutbox.h"
#import "MailSpell.h"
#import "AppearanceMetrics.h"
#include <ctype.h>
#include <math.h>
#include <strings.h>

static NSMutableSet *open_windows;	/* each compose window keeps itself alive until closed */

static NSTextField *
label(NSView *parent, NSString *s, NSRect r)
{
	NSTextField *l = [[[NSTextField alloc] initWithFrame: r] autorelease];
	[l setStringValue: s];
	[l setEditable: NO];
	[l setSelectable: NO];
	[l setBezeled: NO];
	[l setDrawsBackground: NO];
	[l setAlignment: NSRightTextAlignment];
	[l setFont: METRICS_FONT_SYSTEM_REGULAR_13];
	[l setAutoresizingMask: NSViewMinYMargin];
	[parent addSubview: l];
	return l;
}

static NSTextField *
field(NSView *parent, NSRect r)
{
	NSTextField *f = [[[NSTextField alloc] initWithFrame: r] autorelease];
	[f setFont: METRICS_FONT_SYSTEM_REGULAR_13];
	[f setAutoresizingMask: NSViewWidthSizable | NSViewMinYMargin];
	[parent addSubview: f];
	return f;
}

/* a hairline under each header row */
@interface MailRuleView : NSView
@end
@implementation MailRuleView
- (void) drawRect: (NSRect)r { [[NSColor colorWithCalibratedWhite: 0.70 alpha: 1] set]; NSRectFill([self bounds]); }
@end

static NSView *
rule(NSView *parent, CGFloat y, CGFloat width)
{
	MailRuleView *v = [[[MailRuleView alloc] initWithFrame: NSMakeRect(0, y, width, 1)] autorelease];
	[v setAutoresizingMask: NSViewWidthSizable | NSViewMinYMargin];
	[parent addSubview: v];
	return v;
}

static NSString *
strip_prefix(NSString *subject, NSString *prefix)
{
	NSString *s = subject ? subject : @"";
	NSString *t = [s stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
	if ([[t lowercaseString] hasPrefix: [prefix lowercaseString]])
		return t;
	return [NSString stringWithFormat: @"%@ %@", prefix, t];
}

static NSString *
quote(NSString *body)
{
	NSMutableArray *out = [NSMutableArray array];
	NSEnumerator *e = [[body componentsSeparatedByString: @"\n"] objectEnumerator];
	NSString *l;
	while ((l = [e nextObject]) != nil)
		[out addObject: [l hasPrefix: @">"] ? [@">" stringByAppendingString: l] : [@"> " stringByAppendingString: l]];
	return [out componentsJoinedByString: @"\n"];
}

/* the body: files dropped on it are attached (not pasted in as their paths) */
@implementation MailBodyView
- (void) setFileTarget: (id)t { fileTarget = t; }

/* Format > Bold, Italic, Bigger and Smaller come here (the menu sends them along the responder chain), so that
 * plain text can refuse them: the font manager, their usual target, enables them for any text */
- (void) addFontTrait: (id)sender { [[NSFontManager sharedFontManager] addFontTrait: sender]; }
- (void) modifyFont: (id)sender { [[NSFontManager sharedFontManager] modifyFont: sender]; }

- (BOOL) validateMenuItem: (NSMenuItem *)item
{
	SEL a = [item action];
	if (![self isRichText] && (a == @selector(addFontTrait:) || a == @selector(modifyFont:) || a == @selector(underline:) ||
	    a == @selector(alignLeft:) || a == @selector(alignCenter:) || a == @selector(alignJustified:) ||
	    a == @selector(alignRight:))) {
		return NO;	/* plain text has no formatting to change: it goes out as it is typed */
	}
	if (a == @selector(addFontTrait:) || a == @selector(modifyFont:)) {
		return [self isEditable];
	}
	return [super validateMenuItem: item];
}

- (void) dealloc
{
	[NSObject cancelPreviousPerformRequestsWithTarget: self];
	[misspelled release];
	[super dealloc];
}

/* ---- spelling (MailSpell) ---- */

- (void) checkSpellingSoon
{
	[NSObject cancelPreviousPerformRequestsWithTarget: self selector: @selector(checkSpelling) object: nil];
	[self performSelector: @selector(checkSpelling) withObject: nil afterDelay: 0.6];
}

- (void) checkSpelling
{
	MailSpell *sp = [MailSpell shared];
	NSLayoutManager *lm = [self layoutManager];
	NSUInteger n = [[self textStorage] length];
	BOOL temp = [lm respondsToSelector: @selector(addTemporaryAttribute:value:forCharacterRange:)];
	if (sp == nil || !temp)
		return;
	[lm removeTemporaryAttribute: NSUnderlineStyleAttributeName forCharacterRange: NSMakeRange(0, n)];
	[lm removeTemporaryAttribute: NSUnderlineColorAttributeName forCharacterRange: NSMakeRange(0, n)];
	/* Preferences > Composing can turn the underlining off (MailCheckSpelling) */
	NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
	if ([ud objectForKey: @"MailCheckSpelling"] != nil && ![ud boolForKey: @"MailCheckSpelling"]) {
		ASSIGN(misspelled, [NSArray array]);
		[self setNeedsDisplay: YES];
		return;
	}
	NSArray *bad = [sp misspellingsIn: [self string]];
	NSRange sel = [self selectedRange];
	NSEnumerator *e = [bad objectEnumerator];
	NSValue *v;
	NSMutableArray *kept = [NSMutableArray array];
	while ((v = [e nextObject]) != nil) {
		NSRange r = [v rangeValue];
		if (sel.length == 0 && sel.location == NSMaxRange(r))
			continue;	/* the word being typed */
		[lm addTemporaryAttribute: NSUnderlineStyleAttributeName value: [NSNumber numberWithInt: NSUnderlineStyleSingle] forCharacterRange: r];
		[lm addTemporaryAttribute: NSUnderlineColorAttributeName value: [NSColor redColor] forCharacterRange: r];
		[kept addObject: v];
	}
	ASSIGN(misspelled, kept);
	[self setNeedsDisplay: YES];
}

- (NSRange) misspellingAt: (NSUInteger)i
{
	NSEnumerator *e = [misspelled objectEnumerator];
	NSValue *v;
	while ((v = [e nextObject]) != nil)
		if (NSLocationInRange(i, [v rangeValue]))
			return [v rangeValue];
	return NSMakeRange(NSNotFound, 0);
}

- (void) replaceMisspelling: (NSMenuItem *)it
{
	NSRange r = NSRangeFromString([[it representedObject] objectAtIndex: 0]);
	NSString *with = [[it representedObject] objectAtIndex: 1];
	if (NSMaxRange(r) <= [[self textStorage] length] && [self shouldChangeTextInRange: r replacementString: with]) {
		[[self textStorage] replaceCharactersInRange: r withString: with];
		[self didChangeText];
	}
	[self checkSpelling];
}

- (void) learnSpelling: (NSMenuItem *)it
{
	[[MailSpell shared] learn: [it representedObject]];
	[self checkSpelling];
}

/* a right-click on an underlined word: its suggestions and Learn Spelling, then the usual items */
- (NSMenu *) menuForEvent: (NSEvent *)ev
{
	NSMenu *base = [super menuForEvent: ev];
	NSPoint p = [self convertPoint: [ev locationInWindow] fromView: nil];
	NSUInteger i = [self characterIndexForPoint: [[self window] convertBaseToScreen: [ev locationInWindow]]];
	(void)p;
	NSRange r = [self misspellingAt: i];
	if (r.location == NSNotFound)
		return base;
	NSString *word = [[self string] substringWithRange: r];
	NSMenu *m = [[[NSMenu alloc] initWithTitle: @""] autorelease];
	NSArray *sug = [[MailSpell shared] suggestionsFor: word];
	NSEnumerator *e = [sug objectEnumerator];
	NSString *sg;
	while ((sg = [e nextObject]) != nil) {
		NSMenuItem *it = (NSMenuItem *)[m addItemWithTitle: sg action: @selector(replaceMisspelling:) keyEquivalent: @""];
		[it setTarget: self];
		[it setRepresentedObject: [NSArray arrayWithObjects: NSStringFromRange(r), sg, nil]];
	}
	if ([sug count] == 0)
		[[m addItemWithTitle: NSLocalizedString(@"No Guesses Found", nil) action: NULL keyEquivalent: @""] setEnabled: NO];
	[m addItem: [NSMenuItem separatorItem]];
	NSMenuItem *learn = (NSMenuItem *)[m addItemWithTitle: [NSString stringWithFormat: NSLocalizedString(@"Learn “%@”", nil), word]
	    action: @selector(learnSpelling:) keyEquivalent: @""];
	[learn setTarget: self];
	[learn setRepresentedObject: word];
	if (base != nil && [base numberOfItems] > 0) {
		[m addItem: [NSMenuItem separatorItem]];
		NSArray *items = [[[base itemArray] copy] autorelease];
		NSEnumerator *be = [items objectEnumerator];
		NSMenuItem *bi;
		while ((bi = [be nextObject]) != nil) {
			[base removeItem: bi];
			[m addItem: bi];
		}
	}
	return m;
}
- (NSDragOperation) draggingEntered: (id <NSDraggingInfo>)info
{
	if ([[[info draggingPasteboard] types] containsObject: NSFilenamesPboardType])
		return NSDragOperationCopy;
	return [super draggingEntered: info];
}
- (NSDragOperation) draggingUpdated: (id <NSDraggingInfo>)info
{
	if ([[[info draggingPasteboard] types] containsObject: NSFilenamesPboardType])
		return NSDragOperationCopy;
	return [super draggingUpdated: info];
}
- (BOOL) performDragOperation: (id <NSDraggingInfo>)info
{
	NSArray *files = [[info draggingPasteboard] propertyListForType: NSFilenamesPboardType];
	if ([files count] && [fileTarget respondsToSelector: @selector(attachPaths:)]) {
		[fileTarget attachPaths: files];
		return YES;
	}
	return [super performDragOperation: info];
}
@end

@implementation MailCompose

- (id) initWithSessions: (NSArray *)all session: (MailSession *)s
{
	if ((self = [super init]) == nil)
		return nil;
	sessions = [all retain];
	session = [(s ? s : [all objectAtIndex: 0]) retain];
	if (open_windows == nil)
		open_windows = [[NSMutableSet alloc] init];
	[open_windows addObject: self];

	static int cascade;
	NSRect fr = NSMakeRect(220 + cascade * 24, 120 + (8 - cascade) * 24, 640, 560);
	cascade = (cascade + 1) % 8;
	window = [[MailKeyOrderWindow alloc] initWithContentRect: fr
	    styleMask: NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask | NSResizableWindowMask
	    backing: NSBackingStoreBuffered defer: NO];
	[window setReleasedWhenClosed: NO];
	[window setTitle: NSLocalizedString(@"New Message", nil)];
	[window setDelegate: self];
	[window setMinSize: NSMakeSize(420, 300)];
	NSView *cv = [window contentView];
	CGFloat W = NSWidth([cv bounds]), H = NSHeight([cv bounds]);
	const CGFloat fh = METRICS_TEXT_INPUT_FIELD_HEIGHT, step = fh + METRICS_SPACE_8;
	const CGFloat lx = METRICS_SPACE_12, lw = 64, fx = lx + lw + METRICS_SPACE_8, rm = METRICS_SPACE_12;

	/* the toolbar, as the viewer's: Send on the left, where the eye starts, then Attach | Fonts, Colors |
	 * Save As Draft. Set before the fields are laid out, which take what it leaves of the window. */
	sendButton = [MailToolButton(@"send", NSLocalizedString(@"Send this message", nil), self, @selector(send:)) retain];
	MailSetToolShortcut(sendButton, 0, @"send:", nil);
	/* Attach and Address, then Fonts and Colors: touching segments; the tag is the tool of the first one */
	attachButton = [MailToolGroup([NSArray arrayWithObjects: @"attach", @"address", nil],
	    [NSArray arrayWithObjects: NSLocalizedString(@"Attach a file", nil), NSLocalizedString(@"Show the address book, to add people to the message", nil), nil], self, @selector(composeTool:)) retain];
	[attachButton setTag: 0];
	MailSetToolShortcut(attachButton, 0, @"attachFile:", nil);
	MailSetToolShortcut(attachButton, 1, @"showAddressPanel:", nil);
	[attachButton setRefusesFirstResponder: YES];
	/* (a new name: the toolbar of one item per tool, with labels, is not brought back from the defaults) */
	NSToolbar *tb = [[[NSToolbar alloc] initWithIdentifier: @"MailComposeTools"] autorelease];
	[tb setAllowsUserCustomization: NO];
	[tb setAutosavesConfiguration: YES];
	if ([[NSUserDefaults standardUserDefaults] objectForKey: @"NSToolbar Config MailComposeTools"] == nil) {
		[tb setDisplayMode: NSToolbarDisplayModeIconOnly];
	}
	[tb setDelegate: (id)self];
	[window setToolbar: tb];
	W = NSWidth([cv bounds]);
	H = NSHeight([cv bounds]);
	attachments = [[NSMutableArray alloc] init];
	lastLengths = [[NSMutableDictionary alloc] init];

	/* the headers: a label and a field per row on the window's gray, the body under a hairline. Laid out all
	 * shown; -layoutHeaderRows closes the gaps of the rows hidden (Bcc, Reply-To) */
	CGFloat y = H - METRICS_SPACE_12 - fh;
	headerRows = [[NSMutableArray alloc] init];
	NSTextField *l = label(cv, NSLocalizedString(@"To:", nil), NSMakeRect(lx, y + 2, lw, 18));
	toField = [field(cv, NSMakeRect(fx, y, W - fx - rm, fh)) retain];
	[self addHeaderRow: [NSArray arrayWithObjects: toField, l, nil] y: y];
	y -= step;
	l = label(cv, NSLocalizedString(@"Cc:", nil), NSMakeRect(lx, y + 2, lw, 18));
	ccField = [field(cv, NSMakeRect(fx, y, W - fx - rm, fh)) retain];
	[self addHeaderRow: [NSArray arrayWithObjects: ccField, l, nil] y: y];
	y -= step;
	bccLabel = [label(cv, NSLocalizedString(@"Bcc:", nil), NSMakeRect(lx, y + 2, lw, 18)) retain];
	bccField = [field(cv, NSMakeRect(fx, y, W - fx - rm, fh)) retain];
	[self addHeaderRow: [NSArray arrayWithObjects: bccField, bccLabel, nil] y: y];
	y -= step;
	replyToLabel = [label(cv, NSLocalizedString(@"Reply-To:", nil), NSMakeRect(lx, y + 2, lw, 18)) retain];
	replyToField = [field(cv, NSMakeRect(fx, y, W - fx - rm, fh)) retain];
	[self addHeaderRow: [NSArray arrayWithObjects: replyToField, replyToLabel, nil] y: y];
	y -= step;
	l = label(cv, NSLocalizedString(@"Subject:", nil), NSMakeRect(lx, y + 2, lw, 18));
	subjectField = [field(cv, NSMakeRect(fx, y, W - fx - rm, fh)) retain];
	/* Priority: on the right of the same row while shown, Subject taking what is left */
	const CGFloat prioW = 150, prioLabelW = 70;	/* as Signature under it, so the two line up */
	priorityLabel = [label(cv, NSLocalizedString(@"Priority:", nil), NSMakeRect(W - rm - prioW - METRICS_SPACE_8 - prioLabelW, y + 2, prioLabelW, 18)) retain];
	[priorityLabel setAutoresizingMask: NSViewMinYMargin | NSViewMinXMargin];
	priorityPopup = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(W - rm - prioW, y + (fh - METRICS_BUTTON_HEIGHT) / 2,
	    prioW, METRICS_BUTTON_HEIGHT) pullsDown: NO];
	[priorityPopup addItemsWithTitles: [NSArray arrayWithObjects: NSLocalizedString(@"Low", nil), NSLocalizedString(@"Normal", nil), NSLocalizedString(@"High", nil), nil]];
	[[priorityPopup itemAtIndex: 0] setTag: MailPriorityLow];
	[[priorityPopup itemAtIndex: 1] setTag: MailPriorityNormal];
	[[priorityPopup itemAtIndex: 2] setTag: MailPriorityHigh];
	[priorityPopup selectItemAtIndex: 1];
	[priorityPopup setTarget: self];
	[priorityPopup setAction: @selector(priorityChanged:)];
	[priorityPopup setAutoresizingMask: NSViewMinYMargin | NSViewMinXMargin];
	[priorityPopup setRefusesFirstResponder: YES];
	[cv addSubview: priorityPopup];
	[self addHeaderRow: [NSArray arrayWithObjects: subjectField, l, priorityLabel, priorityPopup, nil] y: y];
	y -= step;
	l = label(cv, NSLocalizedString(@"From:", nil), NSMakeRect(lx, y + 2, lw, 18));
	/* Signature: on the right of the same row, From taking what is left */
	const CGFloat sigW = 150, sigLabelW = 70;
	fromPopup = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(fx, y + (fh - METRICS_BUTTON_HEIGHT) / 2,
	    W - fx - rm - sigW - sigLabelW - METRICS_SPACE_8 * 2, METRICS_BUTTON_HEIGHT) pullsDown: NO];
	NSEnumerator *e = [sessions objectEnumerator];
	MailSession *ss;
	/* every account's addresses, its aliases after it; the account's own address chosen */
	while ((ss = [e nextObject]) != nil) {
		NSEnumerator *ae = [[[ss account] fromAddresses] objectEnumerator];
		NSString *addr;
		BOOL firstOfAccount = YES;
		while ((addr = [ae nextObject]) != nil) {
			[fromPopup addItemWithTitle: addr];
			[[fromPopup lastItem] setRepresentedObject: [NSArray arrayWithObjects: ss, addr, nil]];
			if (ss == session && firstOfAccount)
				[fromPopup selectItem: [fromPopup lastItem]];
			firstOfAccount = NO;
		}
	}
	[fromPopup setTarget: self];
	[fromPopup setAction: @selector(fromChanged:)];
	[fromPopup setAutoresizingMask: NSViewMinYMargin | NSViewWidthSizable];
	[cv addSubview: fromPopup];
	signatureLabel = [label(cv, NSLocalizedString(@"Signature:", nil), NSMakeRect(W - rm - sigW - METRICS_SPACE_8 - sigLabelW, y + 2, sigLabelW, 18)) retain];
	[signatureLabel setAutoresizingMask: NSViewMinYMargin | NSViewMinXMargin];
	signaturePopup = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(W - rm - sigW, y + (fh - METRICS_BUTTON_HEIGHT) / 2,
	    sigW, METRICS_BUTTON_HEIGHT) pullsDown: NO];
	[signaturePopup setTarget: self];
	[signaturePopup setAction: @selector(signatureChanged:)];
	[signaturePopup setAutoresizingMask: NSViewMinYMargin | NSViewMinXMargin];
	[signaturePopup setRefusesFirstResponder: YES];
	[cv addSubview: signaturePopup];
	[self fillSignatures];
	[self addHeaderRow: [NSArray arrayWithObjects: fromPopup, l, signatureLabel, signaturePopup, nil] y: y];
	y -= METRICS_SPACE_12;
	headerRule = [rule(cv, y, W) retain];

	/* the attached files, a strip between the headers and the body (hidden while there are none) */
	attachBar = [[NSView alloc] initWithFrame: NSMakeRect(0, y, W, 0)];
	[attachBar setAutoresizingMask: NSViewWidthSizable | NSViewMinYMargin];
	[cv addSubview: attachBar];

	NSScrollView *sv = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, W, y)] autorelease];
	bodyScroll = [sv retain];
	[sv setHasVerticalScroller: YES];
	[sv setAutohidesScrollers: YES];
	[sv setBorderType: NSNoBorder];
	[sv setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
	NSSize cs = [sv contentSize];
	bodyView = [[MailBodyView alloc] initWithFrame: NSMakeRect(0, 0, cs.width, cs.height)];
	[(MailBodyView *)bodyView setFileTarget: self];
	[bodyView registerForDraggedTypes: [NSArray arrayWithObject: NSFilenamesPboardType]];
	/* rich text unless the user prefers plain (MailComposeRich NO, or Format > Make Plain Text) */
	NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
	rich = [ud objectForKey: @"MailComposeRich"] == nil || [ud boolForKey: @"MailComposeRich"];
	[bodyView setRichText: rich];
	[bodyView setImportsGraphics: rich];
	[bodyView setTypingAttributes: [NSDictionary dictionaryWithObject: [NSFont systemFontOfSize: 13] forKey: NSFontAttributeName]];
	[bodyView setFont: [NSFont systemFontOfSize: 13]];
	[bodyView setTextContainerInset: NSMakeSize(12, 10)];
	[bodyView setMinSize: NSMakeSize(0, cs.height)];
	[bodyView setMaxSize: NSMakeSize(1e7, 1e7)];
	[bodyView setVerticallyResizable: YES];
	[bodyView setHorizontallyResizable: NO];
	[bodyView setAutoresizingMask: NSViewWidthSizable];
	[[bodyView textContainer] setWidthTracksTextView: YES];
	[sv setDocumentView: bodyView];
	[cv addSubview: sv];

	/* Tab walks the fields shown, the body and round again (-updateKeyOrder). The loop is set there, not worked out from the layout:
	 * GNUstep's recalculated loop put the Send button after To, and Tab from that button crashed (QEMU, 2026-11-08). */
	[sendButton setRefusesFirstResponder: YES];
	[fromPopup setRefusesFirstResponder: YES];
	[window setAutorecalculatesKeyViewLoop: NO];
	[window setInitialFirstResponder: toField];
	[subjectField setDelegate: (id)self];
	[toField setDelegate: (id)self];
	[ccField setDelegate: (id)self];
	[bccField setDelegate: (id)self];
	[bodyView setDelegate: (id)self];
	[replyToField setDelegate: (id)self];
	[bccField setHidden: ![ud boolForKey: @"MailShowBcc"]];
	[bccLabel setHidden: [bccField isHidden]];
	[self setReplyToShown: [ud boolForKey: @"MailShowReplyTo"]];
	[self setPriorityShown: [ud boolForKey: @"MailShowPriority"]];
	autosave = [[NSTimer scheduledTimerWithTimeInterval: 60 target: self selector: @selector(autosaveFired:)
	    userInfo: nil repeats: YES] retain];
	return self;
}

- (void) dealloc
{
	[window release]; [session release]; [sessions release]; [fromPopup release];
	[signaturePopup release]; [signatureLabel release];
	[toField release]; [ccField release]; [bccField release]; [subjectField release];
	[bccLabel release]; [headerRows release]; [headerRule release];
	[replyToField release]; [replyToLabel release]; [priorityPopup release]; [priorityLabel release];
	[bodyView release]; [sendButton release]; [original release]; [forwarded release]; [originalAttachments release]; [inReplyTo release]; [references release];
	[attachButton release]; [attachBar release]; [attachments release]; [redirectRaw release]; [bodyScroll release]; [draftId release];
	[insertedSig release]; [afterSig release]; [lastLengths release];
	[autosave release];
	[super dealloc];
}

- (NSWindow *) window { return window; }

- (void) showFocusing: (NSView *)v
{
	[window makeKeyAndOrderFront: nil];
	[window makeFirstResponder: v];
}

- (NSString *) plainTitle
{
	return [[subjectField stringValue] length] ? [subjectField stringValue] : NSLocalizedString(@"New Message", nil);
}

- (void) setDirty: (BOOL)d
{
	dirty = d;
	[window setDocumentEdited: d];
}

/* ---- the toolbar ---- */

/* a segment of Attach, Address or Fonts, Colors (the control's tag is its first tool) */
- (void) composeTool: (NSSegmentedControl *)sender
{
	NSInteger seg = [sender selectedSegment];
	if (seg < 0) {
		return;
	}
	/* the gui library leaves a momentary segment selected, as if it were a switch */
	[sender setSelected: NO forSegment: seg];
	if (![sender isEnabledForSegment: seg]) {
		return;
	}
	switch ([sender tag] + seg) {
	case 0:
		[self attachFile: sender];
		break;
	case 1:
		/* the address book, to add people to To, Cc or Bcc (the application delegate opens it) */
		[NSApp sendAction: @selector(showAddressPanel:) to: nil from: sender];
		break;
	case 2:
		[[NSFontManager sharedFontManager] orderFrontFontPanel: sender];
		break;
	case 3:
		[NSApp orderFrontColorPanel: sender];
		break;
	default:
		break;
	}
}

- (NSArray *) toolbarDefaultItemIdentifiers: (NSToolbar *)t
{
	return [NSArray arrayWithObjects: @"send", @"attach", @"fonts", NSToolbarFlexibleSpaceItemIdentifier, @"draft", nil];
}

- (NSArray *) toolbarAllowedItemIdentifiers: (NSToolbar *)t
{
	return [self toolbarDefaultItemIdentifiers: t];
}

- (NSToolbarItem *) toolbar: (NSToolbar *)t itemForItemIdentifier: (NSString *)ident willBeInsertedIntoToolbar: (BOOL)f
{
	if ([ident isEqualToString: @"send"]) {
		return MailToolbarItem(ident, NSLocalizedString(@"Send", nil), nil, sendButton);
	}
	if ([ident isEqualToString: @"attach"]) {
		return MailToolbarItem(ident, NSLocalizedString(@"Attach, Address", nil), nil, attachButton);
	}
	if ([ident isEqualToString: @"fonts"]) {
		NSSegmentedControl *c = MailToolGroup([NSArray arrayWithObjects: @"fonts", @"colors", nil],
		    [NSArray arrayWithObjects: NSLocalizedString(@"Show the fonts", nil), NSLocalizedString(@"Show the colors", nil), nil], self, @selector(composeTool:));
		[c setTag: 2];
		MailSetToolShortcut(c, 0, @"orderFrontFontPanel:", nil);
		MailSetToolShortcut(c, 1, @"orderFrontColorPanel:", nil);
		return MailToolbarItem(ident, NSLocalizedString(@"Fonts, Colors", nil), nil, c);
	}
	if ([ident isEqualToString: @"draft"]) {
		NSSegmentedControl *c = MailToolButton(@"draft", NSLocalizedString(@"Save this message in Drafts", nil), self, @selector(saveDraft:));
		MailSetToolShortcut(c, 0, @"saveDraft:", nil);
		return MailToolbarItem(ident, NSLocalizedString(@"Save As Draft", nil), nil, c);
	}
	return nil;
}

/* ---- signatures ---- */

/* the signatures From's account offers: None, its own (Accounts), then those of Preferences > Signatures; the one
 * last chosen for the account is chosen again, else its own. Hidden while there is nothing but None. */
- (void) fillSignatures
{
	MailAccount *a = [[self fromSession] account];
	NSString *own = [a signature];
	NSString *keep = [[[NSUserDefaults standardUserDefaults] dictionaryForKey: @"MailSignatureChoice"] objectForKey: [a identifier]];
	[signaturePopup removeAllItems];
	[signaturePopup addItemWithTitle: NSLocalizedString(@"None", nil)];
	[[signaturePopup lastItem] setRepresentedObject: @""];
	if ([own length]) {
		[signaturePopup addItemWithTitle: NSLocalizedString(@"Account Signature", nil)];
		[[signaturePopup lastItem] setRepresentedObject: own];
		[signaturePopup selectItem: [signaturePopup lastItem]];
	}
	NSEnumerator *e = [MailSignatures() objectEnumerator];
	NSDictionary *d;
	while ((d = [e nextObject]) != nil) {
		/* two of one name: the menu would merge them */
		if ([signaturePopup indexOfItemWithTitle: [d objectForKey: @"Name"]] >= 0) {
			continue;
		}
		[signaturePopup addItemWithTitle: [d objectForKey: @"Name"]];
		[[signaturePopup lastItem] setRepresentedObject: [d objectForKey: @"Text"] ? [d objectForKey: @"Text"] : @""];
	}
	if (keep != nil && [signaturePopup indexOfItemWithTitle: keep] >= 0) {
		[signaturePopup selectItemWithTitle: keep];
	}
	BOOL hide = [signaturePopup numberOfItems] < 2;
	[signaturePopup setHidden: hide];
	[signatureLabel setHidden: hide];
}

/* MailSignatureAboveQuote: a reply's signature above the quoted text (the default), or under it */
static BOOL
MailSignatureAboveQuote(void)
{
	NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
	return [ud objectForKey: @"MailSignatureAboveQuote"] == nil || [ud boolForKey: @"MailSignatureAboveQuote"];
}

/* "\n\n-- \nsignature" for the signature chosen, or "" */
- (NSString *) signatureBlock
{
	NSString *sig = [[signaturePopup selectedItem] representedObject];
	return [sig length] ? [NSString stringWithFormat: @"\n\n-- \n%@", sig] : @"";
}

/* the signature chosen replaces the one in the body */
- (void) swapSignature
{
	NSString *now = [self signatureBlock];
	NSString *body = [bodyView string];
	NSRange r = [insertedSig length] ? [body rangeOfString: insertedSig] : NSMakeRange(NSNotFound, 0);
	if (r.location != NSNotFound)
		[bodyView replaceCharactersInRange: r withString: now];
	else if ([now length] && [insertedSig length] == 0 && [[body stringByTrimmingCharactersInSet:
	    [NSCharacterSet whitespaceAndNewlineCharacterSet]] length] == 0)
		[bodyView setString: now];
	else if ([now length] && [insertedSig length] == 0) {
		/* none was there: it goes above the quote (unless chosen under it), else at the end */
		NSRange q = [afterSig length] && MailSignatureAboveQuote() ? [body rangeOfString: afterSig options: NSBackwardsSearch]
		    : NSMakeRange(NSNotFound, 0);
		[bodyView replaceCharactersInRange: NSMakeRange(q.location != NSNotFound ? q.location : [body length], 0)
		    withString: now];
	}
	ASSIGN(insertedSig, now);
}

/* the body: the signature chosen, then rest (the quote of a reply, or nothing); or rest, then the signature, when
 * Preferences > Signatures says not to place it above the quoted text */
- (void) setBodyWithSignatureBefore: (NSString *)rest
{
	ASSIGN(insertedSig, [self signatureBlock]);
	ASSIGN(afterSig, rest);
	[bodyView setString: MailSignatureAboveQuote() || [rest length] == 0 ? [insertedSig stringByAppendingString: rest]
	    : [rest stringByAppendingString: [insertedSig length] ? [insertedSig substringFromIndex: 1] : @""]];
	[self colorQuotes];
}

/* another From: its account's signatures */
- (void) fromChanged: (id)sender
{
	[self fillSignatures];
	[self swapSignature];
}

/* kept for the account: its next message starts with it */
- (void) signatureChanged: (id)sender
{
	NSString *ident = [[[self fromSession] account] identifier];
	NSMutableDictionary *choice = [NSMutableDictionary dictionaryWithDictionary:
	    [[NSUserDefaults standardUserDefaults] dictionaryForKey: @"MailSignatureChoice"]];
	if (ident != nil) {
		[choice setObject: [signaturePopup titleOfSelectedItem] forKey: ident];
		[[NSUserDefaults standardUserDefaults] setObject: choice forKey: @"MailSignatureChoice"];
	}
	[self swapSignature];
}

/* ---- address completion ---- */

/* Typing in To, Cc or Bcc completes the address being typed from the people in the index, the
 * completed part selected so that typing on replaces it and Tab, Return or a comma keeps it. Only when the caret is
 * at the end and the text grew (deleting never completes). */
- (void) completeAddressIn: (NSTextField *)f editor: (NSText *)ed
{
	NSString *text = [ed string];
	NSUInteger len = [text length];
	NSRange sel = [ed selectedRange];
	NSUInteger last = [[lastLengths objectForKey: [NSValue valueWithNonretainedObject: f]] unsignedIntegerValue];
	[lastLengths setObject: [NSNumber numberWithUnsignedInteger: len] forKey: [NSValue valueWithNonretainedObject: f]];
	if (len <= last || sel.location != len || sel.length != 0)
		return;
	NSRange comma = [text rangeOfString: @"," options: NSBackwardsSearch];
	NSUInteger start = comma.location == NSNotFound ? 0 : comma.location + 1;
	while (start < len && [text characterAtIndex: start] == ' ')
		start++;
	NSString *frag = [text substringFromIndex: start];
	if ([frag length] < 2 || [frag rangeOfString: @"<"].location != NSNotFound)
		return;
	/* the address book's cards first, then the people of the mail */
	NSMutableArray *candidates = [NSMutableArray arrayWithArray:
	    MailContactCompletions([ABAddressBook sharedAddressBook], frag, 8)];
	[candidates addObjectsFromArray: [[MailStore sharedStore] addressesMatching: frag limit: 8]];
	NSString *low = [frag lowercaseString];
	NSEnumerator *e = [candidates objectEnumerator];
	NSString *m;
	while ((m = [e nextObject]) != nil) {
		NSString *lm = [m lowercaseString];
		if ([lm hasPrefix: low] && [m length] > [frag length]) {
			/* the typed part keeps its case; the rest is the completion, selected */
			[ed replaceCharactersInRange: NSMakeRange(len, 0) withString: [m substringFromIndex: [frag length]]];
			[ed setSelectedRange: NSMakeRange(len, [m length] - [frag length])];
			return;
		}
		if ([lm hasPrefix: @"\""] && [[lm substringFromIndex: 1] hasPrefix: low]) {
			/* a quoted name ("Smith, Jo" <...>): the quote goes in front of what was typed */
			[ed replaceCharactersInRange: NSMakeRange(start, len - start) withString: m];
			[ed setSelectedRange: NSMakeRange(start + 1 + [frag length], [m length] - 1 - [frag length])];
			return;
		}
	}
}

- (void) controlTextDidChange: (NSNotification *)n
{
	id o = [n object];
	if (o == subjectField)
		[window setTitle: [self plainTitle]];
	else if (o == toField || o == ccField || o == bccField || o == replyToField) {
		NSText *ed = [[n userInfo] objectForKey: @"NSFieldEditor"];
		if (ed == nil)
			ed = [window fieldEditor: NO forObject: o];
		if (ed != nil)
			[self completeAddressIn: o editor: ed];
	}
	[self setDirty: YES];
}

- (void) textDidChange: (NSNotification *)n
{
	[(MailBodyView *)bodyView checkSpellingSoon];
	[self colorQuotes];
	[self setDirty: YES];
}

/* whether attributes carry the colour given to a quotation: marked so, or (the text system carries the colour on to
 * typed text without the mark) one of the quotation colours itself */
static BOOL
is_quote_color(NSDictionary *a)
{
	if ([a objectForKey: MailQuoteColorAttributeName] != nil) {
		return YES;
	}
	NSColor *c = [a objectForKey: NSForegroundColorAttributeName];
	return c != nil && ([c isEqual: MailQuoteColor(1)] || [c isEqual: MailQuoteColor(2)] || [c isEqual: MailQuoteColor(3)]);
}

/* quoted lines ("> ") in the colours of their depth while one writes, as the message will show them; the colour
 * leaves a line that is no longer quoted. Marked, so that the rich text's HTML does not keep it as a colour of its own */
- (void) colorQuotes
{
	NSTextStorage *ts = [bodyView textStorage];
	NSString *t = [ts string];
	NSUInteger n = [t length], start = 0;
	[ts beginEditing];
	while (start < n) {
		NSRange line = [t lineRangeForRange: NSMakeRange(start, 0)];
		NSUInteger d = 0, i;
		for (i = line.location; i < NSMaxRange(line); i++) {
			unichar c = [t characterAtIndex: i];
			if (c == '>') {
				d++;
			} else if (c != ' ') {
				break;
			}
		}
		if (d > 0) {
			[ts addAttribute: NSForegroundColorAttributeName value: MailQuoteColor(d) range: line];
			[ts addAttribute: MailQuoteColorAttributeName value: [NSNumber numberWithBool: YES] range: line];
		} else {
			NSUInteger at = line.location;
			while (at < NSMaxRange(line)) {
				NSRange run;
				NSDictionary *a = [ts attributesAtIndex: at longestEffectiveRange: &run inRange: line];
				if (is_quote_color(a)) {
					[ts removeAttribute: NSForegroundColorAttributeName range: run];
					[ts removeAttribute: MailQuoteColorAttributeName range: run];
				}
				at = NSMaxRange(run);
			}
		}
		start = NSMaxRange(line);
	}
	[ts endEditing];
	/* what is typed next takes the colour of its line, not that of the quotation it was typed after */
	NSDictionary *typing = [bodyView typingAttributes];
	if (is_quote_color(typing)) {
		NSMutableDictionary *plain = [[typing mutableCopy] autorelease];
		[plain removeObjectForKey: NSForegroundColorAttributeName];
		[plain removeObjectForKey: MailQuoteColorAttributeName];
		[bodyView setTypingAttributes: plain];
	}
}

+ (MailCompose *) frontmost
{
	NSEnumerator *e = [[NSApp orderedWindows] objectEnumerator];
	NSWindow *w;
	while ((w = [e nextObject]) != nil) {
		if ([w isVisible] && [[w delegate] isKindOfClass: [MailCompose class]]) {
			return (MailCompose *)[w delegate];
		}
	}
	return nil;
}

- (void) addAddresses: (NSArray *)people toField: (NSInteger)which
{
	NSTextField *f = which == 2 ? bccField : which == 1 ? ccField : toField;
	NSString *now = [[f stringValue] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
	while ([now hasSuffix: @","]) {
		now = [[now substringToIndex: [now length] - 1] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
	}
	NSString *more = [people componentsJoinedByString: @", "];
	[f setStringValue: [now length] ? [NSString stringWithFormat: @"%@, %@", now, more] : more];
	if (f == bccField) {
		[self showBccIfUsed];
	}
	[self setDirty: YES];
	[window makeKeyAndOrderFront: nil];
}

/* File > Print: the message as written so far, its addresses and subject over the text */
- (void) printMessage: (id)sender
{
	NSArray *rows = [NSArray arrayWithObjects:
	    [NSArray arrayWithObjects: NSLocalizedString(@"From:", nil), [self fromLine] ? [self fromLine] : @"", nil],
	    [NSArray arrayWithObjects: NSLocalizedString(@"To:", nil), [toField stringValue], nil],
	    [NSArray arrayWithObjects: NSLocalizedString(@"Cc:", nil), [ccField stringValue], nil],
	    [NSArray arrayWithObjects: NSLocalizedString(@"Bcc:", nil), [bccField isHidden] ? @"" : [bccField stringValue], nil],
	    [NSArray arrayWithObjects: NSLocalizedString(@"Subject:", nil), [subjectField stringValue], nil], nil];
	MailPrintMessage(rows, [bodyView textStorage], window);
}

/* ---- attachments ---- */

- (void) removeAttachment: (NSButton *)b
{
	NSInteger i = [b tag];
	if (i >= 0 && i < (NSInteger)[attachments count]) {
		[attachments removeObjectAtIndex: i];
		[self layoutAttachments];
		[self setDirty: YES];
	}
}

/* one button per file ("name, 12 KB ×": a click takes it off), wrapped onto as many lines as they need */
/* the Priority popup, and the Subject field as wide as the row while it is hidden */
- (void) setPriorityShown: (BOOL)show
{
	NSRect sf = [subjectField frame];
	sf.size.width = (show ? NSMinX([priorityLabel frame]) - METRICS_SPACE_8 : NSMaxX([priorityPopup frame])) - NSMinX(sf);
	[subjectField setFrame: sf];
	[priorityPopup setHidden: !show];
	[priorityLabel setHidden: !show];
	[[window contentView] setNeedsDisplay: YES];
}

- (int) priority
{
	return [priorityPopup isHidden] ? MailPriorityNormal : (int)[[priorityPopup selectedItem] tag];
}

- (void) setPriority: (int)p
{
	NSInteger i = [priorityPopup indexOfItemWithTag: p];
	[priorityPopup selectItemAtIndex: i >= 0 ? i : 1];
	if (p != MailPriorityNormal) {
		/* a message with a priority shows it, whatever the window usually does */
		[self setPriorityShown: YES];
	}
}

- (void) priorityChanged: (id)sender
{
	[self setDirty: YES];
}

/* View > Priority Field: for this window, and the windows opened after it */
- (void) togglePriorityField: (id)sender
{
	BOOL show = [priorityPopup isHidden];
	[self setPriorityShown: show];
	[[NSUserDefaults standardUserDefaults] setBool: show forKey: @"MailShowPriority"];
	if (!show && [priorityPopup indexOfSelectedItem] != 1) {
		/* a hidden priority is not sent: what is not seen is not written */
		[priorityPopup selectItemAtIndex: 1];
		[self setDirty: YES];
	}
}

/* a header row: its views, and how far they stand above where they were laid out (rows hidden over them) */
- (void) addHeaderRow: (NSArray *)views y: (CGFloat)y
{
	[headerRows addObject: [NSMutableDictionary dictionaryWithObjectsAndKeys: views, @"Views",
	    [NSNumber numberWithDouble: 0], NSLocalizedString(@"Offset", nil), nil]];
}

/* the rows shown one under the other, those hidden taking no room, and the attachments and body under them. Views move
 * by how much their offset changed, so a window resized meanwhile keeps its sizes */
- (void) layoutHeaderRows
{
	NSView *cv = [window contentView];
	CGFloat step = NSMinY([toField frame]) - NSMinY([ccField frame]);	/* To and Cc are always shown */
	CGFloat offset = 0;
	NSEnumerator *e = [headerRows objectEnumerator];
	NSMutableDictionary *row;
	while ((row = [e nextObject]) != nil) {
		NSArray *views = [row objectForKey: @"Views"];
		NSView *first = [views objectAtIndex: 0];
		CGFloat dy = offset - [[row objectForKey: @"Offset"] doubleValue];
		NSEnumerator *ve = [views objectEnumerator];
		NSView *v;
		while ((v = [ve nextObject]) != nil) {
			[v setFrameOrigin: NSMakePoint(NSMinX([v frame]), NSMinY([v frame]) + dy)];
		}
		[row setObject: [NSNumber numberWithDouble: offset] forKey: @"Offset"];
		if ([first isHidden]) {
			offset += step;
		}
	}
	CGFloat dy = offset - ruleOffset;
	ruleOffset = offset;
	[headerRule setFrameOrigin: NSMakePoint(0, NSMinY([headerRule frame]) + dy)];
	/* the attachments' strip keeps its height; the body takes what is left */
	NSRect af = [attachBar frame];
	af.origin.y += dy;
	[attachBar setFrame: af];
	[self layoutAttachments];
	[cv setNeedsDisplay: YES];
}

/* the order Tab walks: the fields shown, then the body */
- (void) updateKeyOrder
{
	NSMutableArray *order = [NSMutableArray array];
	NSEnumerator *e = [[NSArray arrayWithObjects: toField, ccField, bccField, replyToField, subjectField, nil] objectEnumerator];
	NSView *f;
	while ((f = [e nextObject]) != nil) {
		if (![f isHidden]) {
			[(NSView *)[order lastObject] setNextKeyView: f];
			[order addObject: f];
		}
	}
	[(NSView *)[order lastObject] setNextKeyView: bodyView];
	[order addObject: bodyView];
	[bodyView setNextKeyView: toField];
	[(MailKeyOrderWindow *)window setKeyOrder: order];
}

- (void) setReplyToShown: (BOOL)show
{
	[replyToField setHidden: !show];
	[replyToLabel setHidden: !show];
	[self layoutHeaderRows];
	[self updateKeyOrder];
}

- (void) setBccShown: (BOOL)show
{
	[bccField setHidden: !show];
	[bccLabel setHidden: !show];
	[self layoutHeaderRows];
	[self updateKeyOrder];
}

/* a message that has a Bcc shows it (Automatically Bcc myself, a draft), whatever the window usually does */
- (void) showBccIfUsed
{
	if ([[bccField stringValue] length] > 0 && [bccField isHidden]) {
		[self setBccShown: YES];
	}
}

/* View > Bcc Address Field: for this window, and the windows opened after it */
- (void) toggleBccField: (id)sender
{
	BOOL show = [bccField isHidden];
	[self setBccShown: show];
	[[NSUserDefaults standardUserDefaults] setBool: show forKey: @"MailShowBcc"];
	if (show) {
		[window makeFirstResponder: bccField];
	} else if ([[bccField stringValue] length] > 0) {
		/* a hidden Bcc is not sent: what is not seen is not written */
		[bccField setStringValue: @""];
		[self setDirty: YES];
	}
}

/* a message that has a Reply-To shows it, whatever the window usually does */
- (void) showReplyToIfUsed
{
	if ([[replyToField stringValue] length] > 0) {
		[self setReplyToShown: YES];
	}
	[self showBccIfUsed];
}

/* View > Reply-To Address Field: for this window, and the windows opened after it */
- (void) toggleReplyToField: (id)sender
{
	BOOL show = [replyToField isHidden];
	[self setReplyToShown: show];
	[[NSUserDefaults standardUserDefaults] setBool: show forKey: @"MailShowReplyTo"];
	if (show) {
		[window makeFirstResponder: replyToField];
	} else if ([[replyToField stringValue] length] > 0) {
		/* a hidden Reply-To is not sent: what is not seen is not written */
		[replyToField setStringValue: @""];
		[self setDirty: YES];
	}
}

- (void) layoutAttachments
{
	NSView *cv = [window contentView];
	CGFloat W = NSWidth([cv bounds]);
	CGFloat top = NSMaxY([attachBar frame]);
	NSArray *old = [[[attachBar subviews] copy] autorelease];
	NSEnumerator *e = [old objectEnumerator];
	NSView *v;
	while ((v = [e nextObject]) != nil)
		[v removeFromSuperview];
	NSMutableArray *btns = [NSMutableArray array];
	NSUInteger i;
	for (i = 0; i < [attachments count]; i++) {
		MailAttachment *a = [attachments objectAtIndex: i];
		NSButton *b = [[[NSButton alloc] initWithFrame: NSZeroRect] autorelease];
		[b setTitle: [NSString stringWithFormat: @"%@, %@  ×", [a filename], MailByteSize([[a data] length])]];
		[b setImage: MailIcon(@"sb-attachment")];
		[b setImagePosition: NSImageLeft];
		[b setBezelStyle: NSRoundedBezelStyle];
		[b setFont: [NSFont systemFontOfSize: 11]];
		[b setTag: (NSInteger)i];
		[b setTarget: self];
		[b setAction: @selector(removeAttachment:)];
		[b setToolTip: NSLocalizedString(@"Remove this attachment", nil)];
		[b setRefusesFirstResponder: YES];
		[b sizeToFit];
		NSRect f = [b frame];
		f.size.width = MIN(MAX(NSWidth(f), 80), W - 24);
		f.size.height = 24;
		[b setFrame: f];
		[btns addObject: b];
	}
	/* rows from the top down */
	CGFloat x = 12, rows = [btns count] ? 1 : 0, lineH = 28;
	e = [btns objectEnumerator];
	NSButton *b;
	while ((b = [e nextObject]) != nil) {
		if (x > 12 && x + NSWidth([b frame]) > W - 12) {
			rows++;
			x = 12;
		}
		x += NSWidth([b frame]) + 6;
	}
	CGFloat h = rows ? rows * lineH + 6 : 0;
	[attachBar setFrame: NSMakeRect(0, top - h, W, h)];
	x = 12;
	CGFloat row = 0;
	e = [btns objectEnumerator];
	while ((b = [e nextObject]) != nil) {
		if (x > 12 && x + NSWidth([b frame]) > W - 12) {
			row++;
			x = 12;
		}
		[b setFrameOrigin: NSMakePoint(x, h - 3 - (row + 1) * lineH + 2)];
		[attachBar addSubview: b];
		x += NSWidth([b frame]) + 6;
	}
	[bodyScroll setFrame: NSMakeRect(0, 0, W, top - h)];
	[cv setNeedsDisplay: YES];
}

- (void) addAttachment: (MailAttachment *)a
{
	[attachments addObject: a];
}

- (void) attachFile: (id)sender
{
	NSOpenPanel *op = [NSOpenPanel openPanel];
	[op setAllowsMultipleSelection: YES];
	[op setCanChooseDirectories: NO];
	[op setTitle: NSLocalizedString(@"Attach Files", nil)];
	if ([op runModalForDirectory: [[NSUserDefaults standardUserDefaults] stringForKey: @"MailAttachDirectory"] file: nil types: nil] != NSOKButton)
		return;
	[self attachPaths: [op filenames]];
}

/* files from the open panel or dropped on the window */
- (void) attachPaths: (NSArray *)paths
{
	NSEnumerator *e = [paths objectEnumerator];
	NSString *path;
	unsigned long long total = 0;
	NSEnumerator *ae = [attachments objectEnumerator];
	MailAttachment *a;
	while ((a = [ae nextObject]) != nil)
		total += [[a data] length];
	while ((path = [e nextObject]) != nil) {
		BOOL dir = NO;
		if ([[NSFileManager defaultManager] fileExistsAtPath: path isDirectory: &dir] && dir) {
			NSRunAlertPanel(NSLocalizedString(@"Cannot Attach", nil), NSLocalizedString(@"%@ is a folder: attach the files in it.", nil), @"OK", nil, nil, [path lastPathComponent]);
			continue;
		}
		NSData *d = [NSData dataWithContentsOfFile: path];
		if (d == nil) {
			NSRunAlertPanel(NSLocalizedString(@"Cannot Attach", nil), NSLocalizedString(@"%@ could not be read.", nil), @"OK", nil, nil, [path lastPathComponent]);
			continue;
		}
		total += [d length];
		if (rich && [MailMimeTypeForFilename(path) hasPrefix: @"image/"] && [d length] <= 10 * 1024 * 1024 &&
		    [self insertPicture: d named: [path lastPathComponent]])
			continue;
		[attachments addObject: [[[MailAttachment alloc] initWithName: [path lastPathComponent]
		    type: MailMimeTypeForFilename(path) data: d] autorelease]];
		[[NSUserDefaults standardUserDefaults] setObject: [path stringByDeletingLastPathComponent] forKey: @"MailAttachDirectory"];
	}
	if (total > 20 * 1024 * 1024)
		NSRunAlertPanel(NSLocalizedString(@"Large Attachments", nil), NSLocalizedString(@"The attachments come to %@. Many mail servers refuse messages over 20 MB.", nil),
		    @"OK", nil, nil, MailByteSize(total));
	[self layoutAttachments];
	[self setDirty: YES];
}

/* ---- drafts ---- */

- (MailSession *) fromSession
{
	NSArray *c = [[fromPopup selectedItem] representedObject];
	return c ? [c objectAtIndex: 0] : session;
}

/* the From line chosen: the account's address or one of its aliases */
- (NSString *) fromLine
{
	NSArray *c = [[fromPopup selectedItem] representedObject];
	return c ? [c objectAtIndex: 1] : [[session account] fromAddress];
}

/* a reply goes from the address the original was sent to, when that is one of the aliases */
- (void) chooseFromFor: (MailMessageInfo *)m
{
	NSString *all = [[NSString stringWithFormat: @"%@, %@", [m to] ? [m to] : @"", [m cc] ? [m cc] : @""] lowercaseString];
	NSInteger i;
	for (i = 0; i < [fromPopup numberOfItems]; i++) {
		NSArray *c = [[fromPopup itemAtIndex: i] representedObject];
		if ([c objectAtIndex: 0] != session)
			continue;
		NSString *addr = [MailAddressPart([c objectAtIndex: 1]) lowercaseString];
		if ([addr length] && [all rangeOfString: addr].location != NSNotFound) {
			[fromPopup selectItemAtIndex: i];
			return;
		}
	}
}

/* ---- the message ---- */

/* the body as it goes out: plain text, or plain text and HTML with its pictures when there is formatting */
- (NSData *) buildFrom: (NSString *)from to: (NSArray *)to cc: (NSArray *)cc bcc: (NSArray *)bcc messageId: (NSString *)mid
{
	return MailMessageWithPriority(MailMessageWithReplyTo([self buildBodyFrom: from to: to cc: cc bcc: bcc messageId: mid],
	    MailSplitAddresses([replyToField stringValue])), [self priority]);
}

- (NSData *) buildBodyFrom: (NSString *)from to: (NSArray *)to cc: (NSArray *)cc bcc: (NSArray *)bcc messageId: (NSString *)mid
{
	NSTextStorage *ts = [bodyView textStorage];
	if (rich && MailRichTextHasFormatting(ts, [NSFont systemFontOfSize: 13])) {
		NSMutableArray *imgs = [NSMutableArray array];
		NSString *plain = nil;
		NSString *html = MailHTMLFromRichText(ts, imgs, &plain);
		return MailBuildMessageRich(from, to, cc, bcc, [subjectField stringValue], plain, html, imgs, inReplyTo, references,
		    attachments, mid);
	}
	return MailBuildMessageEx(from, to, cc, bcc, [subjectField stringValue], [bodyView string], inReplyTo, references,
	    attachments, mid);
}

/* drafts keep their formatting here (RTFD by Message-ID): the server's copy is HTML, which this window cannot read back */
static NSString *
rtfd_path(NSString *mid)
{
	NSMutableString *n = [NSMutableString string];
	NSUInteger i;
	for (i = 0; i < [mid length]; i++) {
		unichar c = [mid characterAtIndex: i];
		[n appendFormat: @"%C", (unichar)(isalnum(c) || c == '.' || c == '-' ? c : '_')];
	}
	NSString *dir = [MailSupportDirectory() stringByAppendingPathComponent: @"DraftText"];
	[[NSFileManager defaultManager] createDirectoryAtPath: dir withIntermediateDirectories: YES attributes: nil error: NULL];
	return [dir stringByAppendingPathComponent: [n stringByAppendingPathExtension: @"rtfd"]];
}

- (void) keepRichDraft: (NSString *)mid replacing: (NSString *)old
{
	if (old != nil)
		[[NSFileManager defaultManager] removeItemAtPath: rtfd_path(old) error: NULL];
	NSTextStorage *ts = [bodyView textStorage];
	if (!rich || !MailRichTextHasFormatting(ts, [NSFont systemFontOfSize: 13]))
		return;
	NSData *d = [ts RTFDFromRange: NSMakeRange(0, [ts length]) documentAttributes: [NSDictionary dictionary]];
	[d writeToFile: rtfd_path(mid) atomically: YES];
}

/* ---- Format ---- */

- (void) addLink: (id)sender
{
	NSRange sel = [bodyView selectedRange];
	NSString *u = MailAskString(NSLocalizedString(@"Add Link", nil), NSLocalizedString(@"Link to (a web address):", nil), @"https://", NSLocalizedString(@"Add", nil));
	if (u == nil || [u isEqualToString: @"https://"])
		return;
	if ([u rangeOfString: @":"].location == NSNotFound)
		u = [@"https://" stringByAppendingString: u];
	NSTextStorage *ts = [bodyView textStorage];
	if (sel.length == 0) {	/* nothing selected: the address itself, linked */
		NSDictionary *ta = [bodyView typingAttributes];
		[ts replaceCharactersInRange: sel withAttributedString: [[[NSAttributedString alloc] initWithString: u attributes: ta] autorelease]];
		sel = NSMakeRange(sel.location, [u length]);
	}
	[ts addAttribute: NSLinkAttributeName value: u range: sel];
	[self setDirty: YES];
}

/* the paragraphs touched by the selection, last first (so that edits do not move the next ones) */
- (NSArray *) selectedParagraphStarts
{
	NSString *t = [bodyView string];
	NSRange sel = [bodyView selectedRange];
	NSRange para = [t paragraphRangeForRange: sel];
	NSMutableArray *starts = [NSMutableArray array];
	NSUInteger i = para.location;
	while (i < NSMaxRange(para) || (i == para.location && [starts count] == 0)) {
		[starts insertObject: [NSNumber numberWithUnsignedInteger: i] atIndex: 0];
		NSRange r = [t paragraphRangeForRange: NSMakeRange(i, 0)];
		if (NSMaxRange(r) <= i)
			break;
		i = NSMaxRange(r);
	}
	return starts;
}

- (void) prefixParagraphs: (NSString *(^)(NSString *line, NSUInteger index, NSUInteger count))change
{
	NSTextStorage *ts = [bodyView textStorage];
	NSArray *starts = [self selectedParagraphStarts];
	NSUInteger n = [starts count], k = 0;
	[ts beginEditing];
	NSEnumerator *e = [starts objectEnumerator];
	NSNumber *st;
	while ((st = [e nextObject]) != nil) {
		NSRange r = [[ts string] paragraphRangeForRange: NSMakeRange([st unsignedIntegerValue], 0)];
		NSString *line = [[ts string] substringWithRange: r];
		NSString *now = change(line, n - 1 - k, n);
		k++;
		if (now == nil || [now isEqualToString: line])
			continue;
		/* only the start of the line changes: its formatting stays */
		NSUInteger common = 0;
		while (common < [line length] && common < [now length] && [line characterAtIndex: [line length] - 1 - common] ==
		    [now characterAtIndex: [now length] - 1 - common])
			common++;
		NSRange head = NSMakeRange(r.location, [line length] - common);
		NSDictionary *at = [ts length] ? [ts attributesAtIndex: MIN(r.location, [ts length] - 1) effectiveRange: NULL]
		    : [bodyView typingAttributes];
		[ts replaceCharactersInRange: head withAttributedString: [[[NSAttributedString alloc] initWithString:
		    [now substringToIndex: [now length] - common] attributes: at] autorelease]];
	}
	[ts endEditing];
	[self colorQuotes];	/* a quote level given or taken changes the colour of the line */
	[self setDirty: YES];
}

static NSString *
strip_list(NSString *l)
{
	if ([l hasPrefix: @"• "])
		return [l substringFromIndex: 2];
	NSUInteger i = 0;
	while (i < [l length] && isdigit([l characterAtIndex: i]))
		i++;
	if (i > 0 && i + 1 < [l length] && [l characterAtIndex: i] == '.' && [l characterAtIndex: i + 1] == ' ')
		return [l substringFromIndex: i + 2];
	return l;
}

- (void) toggleBulletList: (id)sender
{
	NSString *first = [[bodyView string] substringWithRange: [[bodyView string] paragraphRangeForRange: [bodyView selectedRange]]];
	BOOL off = [first hasPrefix: @"• "];
	[self prefixParagraphs: ^NSString *(NSString *l, NSUInteger i, NSUInteger n) {
		return off ? strip_list(l) : [@"• " stringByAppendingString: strip_list(l)];
	}];
}

- (void) toggleNumberedList: (id)sender
{
	NSString *first = [[bodyView string] substringWithRange: [[bodyView string] paragraphRangeForRange: [bodyView selectedRange]]];
	BOOL off = [first length] > 2 && isdigit([first characterAtIndex: 0]) && [strip_list(first) length] < [first length];
	[self prefixParagraphs: ^NSString *(NSString *l, NSUInteger i, NSUInteger n) {
		return off ? strip_list(l) : [NSString stringWithFormat: @"%lu. %@", (unsigned long)(i + 1), strip_list(l)];
	}];
}

- (void) increaseQuoteLevel: (id)sender
{
	[self prefixParagraphs: ^NSString *(NSString *l, NSUInteger i, NSUInteger n) {
		return [l hasPrefix: @">"] ? [@">" stringByAppendingString: l] : [@"> " stringByAppendingString: l];
	}];
}

/* the text on the pasteboard, quoted a level deeper, where the caret is */
- (void) pasteAsQuotation: (id)sender
{
	NSString *text = [[NSPasteboard generalPasteboard] stringForType: NSStringPboardType];
	if ([text length] == 0) {
		NSBeep();
		return;
	}
	text = [text stringByReplacingOccurrencesOfString: @"\r\n" withString: @"\n"];
	while ([text hasSuffix: @"\n"]) {
		text = [text substringToIndex: [text length] - 1];
	}
	[window makeFirstResponder: bodyView];
	/* a quotation starts on a line of its own */
	NSRange sel = [bodyView selectedRange];
	NSString *body = [bodyView string];
	BOOL lineStart = sel.location == 0 || [body characterAtIndex: sel.location - 1] == '\n';
	[bodyView insertText: [NSString stringWithFormat: @"%@%@\n", lineStart ? @"" : @"\n", quote(text)]];
}

- (void) decreaseQuoteLevel: (id)sender
{
	[self prefixParagraphs: ^NSString *(NSString *l, NSUInteger i, NSUInteger n) {
		if ([l hasPrefix: @"> "]) return [l substringFromIndex: 2];
		if ([l hasPrefix: @">"]) return [l substringFromIndex: 1];
		return l;
	}];
}

/* plain: formatting goes, pictures become attached files; rich: the formatting tools come back */
/* plain or rich for a window that has no text of its own yet (a reply as it opens) */
- (void) setRich: (BOOL)r
{
	rich = r;
	[bodyView setRichText: r];
	[bodyView setImportsGraphics: r];
	[bodyView setFont: [NSFont systemFontOfSize: 13]];
}

- (void) togglePlainText: (id)sender
{
	NSTextStorage *ts = [bodyView textStorage];
	if (rich) {
		if (MailRichTextHasFormatting(ts, [NSFont systemFontOfSize: 13]) &&
		    NSRunAlertPanel(NSLocalizedString(@"Make Plain Text?", nil), NSLocalizedString(@"The formatting goes; pictures in the text become attachments.", nil),
		        NSLocalizedString(@"Make Plain Text", nil), NSLocalizedString(@"Cancel", nil), nil) != NSAlertDefaultReturn)
			return;
		NSMutableArray *imgs = [NSMutableArray array];
		NSString *plain = nil;
		MailHTMLFromRichText(ts, imgs, &plain);
		NSEnumerator *e = [imgs objectEnumerator];
		MailAttachment *a;
		while ((a = [e nextObject]) != nil) {
			[a setContentId: nil];
			[attachments addObject: a];
		}
		rich = NO;
		[bodyView setRichText: NO];
		[bodyView setImportsGraphics: NO];
		[bodyView setString: plain ? plain : @""];
		[bodyView setFont: [NSFont systemFontOfSize: 13]];
		[self layoutAttachments];
	} else {
		rich = YES;
		[bodyView setRichText: YES];
		[bodyView setImportsGraphics: YES];
	}
	[self setDirty: YES];
}

- (BOOL) validateMenuItem: (NSMenuItem *)item
{
	SEL a = [item action];
	if (a == @selector(togglePlainText:))
		[item setTitle: rich ? NSLocalizedString(@"Make Plain Text", nil) : NSLocalizedString(@"Make Rich Text", nil)];
	if (a == @selector(toggleBccField:)) {
		[item setState: [bccField isHidden] ? NSOffState : NSOnState];
		return YES;
	}
	if (a == @selector(toggleReplyToField:)) {
		[item setState: [replyToField isHidden] ? NSOffState : NSOnState];
		return redirectRaw == nil;
	}
	if (a == @selector(togglePriorityField:)) {
		[item setState: [priorityPopup isHidden] ? NSOffState : NSOnState];
		return redirectRaw == nil;
	}
	if (a == @selector(pasteAsQuotation:))
		return [[[NSPasteboard generalPasteboard] types] containsObject: NSStringPboardType];
	if (a == @selector(toggleIncludeAttachments:)) {
		[item setState: [[NSUserDefaults standardUserDefaults] boolForKey: @"MailIncludeAttachmentsInReply"] ? NSOnState : NSOffState];
		return YES;
	}
	if (redirectRaw != nil && (a == @selector(saveDraft:) || a == @selector(attachFile:) || a == @selector(pasteAsQuotation:) ||
	    a == @selector(togglePlainText:) || a == @selector(addLink:)))
		return NO;
	if (a == @selector(addLink:) || a == @selector(toggleBulletList:) || a == @selector(toggleNumberedList:))
		return rich || a != @selector(addLink:);
	return YES;
}

/* a picture file dropped or attached in rich text goes into the text, where the caret is */
- (BOOL) insertPicture: (NSData *)d named: (NSString *)name
{
	NSImage *img = [[[NSImage alloc] initWithData: d] autorelease];
	if (img == nil || [img size].width < 1)
		return NO;
	NSSize sz = [img size];
	CGFloat maxW = MAX(100, NSWidth([bodyView frame]) - 40);
	if (sz.width > maxW) {
		[img setScalesWhenResized: YES];
		[img setSize: NSMakeSize(maxW, floor(sz.height * maxW / sz.width))];
	}
	NSFileWrapper *fw = [[[NSFileWrapper alloc] initRegularFileWithContents: d] autorelease];
	[fw setPreferredFilename: name];
	NSTextAttachment *ta = [[[NSTextAttachment alloc] initWithFileWrapper: fw] autorelease];
	NSTextAttachmentCell *cell = [[[NSTextAttachmentCell alloc] initImageCell: img] autorelease];
	[ta setAttachmentCell: cell];
	NSRange sel = [bodyView selectedRange];
	[[bodyView textStorage] replaceCharactersInRange: sel withAttributedString: [NSAttributedString attributedStringWithAttachment: ta]];
	[bodyView setSelectedRange: NSMakeRange(sel.location + 1, 0)];
	return YES;
}

- (BOOL) hasContent
{
	return [[toField stringValue] length] + [[ccField stringValue] length] + [[bccField stringValue] length] +
	    [[subjectField stringValue] length] + [[[bodyView string] stringByTrimmingCharactersInSet:
	    [NSCharacterSet whitespaceAndNewlineCharacterSet]] length] + [attachments count] > 0;
}

- (void) saveDraftQuietly: (BOOL)quiet
{
	if (saving || sending || redirectRaw != nil)
		return;
	MailSession *s = [self fromSession];
	NSString *mid = MailNewMessageID([[s account] email]);
	/* addresses that cannot be read yet are kept as they were typed: the draft is not sent */
	NSData *raw = [self buildFrom: [self fromLine] to: MailSplitAddresses([toField stringValue])
	    cc: MailSplitAddresses([ccField stringValue]) bcc: MailSplitAddresses([bccField stringValue]) messageId: mid];
	if (raw == nil)
		raw = [self buildFrom: [self fromLine] to: nil cc: nil bcc: nil messageId: mid];
	if (raw == nil) {
		if (!quiet)
			NSRunAlertPanel(NSLocalizedString(@"Cannot Save", nil), NSLocalizedString(@"The draft could not be written.", nil), @"OK", nil, nil);
		return;
	}
	saving = YES;
	[self setDirty: NO];	/* edits from now on are after this copy */
	[window setTitle: [NSString stringWithFormat: NSLocalizedString(@"%@ (saving…)", nil), [self plainTitle]]];
	[self retain];
	[s saveDraft: raw replacing: draftId completion: ^(NSString *err) {
		saving = NO;
		if (sent) {	/* sent while this copy was on its way: it goes too */
			if (err == nil)
				[s deleteDraft: mid];
			[window close];
			[self release];
			return;
		}
		[window setTitle: [self plainTitle]];
		if (err == nil) {
			[self keepRichDraft: mid replacing: draftId];
			ASSIGN(draftId, mid);
			if (closeAfterSave) {
				closeAfterSave = NO;
				[self setDirty: NO];
				[window close];
			}
		} else {
			BOOL tell = !quiet || closeAfterSave;
			[self setDirty: YES];
			closeAfterSave = NO;
			if (tell)
				NSRunAlertPanel(NSLocalizedString(@"The Draft Was Not Saved", nil), @"%@", @"OK", nil, nil, err);
		}
		[self release];
	}];
}

- (void) saveDraft: (id)sender
{
	[self saveDraftQuietly: NO];
}

- (void) autosaveFired: (NSTimer *)t
{
	if (dirty && [self hasContent])
		[self saveDraftQuietly: YES];
}

+ (MailCompose *) editDraft: (MailMessageInfo *)m parsed: (MailParsedMessage *)p session: (MailSession *)s sessions: (NSArray *)all
{
	return [self composeFrom: m parsed: p session: s sessions: all asDraft: YES];
}

+ (MailCompose *) sendAgain: (MailMessageInfo *)m parsed: (MailParsedMessage *)p session: (MailSession *)s sessions: (NSArray *)all
{
	return [self composeFrom: m parsed: p session: s sessions: all asDraft: NO];
}

/* a window with m's recipients, subject, text and attachments; as the draft it replaces when saved, or as a new
 * message (Send Again), which leaves the one it came from as it is */
+ (MailCompose *) composeFrom: (MailMessageInfo *)m parsed: (MailParsedMessage *)p session: (MailSession *)s
                     sessions: (NSArray *)all asDraft: (BOOL)draft
{
	MailCompose *c = [[[MailCompose alloc] initWithSessions: all session: s] autorelease];
	[c->toField setStringValue: [m to] ? [m to] : @""];
	[c->ccField setStringValue: [m cc] ? [m cc] : @""];
	[c->bccField setStringValue: [p bcc] ? [p bcc] : @""];
	[c->replyToField setStringValue: [p replyTo] ? [p replyTo] : @""];
	[c showReplyToIfUsed];
	[c setPriority: [p priority]];
	[c->subjectField setStringValue: [m subject] ? [m subject] : @""];
	[c->window setTitle: [c plainTitle]];
	/* the draft's formatting, when this machine kept it */
	NSString *mid = [p messageId] ? [p messageId] : [m messageId];
	NSData *rtfd = mid ? [NSData dataWithContentsOfFile: rtfd_path(mid)] : nil;
	NSAttributedString *kept = rtfd ? [[[NSAttributedString alloc] initWithRTFD: rtfd documentAttributes: NULL] autorelease] : nil;
	if (kept != nil && c->rich)
		[[c->bodyView textStorage] setAttributedString: kept];
	else
		[c->bodyView setString: [p body] ? [p body] : @""];
	[c->attachments addObjectsFromArray: [p attachments]];
	ASSIGN(c->inReplyTo, [p inReplyTo]);
	ASSIGN(c->references, [p references]);
	if (draft) {
		ASSIGN(c->draftId, [p messageId] ? [p messageId] : [m messageId]);
	}
	[c layoutAttachments];
	[c setDirty: NO];
	[c showFocusing: [[c->toField stringValue] length] ? (NSView *)c->bodyView : (NSView *)c->toField];
	return c;
}

+ (MailCompose *) newMessageWithSessions: (NSArray *)all to: (NSString *)to
{
	MailCompose *c = [[[MailCompose alloc] initWithSessions: all session: nil] autorelease];
	if (to)
		[c->toField setStringValue: to];
	[c setBodyWithSignatureBefore: @""];
	[c->bodyView setSelectedRange: NSMakeRange(0, 0)];
	[c bccMyselfIfChosen];
	[c showFocusing: to ? (NSView *)c->subjectField : (NSView *)c->toField];
	return c;
}

/* Preferences > Composing > Automatically Bcc myself: a copy of each new message, reply and forward to the
 * address it is sent from */
- (void) bccMyselfIfChosen
{
	if (![[NSUserDefaults standardUserDefaults] boolForKey: @"MailBccMyself"]) {
		return;
	}
	NSString *me = MailAddressPart([self fromLine]);
	if ([me length] == 0) {
		return;
	}
	NSString *bcc = [bccField stringValue];
	[bccField setStringValue: [bcc length] ? [NSString stringWithFormat: @"%@, %@", bcc, me] : me];
	[self showBccIfUsed];
}

+ (MailCompose *) newMessageWithSessions: (NSArray *)all text: (NSString *)text files: (NSArray *)paths
{
	MailCompose *c = [self newMessageWithSessions: all to: nil];
	if ([text length]) {
		/* above the signature, the caret after it, ready for a word of one's own */
		NSString *t = [text hasSuffix: @"\n"] ? text : [text stringByAppendingString: @"\n"];
		[c->bodyView setString: [t stringByAppendingString: [c->bodyView string]]];
		[c->bodyView setSelectedRange: NSMakeRange([t length], 0)];
	}
	if ([paths count]) {
		[c attachPaths: paths];
		if ([[c->subjectField stringValue] length] == 0) {
			/* what is sent, as the subject to begin with */
			NSArray *names = [paths valueForKey: @"lastPathComponent"];
			[c->subjectField setStringValue: [names componentsJoinedByString: @", "]];
			[c->window setTitle: [c plainTitle]];
		}
	}
	[c setDirty: [text length] > 0 || [paths count] > 0];
	return c;
}

+ (MailCompose *) newMessageWithSessions: (NSArray *)all mailto: (NSString *)url
{
	NSDictionary *d = MailParseMailto(url);
	MailCompose *c = [self newMessageWithSessions: all to: [d objectForKey: @"To"]];
	if ([d objectForKey: @"Cc"]) [c->ccField setStringValue: [d objectForKey: @"Cc"]];
	if ([d objectForKey: @"Bcc"]) {
		[c->bccField setStringValue: [d objectForKey: @"Bcc"]];
		[c showBccIfUsed];
	}
	if ([d objectForKey: @"Subject"]) {
		[c->subjectField setStringValue: [d objectForKey: @"Subject"]];
		[c->window setTitle: [c plainTitle]];
	}
	if ([d objectForKey: @"Body"])
		[c->bodyView setString: [[d objectForKey: @"Body"] stringByAppendingString: [c->bodyView string]]];
	return c;
}

static NSString *
own_address_filter(NSArray *addrs, NSString *mine, NSMutableSet *seen)
{
	NSMutableArray *r = [NSMutableArray array];
	NSEnumerator *e = [addrs objectEnumerator];
	NSString *a;
	while ((a = [e nextObject]) != nil) {
		NSString *bare = [MailAddressPart(a) lowercaseString];
		if ([bare isEqualToString: [mine lowercaseString]] || [seen containsObject: bare])
			continue;
		[seen addObject: bare];
		[r addObject: a];
	}
	return [r componentsJoinedByString: @", "];
}

- (void) setOriginal: (MailMessageInfo *)m parsed: (MailParsedMessage *)p
{
	ASSIGN(original, m);
	NSString *mid = [p messageId] ? [p messageId] : [m messageId];
	ASSIGN(inReplyTo, mid);
	NSMutableArray *refs = [NSMutableArray arrayWithArray: [p references] ? [p references] : [NSArray array]];
	if ([refs count] == 0 && [m inReplyTo])
		[refs addObject: [m inReplyTo]];
	if (mid)
		[refs addObject: mid];
	ASSIGN(references, refs);
}

+ (MailCompose *) replyTo: (MailMessageInfo *)m parsed: (MailParsedMessage *)p session: (MailSession *)s
                  sessions: (NSArray *)all replyAll: (BOOL)replyAll
{
	return [self replyTo: m parsed: p session: s sessions: all replyAll: replyAll quoting: nil];
}

+ (MailCompose *) replyTo: (MailMessageInfo *)m parsed: (MailParsedMessage *)p session: (MailSession *)s
                  sessions: (NSArray *)all replyAll: (BOOL)replyAll quoting: (NSString *)selection
{
	MailCompose *c = [[[MailCompose alloc] initWithSessions: all session: s] autorelease];
	NSString *mine = [[s account] email];
	NSMutableSet *seen = [NSMutableSet set];
	NSString *sender = [[m replyTo] length] ? [m replyTo]
	    : ([[m fromName] length] ? [NSString stringWithFormat: @"%@ <%@>", [m fromName], [m fromAddr]] : [m fromAddr]);
	NSString *to = own_address_filter(MailSplitAddresses(sender ? sender : @""), mine, seen);
	if ([to length] == 0)	/* replying to one's own message: to its recipients */
		to = sender;
	if (replyAll) {
		NSString *more = own_address_filter(MailSplitAddresses([m to] ? [m to] : @""), mine, seen);
		if ([more length])
			to = [NSString stringWithFormat: @"%@, %@", to, more];
		[c->ccField setStringValue: own_address_filter(MailSplitAddresses([m cc] ? [m cc] : @""), mine, seen)];
	}
	[c->toField setStringValue: to ? to : @""];
	[c->subjectField setStringValue: strip_prefix([m subject], NSLocalizedString(@"Re:", nil))];
	[c->window setTitle: [c->subjectField stringValue]];
	[c setOriginal: m parsed: p];
	[c chooseFromFor: m];
	/* text chosen in the message is quoted whatever the preference: choosing it asked for it */
	NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
	BOOL quoting = [selection length] > 0 || [ud objectForKey: @"MailQuoteOriginal"] == nil ||
	    [ud boolForKey: @"MailQuoteOriginal"];
	NSString *body = !quoting ? @"" : [NSString stringWithFormat: NSLocalizedString(@"\n\nOn %@, %@ wrote:\n\n%@\n", nil), MailLongDate([m date]),
	    [m sender], quote([([selection length] ? selection : [p body]) stringByTrimmingCharactersInSet:
	        [NSCharacterSet whitespaceAndNewlineCharacterSet]])];
	/* Preferences > Composing: a reply in the format of the message it answers */
	if (([ud objectForKey: @"MailReplySameFormat"] == nil || [ud boolForKey: @"MailReplySameFormat"]) &&
	    c->rich != [p isFormatted]) {
		[c setRich: [p isFormatted]];
	}
	[c setBodyWithSignatureBefore: body];
	ASSIGN(c->originalAttachments, [p attachments]);
	if ([ud boolForKey: @"MailIncludeAttachmentsInReply"] && [c->originalAttachments count] > 0) {
		[c->attachments addObjectsFromArray: c->originalAttachments];
		[c layoutAttachments];
	}
	[c bccMyselfIfChosen];
	[c->bodyView setSelectedRange: NSMakeRange(0, 0)];
	[c showFocusing: c->bodyView];
	return c;
}

/* Edit > Attachments > Include Original Attachments in Reply: the choice for later replies, and this one's files */
- (void) toggleIncludeAttachments: (id)sender
{
	NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
	BOOL on = ![ud boolForKey: @"MailIncludeAttachmentsInReply"];
	[ud setBool: on forKey: @"MailIncludeAttachmentsInReply"];
	if ([originalAttachments count] == 0 || redirectRaw != nil) {
		return;
	}
	NSEnumerator *e = [originalAttachments objectEnumerator];
	id a;
	while ((a = [e nextObject]) != nil) {
		if (on && [attachments indexOfObjectIdenticalTo: a] == NSNotFound) {
			[attachments addObject: a];
		} else if (!on) {
			[attachments removeObjectIdenticalTo: a];
		}
	}
	[self layoutAttachments];
	[self setDirty: YES];
}

+ (MailCompose *) forward: (MailMessageInfo *)m parsed: (MailParsedMessage *)p session: (MailSession *)s sessions: (NSArray *)all
{
	MailCompose *c = [[[MailCompose alloc] initWithSessions: all session: s] autorelease];
	[c->subjectField setStringValue: strip_prefix([m subject], NSLocalizedString(@"Fwd:", nil))];
	[c->window setTitle: [c->subjectField stringValue]];
	NSString *from = [[m fromName] length] ? [NSString stringWithFormat: @"%@ <%@>", [m fromName], [m fromAddr]] : [m fromAddr];
	NSMutableString *body = [NSMutableString stringWithString: NSLocalizedString(@"\n\nBegin forwarded message:\n\n", nil)];
	[body appendFormat: NSLocalizedString(@"From: %@\n", nil), from ? from : @""];
	[body appendFormat: NSLocalizedString(@"Subject: %@\n", nil), [m subject] ? [m subject] : @""];
	[body appendFormat: NSLocalizedString(@"Date: %@\n", nil), MailLongDate([m date])];
	if ([[m to] length]) {
		[body appendFormat: NSLocalizedString(@"To: %@\n", nil), [m to]];
	}
	if ([[m cc] length]) {
		[body appendFormat: NSLocalizedString(@"Cc: %@\n", nil), [m cc]];
	}
	[body appendFormat: @"\n%@\n", [p body] ? [p body] : @""];
	[c setBodyWithSignatureBefore: body];
	[c->attachments addObjectsFromArray: [p attachments]];	/* forwarded with the message */
	if (m != nil)
		ASSIGN(c->forwarded, [NSArray arrayWithObject: m]);
	[c layoutAttachments];
	[c bccMyselfIfChosen];
	[c->bodyView setSelectedRange: NSMakeRange(0, 0)];
	[c showFocusing: c->toField];
	return c;
}

+ (MailCompose *) forwardAsAttachments: (NSArray *)msgs raws: (NSArray *)raws session: (MailSession *)s sessions: (NSArray *)all
{
	MailCompose *c = [[[MailCompose alloc] initWithSessions: all session: s] autorelease];
	MailMessageInfo *first = [msgs count] ? [msgs objectAtIndex: 0] : nil;
	ASSIGN(c->forwarded, msgs);
	[c->subjectField setStringValue: strip_prefix([first subject], NSLocalizedString(@"Fwd:", nil))];
	[c->window setTitle: [c->subjectField stringValue]];
	[c setBodyWithSignatureBefore: @""];
	NSUInteger i;
	for (i = 0; i < [msgs count] && i < [raws count]; i++) {
		NSString *subject = [[msgs objectAtIndex: i] subject];
		NSString *name = [[subject length] ? subject : NSLocalizedString(@"Message", nil) stringByReplacingOccurrencesOfString: @"/" withString: @"-"];
		[c->attachments addObject: [[[MailAttachment alloc] initWithName: [name stringByAppendingPathExtension: @"eml"]
		    type: @"message/rfc822" data: [raws objectAtIndex: i]] autorelease]];
	}
	[c layoutAttachments];
	[c bccMyselfIfChosen];
	[c->bodyView setSelectedRange: NSMakeRange(0, 0)];
	[c showFocusing: c->toField];
	return c;
}

+ (MailCompose *) redirect: (MailMessageInfo *)m raw: (NSData *)raw parsed: (MailParsedMessage *)p session: (MailSession *)s
    sessions: (NSArray *)all
{
	MailCompose *c = [[[MailCompose alloc] initWithSessions: all session: s] autorelease];
	c->redirectRaw = [raw retain];
	/* a redirected message keeps its own Reply-To */
	[c setReplyToShown: NO];
	[c->subjectField setStringValue: [m subject] ? [m subject] : @""];
	[c->subjectField setEditable: NO];
	[c->window setTitle: [NSString stringWithFormat: NSLocalizedString(@"Redirect: %@", nil), [c->subjectField stringValue]]];
	/* what goes, as it goes: shown, not edited */
	[c->bodyView setString: [p body] ? [p body] : @""];
	[c->bodyView setEditable: NO];
	[c->bodyView setSelectedRange: NSMakeRange(0, 0)];
	[c showFocusing: c->toField];
	/* nothing of it to attach, format or keep as a draft (the toolbar has its items once the window is shown) */
	[c->attachButton setEnabled: NO forSegment: 0];
	NSEnumerator *e = [[[c->window toolbar] items] objectEnumerator];
	NSToolbarItem *item;
	while ((item = [e nextObject]) != nil) {
		NSString *ident = [item itemIdentifier];
		if ([ident isEqualToString: @"draft"] || [ident isEqualToString: @"fonts"]) {
			/* the button sits in a holder view (MailToolbarItem) */
			NSControl *button = [[[item view] subviews] lastObject];
			if ([button respondsToSelector: @selector(setEnabled:)]) {
				[button setEnabled: NO];
			}
		}
	}
	return c;
}

/* Send and Send Later: the message goes to the Outbox (MailOutbox.h), which sends it when it is due -- after the Undo
 * Send moment (MailUndoSendDelay seconds, 5) or at the time chosen -- and keeps trying while the network is away */
- (void) queueAt: (NSDate *)when undoable: (BOOL)undoable
{
	if (sending)
		return;
	NSArray *to = MailSplitAddresses([toField stringValue]);
	NSArray *cc = MailSplitAddresses([ccField stringValue]);
	NSArray *bcc = MailSplitAddresses([bccField stringValue]);
	if ([to count] + [cc count] + [bcc count] == 0) {
		NSRunAlertPanel(NSLocalizedString(@"No Recipients", nil), NSLocalizedString(@"Enter at least one address in To, Cc or Bcc.", nil), @"OK", nil, nil);
		[window makeFirstResponder: toField];
		return;
	}
	if (redirectRaw == nil && [[subjectField stringValue] length] == 0 &&
	    NSRunAlertPanel(NSLocalizedString(@"No Subject", nil), NSLocalizedString(@"Send this message without a subject?", nil), NSLocalizedString(@"Send", nil), NSLocalizedString(@"Cancel", nil), nil) != NSAlertDefaultReturn)
		return;
	MailSession *s = [self fromSession];
	NSString *mid = MailNewMessageID([[s account] email]);
	NSData *raw = redirectRaw != nil ? MailResentMessage(redirectRaw, [self fromLine], to, cc, mid)
	    : [self buildFrom: [self fromLine] to: to cc: cc bcc: bcc messageId: mid];
	if (raw == nil) {
		NSRunAlertPanel(NSLocalizedString(@"Cannot Send", nil), NSLocalizedString(@"One of the addresses could not be read. Check To, Cc, Bcc and Reply-To.", nil), @"OK", nil, nil);
		return;
	}
	NSMutableArray *rcpts = [NSMutableArray array];
	NSEnumerator *e = [[[to arrayByAddingObjectsFromArray: cc] arrayByAddingObjectsFromArray: bcc] objectEnumerator];
	NSString *a;
	while ((a = [e nextObject]) != nil)
		[rcpts addObject: MailAddressPart(a)];
	NSMutableDictionary *d = [NSMutableDictionary dictionaryWithObjectsAndKeys:
	    [[s account] identifier], @"Account", rcpts, @"Recipients", when, @"SendAt", mid, @"MessageId",
	    [subjectField stringValue], NSLocalizedString(@"Subject", nil), [toField stringValue], NSLocalizedString(@"To", nil), [ccField stringValue], NSLocalizedString(@"Cc", nil),
	    [bccField stringValue], NSLocalizedString(@"Bcc", nil), [self fromLine], NSLocalizedString(@"From", nil), [replyToField stringValue], @"ReplyToAddress", nil];
	if (undoable)
		[d setObject: [NSNumber numberWithBool: YES] forKey: @"Undoable"];
	if (followUpDays > 0)
		[d setObject: [NSNumber numberWithInt: followUpDays] forKey: @"FollowUpDays"];
	if (draftId)
		[d setObject: draftId forKey: @"Draft"];
	if (original)
		[d setObject: [NSNumber numberWithLongLong: [original rowid]] forKey: @"ReplyTo"];
	if ([forwarded count] > 0) {
		NSMutableArray *rows = [NSMutableArray array];
		NSEnumerator *fe = [forwarded objectEnumerator];
		MailMessageInfo *fm;
		while ((fm = [fe nextObject]) != nil)
			[rows addObject: [NSNumber numberWithLongLong: [fm rowid]]];
		[d setObject: rows forKey: @"Forwarded"];
	}
	if (redirectRaw != nil) {
		[d setObject: [NSNumber numberWithBool: YES] forKey: @"Redirect"];
	} else {
		/* its formatting, for Undo or an edit from the Outbox */
		[self keepRichDraft: mid replacing: nil];
	}
	if ([[MailOutbox shared] add: raw details: d] == nil) {
		NSRunAlertPanel(NSLocalizedString(@"Cannot Send", nil), NSLocalizedString(@"The message could not be put in the Outbox (is the disk full?).", nil), @"OK", nil, nil);
		return;
	}
	sent = YES;
	[self setDirty: NO];
	if (!saving)
		[window close];
}

- (void) send: (id)sender
{
	NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
	NSTimeInterval delay = [ud objectForKey: @"MailUndoSendDelay"] ? [ud doubleForKey: @"MailUndoSendDelay"] : 5;
	[self queueAt: [NSDate dateWithTimeIntervalSinceNow: MAX(0, delay)] undoable: delay > 0];
}

- (void) remindIfNoReply: (id)sender
{
	int d = MailChooseFollowUpDays();
	if (d <= 0)
		return;
	followUpDays = d;
	[window setTitle: [NSString stringWithFormat: d == 1 ? NSLocalizedString(@"%@ (reminder after 1 day)", nil)
	    : NSLocalizedString(@"%@ (reminder after %d days)", nil), [self plainTitle], d]];
}

- (void) sendLater: (id)sender
{
	NSDate *when = MailChooseSendTime();
	if (when != nil)
		[self queueAt: when undoable: NO];
}

/* a message the Outbox gave back (Undo Send, or Edit in the Outbox): in a compose window again */
/* a redirected message without the Resent- block put on top of it, as it was before */
static NSData *
strip_resent(NSData *raw)
{
	const char *b = [raw bytes], *end = b + [raw length], *p = b;
	BOOL inResent = NO;
	while (p < end) {
		const char *nl = memchr(p, '\n', (size_t)(end - p));
		const char *next = nl ? nl + 1 : end;
		BOOL folded = *p == ' ' || *p == '\t';
		if (folded ? !inResent : !(end - p > 7 && strncasecmp(p, "Resent-", 7) == 0)) {
			break;
		}
		inResent = YES;
		p = next;
	}
	return [raw subdataWithRange: NSMakeRange((NSUInteger)(p - b), (NSUInteger)(end - p))];
}

+ (MailCompose *) reopenOutgoing: (NSDictionary *)d sessions: (NSArray *)all
{
	MailSession *s = nil;
	NSEnumerator *e = [all objectEnumerator];
	MailSession *x;
	while ((x = [e nextObject]) != nil)
		if ([[[x account] identifier] isEqualToString: [d objectForKey: @"Account"]])
			s = x;
	if ([[d objectForKey: @"Redirect"] boolValue]) {
		NSData *orig = strip_resent([d objectForKey: @"Message"]);
		MailParsedMessage *op = [MailParsedMessage parseData: orig preferPlainText: YES];
		MailCompose *c = [MailCompose redirect: nil raw: orig parsed: op session: s sessions: all];
		[c->subjectField setStringValue: [d objectForKey: @"Subject"] ? [d objectForKey: @"Subject"] : @""];
		[c->window setTitle: [NSString stringWithFormat: NSLocalizedString(@"Redirect: %@", nil), [c->subjectField stringValue]]];
		[c->toField setStringValue: [d objectForKey: @"To"] ? [d objectForKey: @"To"] : @""];
		[c->ccField setStringValue: [d objectForKey: @"Cc"] ? [d objectForKey: @"Cc"] : @""];
		[c->bccField setStringValue: [d objectForKey: @"Bcc"] ? [d objectForKey: @"Bcc"] : @""];
		[c showBccIfUsed];
		return c;
	}
	MailCompose *c = [[[MailCompose alloc] initWithSessions: all session: s] autorelease];
	MailParsedMessage *p = [MailParsedMessage parseData: [d objectForKey: @"Message"] preferPlainText: YES];
	[c->toField setStringValue: [d objectForKey: @"To"] ? [d objectForKey: @"To"] : @""];
	[c->ccField setStringValue: [d objectForKey: @"Cc"] ? [d objectForKey: @"Cc"] : @""];
	[c->bccField setStringValue: [d objectForKey: @"Bcc"] ? [d objectForKey: @"Bcc"] : @""];
	[c->replyToField setStringValue: [d objectForKey: @"ReplyToAddress"] ? [d objectForKey: @"ReplyToAddress"] : @""];
	[c showReplyToIfUsed];
	[c setPriority: [p priority]];
	[c->subjectField setStringValue: [d objectForKey: @"Subject"] ? [d objectForKey: @"Subject"] : @""];
	[c->window setTitle: [c plainTitle]];
	NSInteger i;
	for (i = 0; i < [c->fromPopup numberOfItems]; i++)
		if ([[[[c->fromPopup itemAtIndex: i] representedObject] objectAtIndex: 1] isEqualToString: [d objectForKey: @"From"]])
			[c->fromPopup selectItemAtIndex: i];
	NSString *mid = [d objectForKey: @"MessageId"];
	NSData *rtfd = mid ? [NSData dataWithContentsOfFile: rtfd_path(mid)] : nil;
	NSAttributedString *kept = rtfd ? [[[NSAttributedString alloc] initWithRTFD: rtfd documentAttributes: NULL] autorelease] : nil;
	if (kept != nil && c->rich)
		[[c->bodyView textStorage] setAttributedString: kept];
	else
		[c->bodyView setString: [p body] ? [p body] : @""];
	if (mid)
		[[NSFileManager defaultManager] removeItemAtPath: rtfd_path(mid) error: NULL];
	[c->attachments addObjectsFromArray: [p attachments]];
	ASSIGN(c->inReplyTo, [p inReplyTo]);
	ASSIGN(c->references, [p references]);
	ASSIGN(c->draftId, [d objectForKey: @"Draft"]);
	if ([d objectForKey: @"ReplyTo"])
		ASSIGN(c->original, [[MailStore sharedStore] messageWithRowID: [[d objectForKey: @"ReplyTo"] longLongValue]]);
	if ([d objectForKey: @"Forwarded"]) {
		NSMutableArray *fwd = [NSMutableArray array];
		NSEnumerator *fe = [[d objectForKey: @"Forwarded"] objectEnumerator];
		NSNumber *row;
		while ((row = [fe nextObject]) != nil) {
			MailMessageInfo *fm = [[MailStore sharedStore] messageWithRowID: [row longLongValue]];
			if (fm != nil)
				[fwd addObject: fm];
		}
		ASSIGN(c->forwarded, fwd);
	}
	c->followUpDays = [[d objectForKey: @"FollowUpDays"] intValue];
	[c layoutAttachments];
	[c setDirty: YES];
	[c showFocusing: c->bodyView];
	return c;
}

- (BOOL) windowShouldClose: (id)w
{
	if (sent)
		return YES;
	if (sending || saving)
		return NO;
	/* a redirect is the message itself: nothing of it to keep as a draft */
	if (!dirty || ![self hasContent] || redirectRaw != nil)
		return YES;
	NSInteger r = NSRunAlertPanel(NSLocalizedString(@"Save This Message as a Draft?", nil), NSLocalizedString(@"You can finish it later from the Drafts mailbox.", nil),
	    NSLocalizedString(@"Save", nil), NSLocalizedString(@"Don't Save", nil), NSLocalizedString(@"Cancel", nil));
	if (r == NSAlertDefaultReturn) {
		closeAfterSave = YES;
		[self saveDraftQuietly: NO];
		return NO;
	}
	return r == NSAlertAlternateReturn;
}

- (void) windowWillClose: (NSNotification *)n
{
	[autosave invalidate];
	DESTROY(autosave);
	[self retain];
	[open_windows removeObject: self];
	[self autorelease];
}

@end
