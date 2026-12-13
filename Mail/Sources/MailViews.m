/* MailViews: sidebar and message-list rows, the message pane (see MailViews.h). */
#import "MailViews.h"
#import "MailSort.h"
#import "MailStore.h"
#import "MailUtil.h"
#import "MailDisplayText.h"
#import "MailOAuth.h"
#import "AppearanceMetrics.h"
#include <math.h>

NSImage *
MailIcon(NSString *name)
{
	static NSMutableDictionary *cache;
	NSImage *i;
	if (cache == nil)
		cache = [[NSMutableDictionary alloc] init];
	if ((i = [cache objectForKey: name]) == nil) {
		NSString *p = [[NSBundle mainBundle] pathForResource: name ofType: @"tiff"];
		i = p ? [[[NSImage alloc] initWithContentsOfFile: p] autorelease] : nil;
		if (i == nil)
			return nil;
		[cache setObject: i forKey: name];
	}
	return i;
}

NSAttributedString *
MailFittedString(NSString *s, NSDictionary *attrs, CGFloat width)
{
	NSAttributedString *a;
	NSUInteger lo, hi;
	if (s == nil)
		s = @"";
	a = MailDisplayString(s, attrs);
	if ([a size].width <= width)
		return a;
	/* the longest prefix that fits with "…" */
	lo = 0;
	hi = [s length];
	while (lo < hi) {
		NSUInteger mid = (lo + hi + 1) / 2;
		NSRange r = [s rangeOfComposedCharacterSequencesForRange: NSMakeRange(0, mid)];
		NSString *t = [[[s substringWithRange: r] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]]
		    stringByAppendingString: @"…"];
		if ([MailDisplayString(t, attrs) size].width <= width)
			lo = mid;
		else
			hi = mid - 1;
	}
	return MailDisplayString([[[s substringToIndex: lo] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]]
	    stringByAppendingString: @"…"], attrs);
}

static NSColor *
accent(void)
{
	return [NSColor colorWithCalibratedRed: 0.18 green: 0.50 blue: 0.85 alpha: 1];
}

#define TOOL_SEGMENT_W METRICS_TOOLBAR_SEGMENT_WIDTH
#define TOOL_GLYPH 16.0

/* a toolbar glyph at the size of the desktop's toolbar segments, dimmed while its action cannot be done */
NSImage *
MailToolImage(NSString *icon, BOOL enabled)
{
	static NSMutableDictionary *cache;
	NSString *key = [NSString stringWithFormat: @"tb-%@-%@", icon, enabled ? @"normal" : @"disabled"];
	NSImage *i;
	if (cache == nil) {
		cache = [[NSMutableDictionary alloc] init];
	}
	if ((i = [cache objectForKey: key]) == nil) {
		i = [[MailIcon(key) copy] autorelease];
		[i setScalesWhenResized: YES];
		[i setSize: NSMakeSize(TOOL_GLYPH, TOOL_GLYPH)];
		if (i != nil) {
			[cache setObject: i forKey: key];
		}
	}
	return i;
}

@implementation MailLinkButton
- (id) initWithFrame: (NSRect)r
{
	if ((self = [super initWithFrame: r]) != nil) {
		[self setBordered: NO];
		[self setButtonType: NSMomentaryChangeButton];
		[self setAlignment: NSLeftTextAlignment];
		[self setRefusesFirstResponder: YES];
	}
	return self;
}

- (void) setLink: (NSString *)url
{
	NSDictionary *a = [NSDictionary dictionaryWithObjectsAndKeys:
	    METRICS_FONT_SYSTEM_REGULAR_11, NSFontAttributeName,
	    [NSColor colorWithCalibratedRed: 0.0 green: 0.33 blue: 0.8 alpha: 1], NSForegroundColorAttributeName,
	    [NSNumber numberWithInt: NSUnderlineStyleSingle], NSUnderlineStyleAttributeName, nil];
	NSAttributedString *t = [[[NSAttributedString alloc] initWithString: url attributes: a] autorelease];
	[self setAttributedTitle: t];
	[self setAttributedAlternateTitle: t];
	/* as wide as the address, so only the address is the link */
	NSRect f = [self frame];
	f.size.width = MIN(NSWidth(f), ceil([t size].width) + 4);
	[self setFrame: f];
	[[self window] invalidateCursorRectsForView: self];
}

- (void) resetCursorRects
{
	[self addCursorRect: [self bounds] cursor: [NSCursor pointingHandCursor]];
}
@end

NSSegmentedControl *
MailToolButton(NSString *icon, NSString *tip, id target, SEL action)
{
	return MailToolGroup([NSArray arrayWithObject: icon], [NSArray arrayWithObject: tip], target, action);
}

/* The menu's shortcut for an action, as the menu bar writes it (modifiers, then the key), or nil */
static NSString *
shortcut_in_menu(NSMenu *m, NSString *action)
{
	NSEnumerator *e = [[m itemArray] objectEnumerator];
	NSMenuItem *it;
	while ((it = [e nextObject]) != nil) {
		if ([it hasSubmenu]) {
			NSString *s = shortcut_in_menu([it submenu], action);
			if (s != nil)
				return s;
			continue;
		}
		NSString *key = [it keyEquivalent];
		if ([it action] == NULL || [key length] == 0 || ![NSStringFromSelector([it action]) isEqualToString: action])
			continue;
		NSUInteger mods = [it keyEquivalentModifierMask];
		NSMutableString *t = [NSMutableString string];
		/* the order the menu bar draws them in */
		if (mods & NSCommandKeyMask)
			[t appendString: @"\u2318"];
		if (mods & NSShiftKeyMask)
			[t appendString: @"\u21E7"];
		if (mods & NSAlternateKeyMask)
			[t appendString: @"\u2325"];
		if (mods & NSControlKeyMask)
			[t appendString: @"\u2303"];
		[t appendString: [key uppercaseString]];
		return t;
	}
	return nil;
}

/* The segments of a tool group, each with a tooltip of its own: the gui library keeps a segment's tooltip but
 * never shows it, so each segment gets a tooltip rect. The text adds the shortcut of the menu item doing the
 * same, looked up as it is shown, so it always says what the menu says. */
@interface MailToolSegments : NSSegmentedControl
{
	NSMutableArray *actions;	/* per segment: the action of its menu item, or "" */
	NSMutableArray *keys;		/* per segment: a shortcut not in the menu (Delete), or "" */
}
@end

@implementation MailToolSegments
- (void) dealloc
{
	[actions release];
	[keys release];
	[super dealloc];
}

- (void) setAction: (NSString *)a key: (NSString *)k forSegment: (NSInteger)seg
{
	if (actions == nil) {
		NSInteger i;
		actions = [[NSMutableArray alloc] init];
		keys = [[NSMutableArray alloc] init];
		for (i = 0; i < [self segmentCount]; i++) {
			[actions addObject: @""];
			[keys addObject: @""];
		}
	}
	if (seg < 0 || seg >= (NSInteger)[actions count])
		return;
	if (a != nil)
		[actions replaceObjectAtIndex: seg withObject: a];
	if (k != nil)
		[keys replaceObjectAtIndex: seg withObject: k];
}

- (void) updateTips
{
	NSInteger i, n = [self segmentCount];
	CGFloat x = 0;
	[self removeAllToolTips];
	for (i = 0; i < n; i++) {
		CGFloat w = [self widthForSegment: i];
		[self addToolTipRect: NSMakeRect(x, 0, w, NSHeight([self bounds])) owner: self userData: (void *)(intptr_t)i];
		x += w;
	}
}

- (void) setFrameSize: (NSSize)size
{
	[super setFrameSize: size];
	[self updateTips];
}

- (void) viewDidMoveToWindow
{
	[super viewDidMoveToWindow];
	[self updateTips];
}

- (NSString *) view: (NSView *)v stringForToolTip: (NSToolTipTag)tag point: (NSPoint)p userData: (void *)data
{
	NSInteger seg = (NSInteger)(intptr_t)data;
	NSString *tip = [[self cell] toolTipForSegment: seg];
	NSString *key = nil;
	if (seg >= 0 && seg < (NSInteger)[actions count]) {
		NSString *a = [actions objectAtIndex: seg];
		if ([a length])
			key = shortcut_in_menu([NSApp mainMenu], a);
		if (key == nil && [[keys objectAtIndex: seg] length])
			key = [keys objectAtIndex: seg];
	}
	if (key == nil)
		return tip;
	return [NSString stringWithFormat: @"%@ (%@)", tip ? tip : @"", key];
}
@end

NSString *
MailMenuShortcut(NSString *action)
{
	return shortcut_in_menu([NSApp mainMenu], action);
}

void
MailSetToolShortcut(NSSegmentedControl *c, NSInteger seg, NSString *action, NSString *key)
{
	if ([c isKindOfClass: [MailToolSegments class]])
		[(MailToolSegments *)c setAction: action key: key forSegment: seg];
}

NSSegmentedControl *
MailToolGroup(NSArray *icons, NSArray *tips, id target, SEL action)
{
	NSUInteger i, n = [icons count];
	NSSegmentedControl *c = [[[MailToolSegments alloc] initWithFrame:
	    NSMakeRect(0, 0, TOOL_SEGMENT_W * n, METRICS_TEXT_INPUT_FIELD_HEIGHT)] autorelease];
	[c setSegmentCount: n];
	for (i = 0; i < n; i++) {
		[c setImage: MailToolImage([icons objectAtIndex: i], YES) forSegment: i];
		[c setWidth: TOOL_SEGMENT_W forSegment: i];
		[[c cell] setToolTip: [tips objectAtIndex: i] forSegment: i];
	}
	[[c cell] setTrackingMode: NSSegmentSwitchTrackingMomentary];
	[c setTarget: target];
	[c setAction: action];
	return c;
}

NSToolbarItem *
MailToolbarItem(NSString *ident, NSString *label, NSString *tip, NSView *view)
{
	NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier: ident] autorelease];
	NSSize size = [view frame].size;
	/* the toolbar sizes a control to fit each time it lays out, and drops it when that makes it taller than the
	 * bar; a plain holder keeps the control at its own size */
	NSView *holder = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, size.width, size.height)] autorelease];
	[view setFrameOrigin: NSMakePoint(floor((size.width - NSWidth([view frame])) / 2), 0)];
	[view setAutoresizingMask: NSViewMinXMargin | NSViewMaxXMargin];
	[holder addSubview: view];
	[item setLabel: label];
	[item setPaletteLabel: label];
	[item setToolTip: tip];
	[item setView: holder];
	[item setMinSize: size];
	[item setMaxSize: size];
	return item;
}

NSButton *
MailPushButton(NSString *title, id target, SEL action)
{
	NSButton *b = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT)] autorelease];
	NSDictionary *a = [NSDictionary dictionaryWithObject: METRICS_FONT_SYSTEM_REGULAR_13 forKey: NSFontAttributeName];
	[b setTitle: title];
	[b setFont: METRICS_FONT_SYSTEM_REGULAR_13];
	[b setBezelStyle: NSRoundedBezelStyle];
	[b setTarget: target];
	[b setAction: action];
	[b setFrameSize: NSMakeSize(MAX(METRICS_BUTTON_MIN_WIDTH, ceil([title sizeWithAttributes: a].width) +
	    2 * METRICS_BUTTON_TITLE_MIN_MARGIN), METRICS_BUTTON_HEIGHT)];
	return b;
}

void
MailPlaceButtons(NSArray *buttons, CGFloat right, CGFloat y)
{
	NSEnumerator *e = [buttons objectEnumerator];
	NSButton *b;
	while ((b = [e nextObject]) != nil) {
		right -= NSWidth([b frame]);
		[b setFrameOrigin: NSMakePoint(right, y)];
		right -= METRICS_BUTTON_HORIZ_INTERSPACE;
	}
}

NSColor *
MailSourceListColor(void)
{
	return [NSColor colorWithCalibratedRed: 0.87 green: 0.89 blue: 0.92 alpha: 1];
}

NSColor *
MailMessageColor(int c)
{
	/* light enough that black text stays easy to read on all of them */
	static const CGFloat rgb[][3] = {
		{ 1.00, 0.78, 0.78 }, { 1.00, 0.86, 0.70 }, { 1.00, 0.96, 0.66 }, { 0.80, 0.94, 0.76 },
		{ 0.76, 0.87, 1.00 }, { 0.89, 0.80, 0.98 }, { 0.86, 0.86, 0.86 },
	};
	if (c < 1 || c > (int)(sizeof rgb / sizeof rgb[0])) {
		return nil;
	}
	return [NSColor colorWithCalibratedRed: rgb[c - 1][0] green: rgb[c - 1][1] blue: rgb[c - 1][2] alpha: 1];
}

static NSColor *
gray(void)
{
	return [NSColor colorWithCalibratedWhite: 0.45 alpha: 1];
}

/* the strip of a window's actions: a light gradient over a hairline */
@implementation MailToolbarView
- (void) drawRect: (NSRect)r
{
	NSRect b = [self bounds];
	NSGradient *g = [[[NSGradient alloc] initWithStartingColor: [NSColor colorWithCalibratedWhite: 0.97 alpha: 1]
	                                               endingColor: [NSColor colorWithCalibratedWhite: 0.90 alpha: 1]] autorelease];
	[g drawInRect: b angle: -90];
	[[NSColor colorWithCalibratedWhite: 0.75 alpha: 1] set];
	NSRectFill(NSMakeRect(0, 0, NSWidth(b), 1));
}
@end

/* ---- the tables ---- */

@implementation MailTable

- (void) setSidebarStyle: (BOOL)s
{
	sidebarStyle = s;
	if (s) {
		/* a source list: one tint behind the rows, no stripes */
		[self setBackgroundColor: MailSourceListColor()];
		[self setUsesAlternatingRowBackgroundColors: NO];
	}
}

/* The selection spans the whole row as a gradient bar with a darker line on top, blue while the table has the
 * keyboard (and always in the sidebar, which shows where you are), gray otherwise; the rows draw white text on it. */
- (void) highlightSelectionInClipRect: (NSRect)clip
{
	NSIndexSet *rows = [self selectedRowIndexes];
	NSUInteger i;
	BOOL key = [[self window] isKeyWindow] && [[self window] firstResponder] == self;
	BOOL blue = key || (sidebarStyle && [[self window] isKeyWindow]);
	NSColor *top = blue ? [NSColor colorWithCalibratedRed: 0.37 green: 0.60 blue: 0.88 alpha: 1]
	    : [NSColor colorWithCalibratedWhite: 0.68 alpha: 1];
	NSColor *bottom = blue ? [NSColor colorWithCalibratedRed: 0.16 green: 0.40 blue: 0.76 alpha: 1]
	    : [NSColor colorWithCalibratedWhite: 0.54 alpha: 1];
	NSColor *line = blue ? [NSColor colorWithCalibratedRed: 0.27 green: 0.50 blue: 0.82 alpha: 1]
	    : [NSColor colorWithCalibratedWhite: 0.60 alpha: 1];
	NSGradient *g = [[[NSGradient alloc] initWithStartingColor: top endingColor: bottom] autorelease];
	/* the rows given a color: the tint goes under the cells, which draw no background of their own */
	id d = [self delegate];
	if ([d respondsToSelector: @selector(tableView:colorOfRow:)]) {
		NSRange shown = [self rowsInRect: clip];
		NSInteger r;
		for (r = (NSInteger)shown.location; r < (NSInteger)NSMaxRange(shown); r++) {
			NSColor *c = [rows containsIndex: (NSUInteger)r] ? nil : [d tableView: self colorOfRow: r];
			if (c != nil) {
				[c set];
				NSRectFill(NSIntersectionRect([self rectOfRow: r], clip));
			}
		}
	}
	for (i = [rows firstIndex]; i != NSNotFound; i = [rows indexGreaterThanIndex: i]) {
		NSRect r = [self rectOfRow: (NSInteger)i];
		if (!NSIntersectsRect(r, clip)) {
			continue;
		}
		[g drawInRect: r angle: [self isFlipped] ? 90 : -90];
		[line set];
		NSRectFill(NSMakeRect(NSMinX(r), [self isFlipped] ? NSMinY(r) : NSMaxY(r) - 1, NSWidth(r), 1));
	}
}

- (BOOL) becomeFirstResponder
{
	[self setNeedsDisplay: YES];
	return [super becomeFirstResponder];
}

- (BOOL) resignFirstResponder
{
	[self setNeedsDisplay: YES];
	return [super resignFirstResponder];
}

- (void) keyDown: (NSEvent *)ev
{
	NSString *k = [ev charactersIgnoringModifiers];
	unichar c = [k length] ? [k characterAtIndex: 0] : 0;
	id d = [self delegate];
	if ((c == NSDeleteCharacter || c == NSBackspaceCharacter || c == NSDeleteFunctionKey) &&
	    [d respondsToSelector: @selector(tableDeleteKey:)]) {
		[d performSelector: @selector(tableDeleteKey:) withObject: self];
		return;
	}
	if (c == ' ' && [d respondsToSelector: @selector(tableSpaceKey:)] && [d respondsToSelector: @selector(tableShiftSpaceKey:)]) {
		[d performSelector: ([ev modifierFlags] & NSShiftKeyMask) ? @selector(tableShiftSpaceKey:) : @selector(tableSpaceKey:)
		    withObject: self];
		return;
	}
	if ((c == '\r' || c == NSEnterCharacter) && [d respondsToSelector: @selector(tableReturnKey:)]) {
		[d performSelector: @selector(tableReturnKey:) withObject: self];
		return;
	}
	[super keyDown: ev];
}

/* a right click acts on the row under it: that row is chosen first, unless it is one of those chosen already,
 * then the delegate's menu for this table comes up */
- (NSMenu *) menuForEvent: (NSEvent *)ev
{
	id d = [self delegate];
	if (![d respondsToSelector: @selector(contextMenuForTable:)]) {
		return [super menuForEvent: ev];
	}
	NSInteger row = [self rowAtPoint: [self convertPoint: [ev locationInWindow] fromView: nil]];
	if (row < 0) {
		return nil;
	}
	if (![self isRowSelected: row]) {
		if ([d respondsToSelector: @selector(tableView:shouldSelectRow:)] && ![d tableView: self shouldSelectRow: row]) {
			return nil;
		}
		[self selectRowIndexes: [NSIndexSet indexSetWithIndex: row] byExtendingSelection: NO];
	}
	return [d performSelector: @selector(contextMenuForTable:) withObject: self];
}

@end

/* ---- sidebar rows ---- */

static NSString *
mailbox_icon(MailMailbox *m)
{
	NSString *s = [m special];
	if ([s isEqualToString: @"inbox"] || [s isEqualToString: @"allinboxes"]) return @"sb-inbox";
	if ([s isEqualToString: @"flaggedsmart"]) return @"sb-flag";
	if ([s isEqualToString: @"outbox"]) return @"sb-sent";
	if ([s isEqualToString: @"unreadsmart"]) return @"sb-unread";
	if ([s isEqualToString: @"savedsearch"]) return @"sb-search";
	if ([s isEqualToString: @"followup"]) return @"sb-flag";
	if ([s isEqualToString: @"drafts"]) return @"sb-drafts";
	if ([s isEqualToString: @"sent"]) return @"sb-sent";
	if ([s isEqualToString: @"archive"] || [s isEqualToString: @"all"]) return @"sb-archive";
	if ([s isEqualToString: @"junk"]) return @"sb-junk";
	if ([s isEqualToString: @"trash"]) return @"sb-trash";
	return @"sb-folder";
}

@implementation MailSidebarCell

- (id) copyWithZone: (NSZone *)z
{
	MailSidebarCell *c = [super copyWithZone: z];
	c->item = [item retain];
	return c;
}

- (void) dealloc { [item release]; [super dealloc]; }

- (void) setItem: (id)i selected: (BOOL)s
{
	ASSIGN(item, i);
	selected = s;
}

- (void) drawWithFrame: (NSRect)f inView: (NSView *)v
{
	if ([item isKindOfClass: [NSString class]]) {
		/* an account heading */
		NSDictionary *a = [NSDictionary dictionaryWithObjectsAndKeys: [NSFont boldSystemFontOfSize: 11], NSFontAttributeName,
		    gray(), NSForegroundColorAttributeName, nil];
		[MailFittedString([item uppercaseString], a, NSWidth(f) - 20) drawAtPoint: NSMakePoint(NSMinX(f) + 12, NSMinY(f) + ([v isFlipped] ? 8 : 4))];
		return;
	}
	MailMailbox *m = item;
	CGFloat x = NSMinX(f) + 14 + 14 * [m depth];
	NSImage *icon = MailIcon(selected ? [mailbox_icon(m) stringByAppendingString: @"-sel"] : mailbox_icon(m));
	[icon drawInRect: NSMakeRect(x, NSMinY(f) + (NSHeight(f) - 16) / 2, 16, 16) fromRect: NSZeroRect
	    operation: NSCompositeSourceOver fraction: [m selectable] ? 1 : 0.4 respectFlipped: YES hints: nil];
	x += 24;
	CGFloat right = NSMaxX(f) - 14;
	if ([m unread] > 0) {
		/* the unread count in a pill: white on blue-gray, blue on white in the selected row */
		NSDictionary *ca = [NSDictionary dictionaryWithObjectsAndKeys: [NSFont boldSystemFontOfSize: 11], NSFontAttributeName,
		    selected ? [NSColor colorWithCalibratedRed: 0.20 green: 0.42 blue: 0.76 alpha: 1] : [NSColor whiteColor],
		    NSForegroundColorAttributeName, nil];
		NSAttributedString *cs = [[[NSAttributedString alloc] initWithString:
		    [NSString stringWithFormat: @"%d", [m unread]] attributes: ca] autorelease];
		NSSize sz = [cs size];
		CGFloat pw = MAX(sz.width + 12, 22);
		NSRect pill = NSMakeRect(right - pw, NSMinY(f) + floor((NSHeight(f) - 16) / 2), pw, 16);
		[(selected ? [NSColor whiteColor] : [NSColor colorWithCalibratedRed: 0.55 green: 0.62 blue: 0.73 alpha: 1]) set];
		[[NSBezierPath bezierPathWithRoundedRect: pill xRadius: 8 yRadius: 8] fill];
		[cs drawAtPoint: NSMakePoint(NSMidX(pill) - sz.width / 2, NSMinY(pill) + (16 - sz.height) / 2)];
		right -= pw + 6;
	}
	NSDictionary *ta = [NSDictionary dictionaryWithObjectsAndKeys:
	    [m unread] > 0 && [[m special] isEqualToString: @"inbox"] ? [NSFont boldSystemFontOfSize: 13] : [NSFont systemFontOfSize: 13],
	    NSFontAttributeName,
	    selected ? [NSColor whiteColor] : ([m selectable] ? [NSColor blackColor] : gray()), NSForegroundColorAttributeName, nil];
	NSAttributedString *t = MailFittedString([m displayName], ta, right - x);
	[t drawAtPoint: NSMakePoint(x, NSMinY(f) + (NSHeight(f) - [t size].height) / 2)];
}

@end

/* ---- message list rows ---- */

@implementation MailMessageCell

- (id) copyWithZone: (NSZone *)z
{
	MailMessageCell *c = [super copyWithZone: z];
	c->msg = [msg retain];
	return c;
}

- (void) dealloc { [msg release]; [super dealloc]; }

- (void) setMessage: (MailMessageInfo *)m selected: (BOOL)s
{
	[self setMessage: m selected: s child: NO count: 1];
}

- (void) setMessage: (MailMessageInfo *)m selected: (BOOL)s child: (BOOL)c count: (int)n
{
	ASSIGN(msg, m);
	selected = s;
	child = c;
	count = n;
}

- (void) drawWithFrame: (NSRect)f inView: (NSView *)v
{
	NSColor *fg = selected ? [NSColor whiteColor] : [NSColor blackColor];
	NSColor *dim = selected ? [NSColor colorWithCalibratedWhite: 0.92 alpha: 1] : gray();
	BOOL flipped = [v isFlipped];
	if (child) {	/* inside an opened conversation: a tinted, indented row */
		if (!selected) {
			[[NSColor colorWithCalibratedRed: 0.96 green: 0.97 blue: 0.99 alpha: 1] set];
			NSRectFill(f);
		}
		f.origin.x += 14;
		f.size.width -= 14;
	}
	CGFloat left = NSMinX(f) + 22, right = NSMaxX(f) - 12, y = NSMinY(f) + 6;

	/* the separator under the row */
	if (!selected) {
		[[NSColor colorWithCalibratedWhite: 0.88 alpha: 1] set];
		NSRectFill(NSMakeRect(left, flipped ? NSMaxY(f) - 1 : NSMinY(f), NSMaxX(f) - left, 1));
	}
	if ([msg isUnread] || (count > 1 && [msg threadUnread] > 0)) {
		[(selected ? [NSColor whiteColor] : accent()) set];
		[[NSBezierPath bezierPathWithOvalInRect: NSMakeRect(NSMinX(f) + 8, (flipped ? y + 4 : NSMaxY(f) - y - 13), 9, 9)] fill];
	}
	if ([msg flags] & MailFlagFlagged) {
		[[NSColor colorWithCalibratedRed: 0.96 green: 0.55 blue: 0.10 alpha: 1] set];
		[[NSBezierPath bezierPathWithOvalInRect: NSMakeRect(NSMinX(f) + 9, (flipped ? y + 22 : NSMaxY(f) - y - 29), 7, 7)] fill];
	}

	/* line 1: sender, date (and a paperclip) */
	NSDictionary *da = [NSDictionary dictionaryWithObjectsAndKeys: [NSFont systemFontOfSize: 11], NSFontAttributeName,
	    dim, NSForegroundColorAttributeName, nil];
	NSAttributedString *ds = [[[NSAttributedString alloc] initWithString: MailListDate([msg date]) attributes: da] autorelease];
	NSSize dsz = [ds size];
	CGFloat line1 = flipped ? y : NSMaxY(f) - y - 16;
	[ds drawAtPoint: NSMakePoint(right - dsz.width, line1 + 1)];
	CGFloat senderRight = right - dsz.width - 8;
	if (count > 1) {	/* the conversation's message count, in a gray pill */
		NSDictionary *ca = [NSDictionary dictionaryWithObjectsAndKeys: [NSFont boldSystemFontOfSize: 10], NSFontAttributeName,
		    selected ? accent() : [NSColor whiteColor], NSForegroundColorAttributeName, nil];
		NSAttributedString *cs = [[[NSAttributedString alloc] initWithString: [NSString stringWithFormat: @"%d", count]
		    attributes: ca] autorelease];
		NSSize csz = [cs size];
		NSRect pill = NSMakeRect(senderRight - csz.width - 10, line1 + 1, csz.width + 10, 14);
		[(selected ? [NSColor whiteColor] : [NSColor colorWithCalibratedWhite: 0.62 alpha: 1]) set];
		[[NSBezierPath bezierPathWithRoundedRect: pill xRadius: 7 yRadius: 7] fill];
		[cs drawAtPoint: NSMakePoint(NSMinX(pill) + 5, NSMinY(pill) + (14 - csz.height) / 2)];
		senderRight = NSMinX(pill) - 6;
	}
	if ([msg thread] && [[MailStore sharedStore] isThreadMuted: [msg thread]]) {	/* a muted conversation */
		NSImage *bell = MailIcon(selected ? @"sb-muted-sel" : @"sb-muted");
		[bell drawInRect: NSMakeRect(senderRight - 13, line1 + 2, 12, 12) fromRect: NSZeroRect
		    operation: NSCompositeSourceOver fraction: 0.8 respectFlipped: YES hints: nil];
		senderRight -= 18;
	}
	if ([msg hasAttachment]) {
		NSImage *clip = MailIcon(selected ? @"sb-attachment-sel" : @"sb-attachment");
		[clip drawInRect: NSMakeRect(senderRight - 13, line1 + 2, 12, 12) fromRect: NSZeroRect
		    operation: NSCompositeSourceOver fraction: 0.8 respectFlipped: YES hints: nil];
		senderRight -= 18;
	}
	if ([msg priority] != 0) {	/* the marks of the Priority column: high an exclamation mark, low an arrow */
		NSDictionary *pa = [NSDictionary dictionaryWithObjectsAndKeys: [NSFont boldSystemFontOfSize: 12], NSFontAttributeName,
		    selected ? [NSColor whiteColor] : [NSColor colorWithCalibratedWhite: [msg priority] > 0 ? 0.2 : 0.5 alpha: 1],
		    NSForegroundColorAttributeName, nil];
		NSString *mark = [msg priority] > 0 ? @"!" : @"\u2193";
		NSSize ms = [mark sizeWithAttributes: pa];
		[mark drawAtPoint: NSMakePoint(senderRight - ms.width - 1, line1) withAttributes: pa];
		senderRight -= ms.width + 8;
	}
	NSDictionary *sa = [NSDictionary dictionaryWithObjectsAndKeys: [NSFont boldSystemFontOfSize: 13], NSFontAttributeName,
	    fg, NSForegroundColorAttributeName, nil];
	/* in Drafts and Sent the recipients matter */
	NSString *who = [msg isDraft] ? ([[msg to] length] ? MailDisplayNames([msg to]) : NSLocalizedString(@"Draft", nil)) : [msg sender];
	[MailFittedString(who, sa, senderRight - left) drawAtPoint: NSMakePoint(left, line1)];

	/* line 2: subject */
	NSDictionary *ja = [NSDictionary dictionaryWithObjectsAndKeys: [NSFont systemFontOfSize: 12], NSFontAttributeName,
	    fg, NSForegroundColorAttributeName, nil];
	NSString *subj = [[msg subject] length] ? [msg subject] : NSLocalizedString(@"(no subject)", nil);
	[MailFittedString(subj, ja, right - left) drawAtPoint: NSMakePoint(left, flipped ? y + 18 : NSMaxY(f) - y - 34)];

	/* line 3: the start of the body, once downloaded */
	NSString *sn = [msg snippet];
	if ([sn length]) {
		NSDictionary *na = [NSDictionary dictionaryWithObjectsAndKeys: [NSFont systemFontOfSize: 11], NSFontAttributeName,
		    dim, NSForegroundColorAttributeName, nil];
		[MailFittedString(sn, na, right - left) drawAtPoint: NSMakePoint(left, flipped ? y + 35 : NSMaxY(f) - y - 50)];
	}
}

@end

/* ---- classic list columns ---- */

static CGFloat
font_size_default(NSString *key, CGFloat fallback, CGFloat lo, CGFloat hi)
{
	CGFloat v = [[NSUserDefaults standardUserDefaults] floatForKey: key];
	return v >= lo && v <= hi ? v : fallback;
}

NSFont *
MailColumnFont(void)
{
	return [NSFont systemFontOfSize: font_size_default(@"MailListFontSize", 12, 9, 18)];
}

/* the text with room above and below, as the 19 points the 12-point text had */
CGFloat
MailColumnRowHeight(void)
{
	return ceil(font_size_default(@"MailListFontSize", 12, 9, 18) + 7);
}

NSFont *
MailMessageFont(void)
{
	CGFloat size = font_size_default(@"MailMessageFontSize", 13, 9, 24);
	NSFont *f = nil;
	if ([[NSUserDefaults standardUserDefaults] boolForKey: @"MailFixedWidthText"]) {
		f = [NSFont userFixedPitchFontOfSize: size];
	}
	return f ? f : [NSFont systemFontOfSize: size];
}

@implementation MailColumnCell

- (id) copyWithZone: (NSZone *)z
{
	MailColumnCell *c = [super copyWithZone: z];
	c->msg = [msg retain];
	c->column = [column retain];
	return c;
}

- (void) dealloc { [msg release]; [column release]; [super dealloc]; }

- (void) setMessage: (MailMessageInfo *)m column: (NSString *)c selected: (BOOL)s child: (BOOL)ch count: (int)n
        recipients: (BOOL)r
{
	ASSIGN(msg, m);
	ASSIGN(column, c);
	selected = s;
	child = ch;
	count = n;
	recipients = r;
}

/* a small glyph, centered in the column */
static void
draw_mark(NSString *icon, NSRect f, CGFloat side, CGFloat fraction)
{
	NSRect r = NSMakeRect(floor(NSMidX(f) - side / 2), floor(NSMidY(f) - side / 2), side, side);
	[MailIcon(icon) drawInRect: r fromRect: NSZeroRect operation: NSCompositeSourceOver fraction: fraction
	    respectFlipped: YES hints: nil];
}

- (void) drawWithFrame: (NSRect)f inView: (NSView *)v
{
	NSColor *fg = selected ? [NSColor whiteColor] : [NSColor blackColor];
	if (msg == nil) {
		return;
	}
	if ([column isEqualToString: MailSortStatus]) {
		if ([msg isUnread] || (count > 1 && [msg threadUnread] > 0)) {
			/* the unread dot, as the lists of the time had it: a blue ball */
			[(selected ? [NSColor whiteColor] : accent()) set];
			[[NSBezierPath bezierPathWithOvalInRect: NSMakeRect(floor(NSMidX(f) - 4), floor(NSMidY(f) - 4), 8, 8)] fill];
		} else if ([msg flags] & MailFlagAnswered) {
			draw_mark(@"tb-reply-normal", f, 11, selected ? 0.9 : 0.55);
		} else if ([msg flags] & MailFlagForwarded) {
			draw_mark(@"tb-forward-normal", f, 11, selected ? 0.9 : 0.55);
		}
		return;
	}
	if ([column isEqualToString: MailSortFlag]) {
		if ([msg flags] & MailFlagFlagged) {
			draw_mark(selected ? @"sb-flag-sel" : @"sb-flag", f, 12, 1);
		}
		return;
	}
	if ([column isEqualToString: MailSortPriority]) {
		/* high: an exclamation mark, as the header's; low: an arrow pointing down; normal: nothing */
		if ([msg priority] != 0) {
			NSDictionary *pa = [NSDictionary dictionaryWithObjectsAndKeys: [NSFont boldSystemFontOfSize: 12], NSFontAttributeName,
			    selected ? [NSColor whiteColor] : [NSColor colorWithCalibratedWhite: [msg priority] > 0 ? 0.2 : 0.5 alpha: 1],
			    NSForegroundColorAttributeName, nil];
			NSString *mark = [msg priority] > 0 ? @"!" : @"\u2193";
			NSSize ms = [mark sizeWithAttributes: pa];
			[mark drawAtPoint: NSMakePoint(floor(NSMidX(f) - ms.width / 2), floor(NSMidY(f) - ms.height / 2)) withAttributes: pa];
		}
		return;
	}
	if ([column isEqualToString: MailSortAttachment]) {
		if ([msg hasAttachment]) {
			draw_mark(selected ? @"sb-attachment-sel" : @"sb-attachment", f, 12, 0.8);
		}
		return;
	}

	NSString *text;
	NSColor *color = fg;
	CGFloat inset = 4;
	if ([column isEqualToString: MailSortFrom]) {
		/* in Drafts and Sent the recipients matter */
		text = recipients || [msg isDraft] ? ([[msg to] length] ? MailDisplayNames([msg to]) : NSLocalizedString(@"Draft", nil)) : [msg sender];
		if (child) {
			inset += 12;	/* a message of the opened conversation, under its newest */
		}
	} else if ([column isEqualToString: MailSortSubject]) {
		text = [[msg subject] length] ? [msg subject] : NSLocalizedString(@"(no subject)", nil);
	} else if ([column isEqualToString: MailSortTo]) {
		text = [msg to] ? [msg to] : @"";
	} else if ([column isEqualToString: MailSortMailbox]) {
		text = [[[MailStore sharedStore] mailboxWithID: [msg mbid]] displayName];
		if (text == nil) {
			text = [msg outboxId] ? NSLocalizedString(@"Outbox", nil) : @"";
		}
	} else if ([column isEqualToString: MailSortSize]) {
		text = [msg size] ? MailByteSize([msg size]) : @"";
	} else {
		text = MailColumnDate([msg date]);
	}
	/* Preferences > Viewing: unread messages (and conversations with any) in bold */
	NSFont *font = MailColumnFont();
	if (([msg isUnread] || (count > 1 && [msg threadUnread] > 0)) &&
	    [[NSUserDefaults standardUserDefaults] boolForKey: @"MailUnreadBold"]) {
		font = [NSFont boldSystemFontOfSize: [font pointSize]];
	}
	NSDictionary *a = [NSDictionary dictionaryWithObjectsAndKeys: font, NSFontAttributeName,
	    color, NSForegroundColorAttributeName, nil];
	CGFloat right = NSMaxX(f) - 4;
	if (count > 1 && [column isEqualToString: MailSortSubject]) {
		/* a conversation: its message count in a gray pill at the end of the subject */
		NSDictionary *ca = [NSDictionary dictionaryWithObjectsAndKeys: [NSFont boldSystemFontOfSize: 10], NSFontAttributeName,
		    selected ? accent() : [NSColor whiteColor], NSForegroundColorAttributeName, nil];
		NSAttributedString *cs = [[[NSAttributedString alloc] initWithString: [NSString stringWithFormat: @"%d", count]
		    attributes: ca] autorelease];
		NSSize csz = [cs size];
		NSRect pill = NSMakeRect(right - csz.width - 10, floor(NSMidY(f) - 7), csz.width + 10, 14);
		[(selected ? [NSColor whiteColor] : [NSColor colorWithCalibratedWhite: 0.62 alpha: 1]) set];
		[[NSBezierPath bezierPathWithRoundedRect: pill xRadius: 7 yRadius: 7] fill];
		[cs drawAtPoint: NSMakePoint(NSMinX(pill) + 5, NSMinY(pill) + (14 - csz.height) / 2)];
		right = NSMinX(pill) - 6;
	}
	NSAttributedString *as = MailFittedString(text, a, right - NSMinX(f) - inset);
	CGFloat x = NSMinX(f) + inset;
	if ([column isEqualToString: MailSortSize]) {
		x = MAX(x, right - [as size].width);	/* numbers line up on the right */
	}
	[as drawAtPoint: NSMakePoint(x, floor(NSMidY(f) - [as size].height / 2))];
}

@end

/* ---- the message pane ---- */

@interface MailHeaderView : NSView
{
	MailMessageInfo *msg;
	NSArray *labels;
	NSString *attachmentSummary;
	int priority;
	NSString *bcc;	/* a message one sent keeps its Bcc in the Sent copy (and a draft in Drafts) */
	BOOL tipsDirty;	/* the address tooltips are laid out again at the next drawing */
}
- (void) setMessage: (MailMessageInfo *)m;
- (void) setLabels: (NSArray *)l;
- (void) setAttachmentSummary: (NSString *)s;
- (void) setPriority: (int)p;
- (void) setBcc: (NSString *)b;
+ (NSArray *) linesFor: (MailMessageInfo *)m labels: (NSArray *)l attachments: (NSString *)summary priority: (int)p
                   bcc: (NSString *)b;
+ (CGFloat) heightFor: (MailMessageInfo *)m labels: (NSArray *)l attachments: (NSString *)summary priority: (int)p
                   bcc: (NSString *)b;
- (NSString *) addressAt: (NSPoint)p;
@end

/* The header as the mail readers of the time showed it: one line each for From, Subject, Date, To and Cc, the
 * names gray, bold and right aligned against the values, the subject in bold. */
#define HEADER_TOP 10.0
#define HEADER_LINE 18.0
#define HEADER_BOTTOM 10.0

static NSDictionary *
header_label_attrs(void)
{
	return [NSDictionary dictionaryWithObjectsAndKeys: [NSFont boldSystemFontOfSize: 12], NSFontAttributeName,
	    gray(), NSForegroundColorAttributeName, nil];
}

/* the label column's width: the widest name, so the values line up whichever lines are shown */
static CGFloat
header_label_width(void)
{
	static CGFloat w;
	if (w == 0) {
		NSArray *names = [NSArray arrayWithObjects: NSLocalizedString(@"From:", nil), NSLocalizedString(@"Subject:", nil), NSLocalizedString(@"Date:", nil), NSLocalizedString(@"To:", nil), NSLocalizedString(@"Cc:", nil), NSLocalizedString(@"Bcc:", nil), NSLocalizedString(@"Reply-To:", nil), NSLocalizedString(@"Priority:", nil), NSLocalizedString(@"Labels:", nil), NSLocalizedString(@"Attachments:", nil), nil];
		NSEnumerator *e = [names objectEnumerator];
		NSString *n;
		while ((n = [e nextObject]) != nil) {
			w = MAX(w, ceil([n sizeWithAttributes: header_label_attrs()].width));
		}
	}
	return w;
}

@implementation MailHeaderView

- (BOOL) isFlipped { return YES; }
- (void) dealloc { [msg release]; [labels release]; [attachmentSummary release]; [bcc release]; [super dealloc]; }
- (void) setNeedsDisplay: (BOOL)flag { if (flag) { tipsDirty = YES; } [super setNeedsDisplay: flag]; }
- (void) setFrameSize: (NSSize)s { tipsDirty = YES; [super setFrameSize: s]; }
- (void) setMessage: (MailMessageInfo *)m { ASSIGN(msg, m); DESTROY(labels); DESTROY(bcc); priority = 0; [self setNeedsDisplay: YES]; }
- (void) setPriority: (int)p { priority = p; [self setNeedsDisplay: YES]; }
- (void) setBcc: (NSString *)b { ASSIGN(bcc, [b length] ? b : nil); [self setNeedsDisplay: YES]; }
- (void) setLabels: (NSArray *)l { ASSIGN(labels, [l count] ? l : nil); [self setNeedsDisplay: YES]; }
- (void) setAttachmentSummary: (NSString *)s { ASSIGN(attachmentSummary, s); [self setNeedsDisplay: YES]; }

/* with Smart Addresses, pointing at a name shows the address it stands for: a tooltip over each name, measured as
 * -drawRect: draws them */
- (void) layOutAddressTips
{
	tipsDirty = NO;
	[self removeAllToolTips];
	if (msg == nil || !smart_addresses()) {
		return;
	}
	NSDictionary *va = [NSDictionary dictionaryWithObject: [NSFont systemFontOfSize: 12] forKey: NSFontAttributeName];
	CGFloat left = 16 + header_label_width() + 6, comma = [@", " sizeWithAttributes: va].width;
	NSArray *lines = [MailHeaderView linesFor: msg labels: labels attachments: attachmentSummary priority: priority bcc: bcc];
	NSUInteger row;
	for (row = 0; row < [lines count]; row++) {
		NSArray *line = [lines objectAtIndex: row];
		if ([line count] < 4) {
			continue;
		}
		CGFloat x = left;
		NSEnumerator *e = [MailSplitAddresses([line objectAtIndex: 3]) objectEnumerator];
		NSString *a;
		while ((a = [e nextObject]) != nil) {
			CGFloat w = [shown_address(a) sizeWithAttributes: va].width;
			if (![shown_address(a) isEqualToString: a]) {
				[self addToolTipRect: NSMakeRect(x, HEADER_TOP + row * HEADER_LINE, w, HEADER_LINE) owner: self userData: NULL];
			}
			x += w + comma;
		}
	}
}

- (NSString *) view: (NSView *)v stringForToolTip: (NSToolTipTag)tag point: (NSPoint)p userData: (void *)data
{
	NSString *a = [self addressAt: p];
	return a ? MailAddressPart(a) : nil;
}

/* Preferences > Viewing > Use Smart Addresses: the header names people (their address when they give no name), the
 * addresses one click away in the line's menu */
static BOOL
smart_addresses(void)
{
	NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
	return [ud objectForKey: @"MailSmartAddresses"] == nil || [ud boolForKey: @"MailSmartAddresses"];
}

/* how one address of a header line is shown */
static NSString *
shown_address(NSString *a)
{
	if (!smart_addresses()) {
		return a;
	}
	NSString *names = MailDisplayNames(a);
	return [names length] ? names : a;
}

/* a header line of addresses: its label, the people as shown, no emphasis, and the addresses themselves */
static NSArray *
address_line(NSString *label, NSString *list)
{
	NSMutableArray *shown = [NSMutableArray array];
	NSEnumerator *e = [MailSplitAddresses(list) objectEnumerator];
	NSString *a;
	while ((a = [e nextObject]) != nil) {
		[shown addObject: shown_address(a)];
	}
	return [NSArray arrayWithObjects: label, [shown count] ? [shown componentsJoinedByString: @", "] : list, @"", list, nil];
}

/* the lines shown for a message: name, value, bold (and, for addresses, the list they show) */
+ (NSArray *) linesFor: (MailMessageInfo *)m labels: (NSArray *)l attachments: (NSString *)summary priority: (int)p
                   bcc: (NSString *)b
{
	NSMutableArray *lines = [NSMutableArray array];
	NSString *from = [[m fromName] length] ? [NSString stringWithFormat: @"%@ <%@>", [m fromName], [m fromAddr]]
	                                       : ([m fromAddr] ? [m fromAddr] : @"");
	[lines addObject: address_line(NSLocalizedString(@"From:", nil), from)];
	[lines addObject: [NSArray arrayWithObjects: NSLocalizedString(@"Subject:", nil), [[m subject] length] ? [m subject] : NSLocalizedString(@"(no subject)", nil), @"bold", nil]];
	[lines addObject: [NSArray arrayWithObjects: NSLocalizedString(@"Date:", nil), MailLongDate([m date]), @"", nil]];
	/* only when the sender gave one: most mail says nothing, and normal is not worth a line */
	if (p != 0) {
		[lines addObject: [NSArray arrayWithObjects: NSLocalizedString(@"Priority:", nil), p > 0 ? NSLocalizedString(@"High", nil) : NSLocalizedString(@"Low", nil), p > 0 ? @"bold" : @"", nil]];
	}
	if ([[m to] length]) {
		[lines addObject: address_line(NSLocalizedString(@"To:", nil), [m to])];
	}
	if ([[m cc] length]) {
		[lines addObject: address_line(NSLocalizedString(@"Cc:", nil), [m cc])];
	}
	if ([b length]) {
		[lines addObject: address_line(NSLocalizedString(@"Bcc:", nil), b)];
	}
	/* where answers go, when that is not the sender (servers give the sender when the message names nobody) */
	NSArray *rt = MailSplitAddresses([m replyTo] ? [m replyTo] : @"");
	if ([rt count] > 1 || ([rt count] == 1 &&
	    ![[MailAddressPart([rt objectAtIndex: 0]) lowercaseString] isEqualToString: [[m fromAddr] lowercaseString]])) {
		[lines addObject: address_line(NSLocalizedString(@"Reply-To:", nil), [m replyTo])];
	}
	if ([l count]) {	/* Gmail's labels */
		[lines addObject: [NSArray arrayWithObjects: NSLocalizedString(@"Labels:", nil), [l componentsJoinedByString: @", "], @"", nil]];
	}
	if ([summary length]) {	/* last, with Save All beside it */
		[lines addObject: [NSArray arrayWithObjects: NSLocalizedString(@"Attachments:", nil), summary, @"", nil]];
	}
	return lines;
}

+ (CGFloat) heightFor: (MailMessageInfo *)m labels: (NSArray *)l attachments: (NSString *)summary priority: (int)p
                   bcc: (NSString *)b
{
	return HEADER_TOP + HEADER_LINE * [[self linesFor: m labels: l attachments: summary priority: p bcc: b] count] + HEADER_BOTTOM;
}

/* the address under p ("Name <addr>"), in a From, To, Cc, Bcc or Reply-To line, else nil: measured as drawRect draws */
- (NSString *) addressAt: (NSPoint)p
{
	CGFloat x = 16 + header_label_width() + 6;
	NSInteger row = (NSInteger)floor((p.y - HEADER_TOP) / HEADER_LINE);
	NSArray *lines = [MailHeaderView linesFor: msg labels: labels attachments: attachmentSummary priority: priority bcc: bcc];
	if (msg == nil || p.y < HEADER_TOP || row < 0 || row >= (NSInteger)[lines count] || p.x < x) {
		return nil;
	}
	NSArray *line = [lines objectAtIndex: row];
	NSArray *names = [NSArray arrayWithObjects: NSLocalizedString(@"From:", nil), NSLocalizedString(@"To:", nil), NSLocalizedString(@"Cc:", nil), NSLocalizedString(@"Bcc:", nil), NSLocalizedString(@"Reply-To:", nil), nil];
	if (![names containsObject: [line objectAtIndex: 0]]) {
		return nil;
	}
	NSDictionary *va = [NSDictionary dictionaryWithObject: [NSFont systemFontOfSize: 12] forKey: NSFontAttributeName];
	NSEnumerator *e = [MailSplitAddresses([line count] > 3 ? [line objectAtIndex: 3] : [line objectAtIndex: 1]) objectEnumerator];
	NSString *a;
	while ((a = [e nextObject]) != nil) {
		x += [shown_address(a) sizeWithAttributes: va].width;
		if (p.x <= x) {
			return a;
		}
		x += [@", " sizeWithAttributes: va].width;
	}
	return nil;
}

/* a right click on an address: write to it, or copy it */
- (NSMenu *) menuForEvent: (NSEvent *)ev
{
	NSString *a = [self addressAt: [self convertPoint: [ev locationInWindow] fromView: nil]];
	if (a == nil) {
		return nil;
	}
	NSMenu *m = [[[NSMenu alloc] initWithTitle: @""] autorelease];
	[[m addItemWithTitle: a action: NULL keyEquivalent: @""] setEnabled: NO];
	[m addItem: [NSMenuItem separatorItem]];
	/* the application writes it, with the account being looked at */
	[[m addItemWithTitle: NSLocalizedString(@"New Message", nil) action: @selector(newMessageToAddress:) keyEquivalent: @""] setRepresentedObject: a];
	/* the mail from and to this person, in every mailbox */
	[[m addItemWithTitle: [NSString stringWithFormat: NSLocalizedString(@"Search for “%@”", nil), MailAddressPart(a)]
	    action: @selector(searchForAddress:) keyEquivalent: @""] setRepresentedObject: a];
	NSMenuItem *copy = (NSMenuItem *)[m addItemWithTitle: NSLocalizedString(@"Copy Address", nil) action: @selector(copyAddress:) keyEquivalent: @""];
	[copy setTarget: self];
	[copy setRepresentedObject: a];
	return m;
}

- (void) copyAddress: (id)sender
{
	NSPasteboard *pb = [NSPasteboard generalPasteboard];
	[pb declareTypes: [NSArray arrayWithObject: NSStringPboardType] owner: nil];
	[pb setString: [sender representedObject] forType: NSStringPboardType];
}

- (void) drawRect: (NSRect)r
{
	NSRect b = [self bounds];
	[[NSColor whiteColor] set];
	NSRectFill(r);
	[[NSColor colorWithCalibratedWhite: 0.80 alpha: 1] set];
	NSRectFill(NSMakeRect(0, NSMaxY(b) - 1, NSWidth(b), 1));
	if (tipsDirty) {
		[self layOutAddressTips];
	}
	if (msg == nil)
		return;

	CGFloat labelRight = 16 + header_label_width(), x = labelRight + 6, right = NSWidth(b) - 16, y = HEADER_TOP;
	NSDictionary *la = header_label_attrs();
	NSDictionary *va = [NSDictionary dictionaryWithObjectsAndKeys: [NSFont systemFontOfSize: 12], NSFontAttributeName,
	    [NSColor blackColor], NSForegroundColorAttributeName, nil];
	NSDictionary *ba = [NSDictionary dictionaryWithObjectsAndKeys: [NSFont boldSystemFontOfSize: 12], NSFontAttributeName,
	    [NSColor blackColor], NSForegroundColorAttributeName, nil];
	NSEnumerator *e = [[MailHeaderView linesFor: msg labels: labels attachments: attachmentSummary priority: priority bcc: bcc] objectEnumerator];
	NSArray *line;
	while ((line = [e nextObject]) != nil) {
		NSString *name = [line objectAtIndex: 0];
		NSSize ns = [name sizeWithAttributes: la];
		[name drawAtPoint: NSMakePoint(labelRight - ns.width, y) withAttributes: la];
		NSDictionary *attrs = [[line objectAtIndex: 2] length] ? ba : va;
		/* the subject's line leaves room for the Unsubscribe button beside it */
		CGFloat width = right - x - ([name isEqualToString: NSLocalizedString(@"Subject:", nil)] ? 110 : 0);
		[MailFittedString([line objectAtIndex: 1], attrs, MAX(40, width)) drawAtPoint: NSMakePoint(x, y)];
		y += HEADER_LINE;
	}
}

@end

/* ---- attachments: preview, save, open ---- */

void
MailSaveAttachment(MailAttachment *a)
{
	NSSavePanel *sp = [NSSavePanel savePanel];
	[sp setTitle: NSLocalizedString(@"Save Attachment", nil)];
	if ([sp runModalForDirectory: MailDownloadsFolder() file: [a filename]] == NSOKButton) {
		if (![[a data] writeToFile: [sp filename] atomically: YES])
			NSRunAlertPanel(NSLocalizedString(@"Cannot Save", nil), NSLocalizedString(@"%@ could not be written.", nil), @"OK", nil, nil, [sp filename]);
	}
}

/* a copy under Mail's tmp folder, opened by the desktop's application for its kind (Preview, the browser...) */
void
MailOpenAttachment(MailAttachment *a)
{
	NSString *dir = [[MailSupportDirectory() stringByAppendingPathComponent: @"tmp"]
	    stringByAppendingPathComponent: [[NSProcessInfo processInfo] globallyUniqueString]];
	[[NSFileManager defaultManager] createDirectoryAtPath: dir withIntermediateDirectories: YES attributes: nil error: NULL];
	NSString *path = [dir stringByAppendingPathComponent: [[a filename] length] ? [a filename] : @"Attachment"];
	if (![[a data] writeToFile: path atomically: YES] || ![[NSWorkspace sharedWorkspace] openFile: path])
		NSRunAlertPanel(NSLocalizedString(@"Cannot Open", nil), NSLocalizedString(@"No application here opens %@. Save it instead.", nil), @"OK", nil, nil, [a filename]);
}

/* "2 Attachments, 183 KB" */
static NSString *
attachment_summary(NSArray *atts)
{
	if ([atts count] == 0) {
		return nil;
	}
	unsigned long long total = 0;
	NSEnumerator *e = [atts objectEnumerator];
	MailAttachment *a;
	while ((a = [e nextObject]) != nil) {
		total += [[a data] length];
	}
	return [NSString stringWithFormat: [atts count] == 1 ? NSLocalizedString(@"%lu Attachment, %@", nil)
	    : NSLocalizedString(@"%lu Attachments, %@", nil), (unsigned long)[atts count], MailByteSize(total)];
}

/* a name not yet taken in dir: "report.pdf", then "report 2.pdf", ... */
static NSString *
free_path(NSString *dir, NSString *name)
{
	NSFileManager *fm = [NSFileManager defaultManager];
	NSString *path = [dir stringByAppendingPathComponent: name];
	NSString *base = [name stringByDeletingPathExtension], *ext = [name pathExtension];
	int n = 2;
	while ([fm fileExistsAtPath: path] && n < 1000) {
		NSString *next = [NSString stringWithFormat: @"%@ %d", base, n++];
		path = [dir stringByAppendingPathComponent: [ext length] ? [next stringByAppendingPathExtension: ext] : next];
	}
	return path;
}

/* every attachment into one folder the user picks, none written over */
static void
save_all_attachments(NSArray *atts)
{
	NSOpenPanel *op = [NSOpenPanel openPanel];
	[op setTitle: NSLocalizedString(@"Save Attachments", nil)];
	[op setPrompt: NSLocalizedString(@"Save", nil)];
	[op setCanChooseFiles: NO];
	[op setCanChooseDirectories: YES];
	[op setAllowsMultipleSelection: NO];
	/* (with no folder selected in it, the panel's button takes the folder it shows) */
	if ([op runModalForDirectory: MailDownloadsFolder() file: nil types: nil] != NSOKButton || [[op filenames] count] == 0) {
		return;
	}
	NSString *dir = [[op filenames] objectAtIndex: 0];
	NSEnumerator *e = [atts objectEnumerator];
	MailAttachment *a;
	while ((a = [e nextObject]) != nil) {
		NSString *name = [[[a filename] length] ? [a filename] : NSLocalizedString(@"Attachment", nil) lastPathComponent];
		NSString *path = free_path(dir, name);
		if (![[a data] writeToFile: path atomically: YES]) {
			NSRunAlertPanel(NSLocalizedString(@"Cannot Save", nil), NSLocalizedString(@"%@ could not be written.", nil), @"OK", nil, nil, path);
			return;
		}
	}
}

/* the desktop's icon for the file's kind, small, else the paper clip */
static NSImage *
attachment_icon(MailAttachment *a)
{
	NSString *ext = [[[a filename] pathExtension] lowercaseString];
	NSImage *i = [ext length] ? [[NSWorkspace sharedWorkspace] iconForFileType: ext] : nil;
	if (i == nil) {
		return MailIcon(@"sb-attachment");
	}
	i = [[i copy] autorelease];
	[i setScalesWhenResized: YES];
	[i setSize: NSMakeSize(16, 16)];
	return i;
}

static BOOL
is_text_type(NSString *t, NSString *name)
{
	NSString *ext = [[name pathExtension] lowercaseString];
	return [t hasPrefix: @"text/"] || [t isEqualToString: @"application/json"] || [t isEqualToString: @"application/xml"] ||
	    [t isEqualToString: @"message/rfc822"] || [[NSArray arrayWithObjects: @"txt", @"csv", @"log", @"md", @"json", @"xml",
	    @"eml", @"ics", @"vcf", @"c", @"h", @"m", @"py", @"sh", nil] containsObject: ext];
}

@interface MailPreviewController : NSObject
{
@public
	NSWindow *window;
	MailAttachment *att;
}
@end
@implementation MailPreviewController
- (void) dealloc { [window release]; [att release]; [super dealloc]; }
- (void) save: (id)s { MailSaveAttachment(att); }
- (void) open: (id)s { MailOpenAttachment(att); }
- (void) windowWillClose: (NSNotification *)n { [self autorelease]; }
@end

/* a window showing a picture or a text file, with Save and Open */
static BOOL
preview_attachment(MailAttachment *a)
{
	NSString *t = [[a mimeType] lowercaseString];
	NSView *content = nil;
	NSSize want = NSMakeSize(640, 480);
	if ([t hasPrefix: @"image/"]) {
		NSImage *img = [[[NSImage alloc] initWithData: [a data]] autorelease];
		if (img == nil || [img size].width < 1)
			return NO;
		NSSize s = [img size];
		NSRect vis = [[NSScreen mainScreen] visibleFrame];
		double k = MIN(1.0, MIN((NSWidth(vis) - 120) / s.width, (NSHeight(vis) - 160) / s.height));
		want = NSMakeSize(MAX(240, s.width * k), MAX(160, s.height * k));
		NSImageView *iv = [[[NSImageView alloc] initWithFrame: NSMakeRect(0, 0, want.width, want.height)] autorelease];
		[iv setImage: img];
		[iv setImageScaling: NSImageScaleProportionallyDown];
		content = iv;
	} else if (is_text_type(t, [a filename])) {
		NSString *str = [[[NSString alloc] initWithData: [a data] encoding: NSUTF8StringEncoding] autorelease];
		if (str == nil)
			str = [[[NSString alloc] initWithData: [a data] encoding: NSISOLatin1StringEncoding] autorelease];
		NSScrollView *sv = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, want.width, want.height)] autorelease];
		[sv setHasVerticalScroller: YES];
		NSTextView *tv = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, [sv contentSize].width, [sv contentSize].height)] autorelease];
		[tv setEditable: NO];
		[tv setRichText: NO];
		[tv setFont: [NSFont userFixedPitchFontOfSize: 11]];
		[tv setTextContainerInset: NSMakeSize(10, 8)];
		[tv setVerticallyResizable: YES];
		[tv setAutoresizingMask: NSViewWidthSizable];
		[[tv textContainer] setWidthTracksTextView: YES];
		[tv setString: str ? str : @""];
		[sv setDocumentView: tv];
		content = sv;
	} else
		return NO;
	MailPreviewController *c = [[MailPreviewController alloc] init];
	c->att = [a retain];
	NSRect vis = [[NSScreen mainScreen] visibleFrame];
	NSRect fr = NSMakeRect(NSMidX(vis) - want.width / 2, NSMidY(vis) - want.height / 2, want.width, want.height + 44);
	c->window = [[NSWindow alloc] initWithContentRect: fr
	    styleMask: NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask | NSResizableWindowMask
	    backing: NSBackingStoreBuffered defer: NO];
	[c->window setReleasedWhenClosed: NO];
	[c->window setTitle: [a filename] ? [a filename] : NSLocalizedString(@"Attachment", nil)];
	[c->window setDelegate: c];
	NSView *cv = [c->window contentView];
	[content setFrame: NSMakeRect(0, 44, want.width, want.height)];
	[content setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
	[cv addSubview: content];
	NSButton *open = MailPushButton(NSLocalizedString(@"Open", nil), c, @selector(open:));
	NSButton *save = MailPushButton(NSLocalizedString(@"Save…", nil), c, @selector(save:));
	MailPlaceButtons([NSArray arrayWithObjects: open, save, nil], want.width - METRICS_CONTENT_SIDE_MARGIN,
	    floor((44 - METRICS_BUTTON_HEIGHT) / 2));
	[open setAutoresizingMask: NSViewMinXMargin];
	[save setAutoresizingMask: NSViewMinXMargin];
	[cv addSubview: save];
	[cv addSubview: open];
	[c->window makeKeyAndOrderFront: nil];
	return YES;
}


/* The text of a message: Format > Bigger and Smaller (the font manager's changeFont:) size the text of every
 * message, which the text view itself would refuse, not being editable; the application does it. */
@interface MailReadingView : NSTextView
@end

@implementation MailReadingView
- (void) changeFont: (id)sender
{
	if ([self isEditable]) {
		[super changeFont: sender];
		return;
	}
	[NSApp sendAction: _cmd to: [NSApp delegate] from: sender];
}
@end

/* An attachment's button: a click previews it (or offers Save and Open), a drag hands the file to wherever it is dropped (the file manager, the desktop) as
 * a copy written under Mail's tmp folder. */
@implementation MailAttachmentButton
- (void) dealloc { [attachment release]; [super dealloc]; }
- (void) setAttachment: (MailAttachment *)a { ASSIGN(attachment, a); }

- (void) mouseDown: (NSEvent *)ev
{
	NSPoint start = [ev locationInWindow];
	for (;;) {
		NSEvent *e = [NSApp nextEventMatchingMask: NSLeftMouseDraggedMask | NSLeftMouseUpMask untilDate: [NSDate distantFuture]
		    inMode: NSEventTrackingRunLoopMode dequeue: YES];
		if ([e type] == NSLeftMouseUp) {	/* a click */
			[self highlight: YES];
			[self sendAction: [self action] to: [self target]];
			[self highlight: NO];
			return;
		}
		NSPoint p = [e locationInWindow];
		if (fabs(p.x - start.x) + fabs(p.y - start.y) > 5) {
			NSString *dir = [[MailSupportDirectory() stringByAppendingPathComponent: @"tmp"]
			    stringByAppendingPathComponent: [[NSProcessInfo processInfo] globallyUniqueString]];
			[[NSFileManager defaultManager] createDirectoryAtPath: dir withIntermediateDirectories: YES attributes: nil error: NULL];
			NSString *path = [dir stringByAppendingPathComponent: [[attachment filename] length] ? [attachment filename] : @"Attachment"];
			if (![[attachment data] writeToFile: path atomically: YES])
				return;
			[self dragFile: path fromRect: [self bounds] slideBack: YES event: ev];
			return;
		}
	}
}
@end

/* the bar over a message in Junk, in the tan the junk marks of the time had, with a line under it */
@interface MailJunkBar : NSView
@end

@implementation MailJunkBar
- (BOOL) isFlipped { return YES; }
- (void) drawRect: (NSRect)r
{
	[[NSColor colorWithCalibratedRed: 0.98 green: 0.94 blue: 0.82 alpha: 1] set];
	NSRectFill(r);
	[[NSColor colorWithCalibratedRed: 0.82 green: 0.74 blue: 0.56 alpha: 1] set];
	NSRectFill(NSMakeRect(NSMinX(r), NSHeight([self bounds]) - 1, NSWidth(r), 1));
}
@end

@implementation MailMessageView

- (BOOL) isFlipped { return YES; }

- (void) notJunk: (id)sender
{
	[NSApp sendAction: @selector(markJunk:) to: nil from: self];
}

/* made the first time a message in Junk is shown */
- (NSView *) junkBar
{
	if (junkBar == nil) {
		junkBar = [[MailJunkBar alloc] initWithFrame: NSMakeRect(0, 0, NSWidth([self bounds]), 30)];
		[junkBar setAutoresizingMask: NSViewWidthSizable];
		NSTextField *l = [[[NSTextField alloc] initWithFrame: NSMakeRect(16, 6, 400, 18)] autorelease];
		[l setStringValue: NSLocalizedString(@"This message is in Junk Mail.", nil)];
		[l setEditable: NO];
		[l setSelectable: NO];
		[l setBezeled: NO];
		[l setDrawsBackground: NO];
		[l setFont: [NSFont boldSystemFontOfSize: 12]];
		[l setTextColor: [NSColor colorWithCalibratedRed: 0.45 green: 0.32 blue: 0.10 alpha: 1]];
		[junkBar addSubview: l];
		NSButton *b = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 80, METRICS_BUTTON_SMALL_HEIGHT)] autorelease];
		[b setTitle: NSLocalizedString(@"Not Junk", nil)];
		[b setBezelStyle: NSRoundedBezelStyle];
		[[b cell] setControlSize: NSSmallControlSize];
		[b setFont: METRICS_FONT_SYSTEM_REGULAR_11];
		[b setTarget: self];
		[b setAction: @selector(notJunk:)];
		[b setToolTip: NSLocalizedString(@"Move the message back to the Inbox", nil)];
		[b sizeToFit];
		NSRect bf = [b frame];
		bf.size.width += 12;
		bf.size.height = METRICS_BUTTON_SMALL_HEIGHT;
		bf.origin = NSMakePoint(NSWidth([junkBar bounds]) - bf.size.width - 16, floor((30 - bf.size.height) / 2));
		[b setFrame: bf];
		[b setAutoresizingMask: NSViewMinXMargin];
		[junkBar addSubview: b];
		[self addSubview: junkBar];
	}
	return junkBar;
}

- (id) initWithFrame: (NSRect)fr
{
	if ((self = [super initWithFrame: fr]) == nil)
		return nil;
	header = [[MailHeaderView alloc] initWithFrame: NSMakeRect(0, 0, NSWidth(fr), 96)];
	[header setAutoresizingMask: NSViewWidthSizable];
	[self addSubview: header];
	attachBar = [[NSView alloc] initWithFrame: NSMakeRect(0, 96, NSWidth(fr), 0)];
	[attachBar setAutoresizingMask: NSViewWidthSizable];
	[self addSubview: attachBar];
	scroll = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 96, NSWidth(fr), NSHeight(fr) - 96)];
	[scroll setHasVerticalScroller: YES];
	[scroll setAutohidesScrollers: YES];
	[scroll setBorderType: NSNoBorder];
	[scroll setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
	NSSize cs = [scroll contentSize];
	text = [[MailReadingView alloc] initWithFrame: NSMakeRect(0, 0, cs.width, cs.height)];
	[text setEditable: NO];
	[text setSelectable: YES];
	[text setRichText: NO];
	[text setTextContainerInset: NSMakeSize(14, 12)];
	/* as tall as its text, no taller: a minimum of the first height outlived the pane growing smaller and left a
	 * page of nothing to scroll to; the clip view paints the rest of the pane the text's white */
	[text setMinSize: NSMakeSize(0, 0)];
	[scroll setDrawsBackground: YES];
	[scroll setBackgroundColor: [text backgroundColor]];
	[text setMaxSize: NSMakeSize(1e7, 1e7)];
	[text setVerticallyResizable: YES];
	[text setHorizontallyResizable: NO];
	[text setAutoresizingMask: NSViewWidthSizable];
	[[text textContainer] setWidthTracksTextView: YES];
	[scroll setDocumentView: text];
	[self addSubview: scroll];
	empty = [[NSTextField alloc] initWithFrame: NSMakeRect(0, NSHeight(fr) / 2 - 12, NSWidth(fr), 24)];
	[empty setEditable: NO];
	[empty setSelectable: NO];
	[empty setBezeled: NO];
	[empty setDrawsBackground: NO];
	[empty setAlignment: NSCenterTextAlignment];
	[empty setFont: [NSFont systemFontOfSize: 16]];
	[empty setTextColor: gray()];
	[empty setAutoresizingMask: NSViewWidthSizable | NSViewMinYMargin | NSViewMaxYMargin];
	[self addSubview: empty];
	[self showNothing: NSLocalizedString(@"No Message Selected", nil)];
	return self;
}

- (void) dealloc
{
	[header release]; [attachBar release]; [scroll release]; [text release]; [empty release];
	[labelsShown release];
	[bccShown release];
	[msg release]; [attachments release];
	[unsubButton release]; [saveAllButton release]; [junkBar release]; [shown release];
	[super dealloc];
}

- (void) drawRect: (NSRect)r
{
	[[NSColor whiteColor] set];
	NSRectFill(r);
}

- (MailMessageInfo *) message { return msg; }
- (NSTextView *) textView { return text; }

- (NSString *) selectedText
{
	NSRange r = [text selectedRange];
	if (msg == nil || [scroll isHidden] || r.length == 0 || NSMaxRange(r) > [[text string] length]) {
		return nil;
	}
	NSString *t = [[text string] substringWithRange: r];
	return [[t stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]] length] ? t : nil;
}

- (void) showNothing: (NSString *)why
{
	DESTROY(msg);
	DESTROY(attachments);
	[header setHidden: YES];
	[attachBar setHidden: YES];
	[scroll setHidden: YES];
	[unsubButton setHidden: YES];
	[saveAllButton setHidden: YES];
	[junkBar setHidden: YES];
	DESTROY(shown);
	[empty setStringValue: why ? why : @""];
	[empty setHidden: NO];
	[self setNeedsDisplay: YES];
}

- (BOOL) hasAttachments
{
	return msg != nil && [attachments count] > 0;
}

- (void) saveAllAttachments: (id)sender
{
	save_all_attachments(attachments);
}

/* a click on an attachment: a preview of what can be shown here, else Save or Open */
- (void) saveAttachment: (NSButton *)b
{
	NSInteger i = [b tag];
	if (i < 0 || i >= (NSInteger)[attachments count])
		return;
	MailAttachment *a = [attachments objectAtIndex: i];
	if (preview_attachment(a))
		return;
	NSInteger r = NSRunAlertPanel([a filename], @"%@, %@.", NSLocalizedString(@"Save…", nil), NSLocalizedString(@"Cancel", nil), NSLocalizedString(@"Open", nil), [a mimeType], MailByteSize([[a data] length]));
	if (r == NSAlertDefaultReturn)
		MailSaveAttachment(a);
	else if (r == NSAlertOtherReturn)
		MailOpenAttachment(a);
}

- (void) layoutAttachments
{
	NSArray *subs = [[[attachBar subviews] copy] autorelease];
	[subs makeObjectsPerformSelector: @selector(removeFromSuperview)];
	CGFloat h = [attachments count] ? 34 : 0, x = 16;
	NSUInteger i;
	for (i = 0; i < [attachments count]; i++) {
		MailAttachment *a = [attachments objectAtIndex: i];
		NSString *title = [NSString stringWithFormat: @"%@  (%@)", [a filename], MailByteSize([[a data] length])];
		MailAttachmentButton *b = [[[MailAttachmentButton alloc] initWithFrame: NSMakeRect(x, 4, 10, 26)] autorelease];
		[b setAttachment: a];
		[b setTitle: title];
		[b setImage: attachment_icon(a)];
		[b setImagePosition: NSImageLeft];
		[b setBezelStyle: NSRoundedBezelStyle];
		[b setFont: [NSFont systemFontOfSize: 11]];
		[b sizeToFit];
		NSRect bf = [b frame];
		bf.size.width = MIN(bf.size.width + 8, 260);
		bf.size.height = 26;
		[b setFrame: bf];
		[b setTag: i];
		[b setTarget: self];
		[b setAction: @selector(saveAttachment:)];
		[b setToolTip: NSLocalizedString(@"Click to preview or save; drag to put it somewhere", nil)];
		[attachBar addSubview: b];
		x += bf.size.width + 6;
	}
	NSString *summary = attachment_summary(attachments);
	[(MailHeaderView *)header setAttachmentSummary: summary];
	[(MailHeaderView *)header setPriority: priorityShown];
	[(MailHeaderView *)header setBcc: bccShown];
	CGFloat hh = [MailHeaderView heightFor: msg labels: labelsShown attachments: summary priority: priorityShown bcc: bccShown];
	NSRect b = [self bounds];
	[header setFrame: NSMakeRect(0, 0, NSWidth(b), hh)];
	if (summary != nil && saveAllButton == nil) {
		saveAllButton = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 80, METRICS_BUTTON_SMALL_HEIGHT)];
		[saveAllButton setTitle: NSLocalizedString(@"Save All…", nil)];
		[saveAllButton setBezelStyle: NSRoundedBezelStyle];
		[[saveAllButton cell] setControlSize: NSSmallControlSize];
		[saveAllButton setFont: METRICS_FONT_SYSTEM_REGULAR_11];
		[saveAllButton setTarget: self];
		[saveAllButton setAction: @selector(saveAllAttachments:)];
		[saveAllButton setToolTip: NSLocalizedString(@"Save every attachment into a folder", nil)];
		[saveAllButton sizeToFit];
		NSRect sf = [saveAllButton frame];
		sf.size.height = METRICS_BUTTON_SMALL_HEIGHT;
		sf.size.width += 12;
		[saveAllButton setFrame: sf];
		[self addSubview: saveAllButton];
	}
	if (summary != nil) {
		/* right after the summary, on the header's last line */
		NSDictionary *va = [NSDictionary dictionaryWithObject: [NSFont systemFontOfSize: 12] forKey: NSFontAttributeName];
		CGFloat x = 16 + header_label_width() + 6 + ceil([summary sizeWithAttributes: va].width) + 10;
		[saveAllButton setFrameOrigin: NSMakePoint(x, hh - HEADER_BOTTOM - HEADER_LINE +
		    floor((HEADER_LINE - METRICS_BUTTON_SMALL_HEIGHT) / 2) - 1)];
	}
	[saveAllButton setHidden: summary == nil];
	BOOL junk = msg != nil && [[[[MailStore sharedStore] mailboxWithID: [msg mbid]] special] isEqualToString: @"junk"];
	CGFloat jh = junk ? 30 : 0;
	if (junk) {
		[[self junkBar] setFrame: NSMakeRect(0, hh, NSWidth(b), jh)];
	}
	[junkBar setHidden: !junk];
	[attachBar setFrame: NSMakeRect(0, hh + jh, NSWidth(b), h)];
	[scroll setFrame: NSMakeRect(0, hh + jh + h, NSWidth(b), NSHeight(b) - hh - jh - h)];
}

/* View > All Headers: the message's header lines as they came, before its text */
static NSString *
raw_header_text(MailMessageInfo *m)
{
	NSString *path = m && ![m outboxId] ? [[MailStore sharedStore] pathForMessage: m] : nil;
	NSData *raw = path ? MailReadMessageFile(path) : nil;
	if (raw == nil) {
		return nil;
	}
	const char *b = [raw bytes];
	NSUInteger n = [raw length], i, end = n;
	for (i = 0; i + 1 < n; i++) {
		if (b[i] == '\n' && (b[i + 1] == '\n' || (b[i + 1] == '\r' && i + 2 < n && b[i + 2] == '\n'))) {
			end = i;
			break;
		}
	}
	NSData *head = [raw subdataWithRange: NSMakeRange(0, end)];
	NSString *t = [[[NSString alloc] initWithData: head encoding: NSUTF8StringEncoding] autorelease];
	if (t == nil) {	/* raw 8-bit headers: shown byte for byte */
		t = [[[NSString alloc] initWithData: head encoding: NSISOLatin1StringEncoding] autorelease];
	}
	return [t stringByReplacingOccurrencesOfString: @"\r\n" withString: @"\n"];
}

- (void) showMessage: (MailMessageInfo *)m body: (NSString *)body attachments: (NSArray *)att
{
	[self showMessage: m body: body attachments: att html: nil inlineParts: nil];
}

/* ---- a conversation ---- */

/* a reply's own words: without the quote of what it answers ("> " lines and the "On ..., X wrote:" before them) */
static NSString *
own_words(NSString *body)
{
	NSMutableArray *keep = [NSMutableArray array];
	NSArray *lines = [body componentsSeparatedByString: @"\n"];
	NSUInteger i;
	for (i = 0; i < [lines count]; i++) {
		NSString *l = [lines objectAtIndex: i];
		NSString *tr = [l stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
		if ([tr hasPrefix: @">"])
			continue;
		if ([tr hasSuffix: @"wrote:"] && i + 1 < [lines count]) {
			/* "On ... wrote:" followed (after blank lines) by a quote */
			NSUInteger j = i + 1;
			while (j < [lines count] && [[[lines objectAtIndex: j] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] length] == 0)
				j++;
			if (j < [lines count] && [[[lines objectAtIndex: j] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] hasPrefix: @">"])
				continue;
		}
		[keep addObject: l];
	}
	return [[keep componentsJoinedByString: @"\n"] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

- (void) showConversation: (NSArray *)msgs parsed: (NSArray *)parsed
{
	MailMessageInfo *newest = [msgs lastObject];
	NSMutableArray *allAtt = [NSMutableArray array];
	NSMutableAttributedString *as = [[[NSMutableAttributedString alloc] init] autorelease];
	NSDictionary *body = [NSDictionary dictionaryWithObjectsAndKeys: MailMessageFont(), NSFontAttributeName,
	    [NSColor blackColor], NSForegroundColorAttributeName, nil];
	NSDictionary *who = [NSDictionary dictionaryWithObjectsAndKeys: [NSFont boldSystemFontOfSize: 13], NSFontAttributeName,
	    [NSColor blackColor], NSForegroundColorAttributeName, nil];
	NSDictionary *when = [NSDictionary dictionaryWithObjectsAndKeys: [NSFont systemFontOfSize: 11], NSFontAttributeName,
	    gray(), NSForegroundColorAttributeName, nil];
	NSDictionary *rule = [NSDictionary dictionaryWithObjectsAndKeys: [NSFont systemFontOfSize: 6], NSFontAttributeName,
	    [NSColor colorWithCalibratedWhite: 0.80 alpha: 1], NSForegroundColorAttributeName, nil];
	NSUInteger i;
	for (i = 0; i < [msgs count]; i++) {
		MailMessageInfo *m = [msgs objectAtIndex: i];
		id p = i < [parsed count] ? [parsed objectAtIndex: i] : [NSNull null];
		NSString *words = [p isKindOfClass: [MailParsedMessage class]] ? [p body] : NSLocalizedString(@"(not downloaded)", nil);
		if (i > 0) {
			words = own_words(words);
			[as appendAttributedString: [[[NSAttributedString alloc] initWithString: @"\n\n" attributes: body] autorelease]];
			[as appendAttributedString: [[[NSAttributedString alloc] initWithString:
			    [@"" stringByPaddingToLength: 120 withString: @"─" startingAtIndex: 0] attributes: rule] autorelease]];
			[as appendAttributedString: [[[NSAttributedString alloc] initWithString: @"\n\n" attributes: body] autorelease]];
		}
		[as appendAttributedString: MailDisplayString([m sender], who)];
		[as appendAttributedString: [[[NSAttributedString alloc] initWithString:
		    [NSString stringWithFormat: @"   %@\n\n", MailLongDate([m date])] attributes: when] autorelease]];
		NSMutableAttributedString *b = [[MailDisplayString(words ? words : @"", body) mutableCopy] autorelease];
		MailStyleBody(b);
		[as appendAttributedString: b];
		if ([p isKindOfClass: [MailParsedMessage class]])
			[allAtt addObjectsFromArray: [p attachments]];
	}
	[self showMessage: newest body: @"" attachments: allAtt html: nil inlineParts: nil];
	[[text textStorage] setAttributedString: as];
	[text scrollRangeToVisible: NSMakeRange([as length], 0)];	/* the newest, at the end */
}

/* a message on paper: its header lines (rows of label and value; empty values left out), then its text */
void
MailPrintMessage(NSArray *rows, NSAttributedString *text, NSWindow *owner)
{
	NSMutableAttributedString *doc = [[[NSMutableAttributedString alloc] init] autorelease];
	NSDictionary *label = [NSDictionary dictionaryWithObject: [NSFont boldSystemFontOfSize: 10] forKey: NSFontAttributeName];
	NSDictionary *value = [NSDictionary dictionaryWithObject: [NSFont systemFontOfSize: 10] forKey: NSFontAttributeName];
	NSEnumerator *e = [rows objectEnumerator];
	NSArray *r;
	while ((r = [e nextObject]) != nil) {
		if (![[r objectAtIndex: 1] length]) {
			continue;
		}
		[doc appendAttributedString: [[[NSAttributedString alloc] initWithString: [NSString stringWithFormat: @"%@ ",
		    [r objectAtIndex: 0]] attributes: label] autorelease]];
		[doc appendAttributedString: [[[NSAttributedString alloc] initWithString: [NSString stringWithFormat: @"%@\n",
		    [r objectAtIndex: 1]] attributes: value] autorelease]];
	}
	[doc appendAttributedString: [[[NSAttributedString alloc] initWithString: @"\n" attributes: value] autorelease]];
	[doc appendAttributedString: text];

	NSPrintInfo *info = [NSPrintInfo sharedPrintInfo];
	NSSize paper = [info paperSize];
	CGFloat w = paper.width - [info leftMargin] - [info rightMargin];
	NSTextView *tv = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, w > 100 ? w : 468, 100)] autorelease];
	[tv setEditable: NO];
	[tv setVerticallyResizable: YES];
	[[tv textStorage] setAttributedString: doc];
	[tv sizeToFit];
	[info setHorizontalPagination: NSFitPagination];
	[info setVerticallyCentered: NO];
	NSPrintOperation *op = [NSPrintOperation printOperationWithView: tv printInfo: info];
	[op runOperationModalForWindow: owner delegate: nil didRunSelector: NULL contextInfo: NULL];
}

/* ---- plain text: quotes, signature, links ---- */

/* Quoted lines in the colours of their depth (as bars), the signature after "-- " dimmed, and web and
 * mail addresses as links (MailMessageView opens them). */
NSColor *
MailQuoteColor(NSUInteger d)
{
	static NSColor *depth[3];
	if (depth[0] == nil) {
		depth[0] = [[NSColor colorWithCalibratedRed: 0.16 green: 0.42 blue: 0.80 alpha: 1] retain];
		depth[1] = [[NSColor colorWithCalibratedRed: 0.20 green: 0.55 blue: 0.30 alpha: 1] retain];
		depth[2] = [[NSColor colorWithCalibratedRed: 0.70 green: 0.40 blue: 0.10 alpha: 1] retain];
	}
	return depth[(d > 0 ? d - 1 : 0) % 3];
}

void
MailStyleBody(NSMutableAttributedString *as)
{
	NSString *t = [as string];
	NSUInteger n = [t length], start = 0;
	BOOL inSig = NO;
	NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
	BOOL colorQuotes = [ud objectForKey: @"MailColorQuotes"] == nil || [ud boolForKey: @"MailColorQuotes"];
	[as beginEditing];
	while (start < n) {
		NSRange line = [t lineRangeForRange: NSMakeRange(start, 0)];
		NSString *l = [t substringWithRange: line];
		NSString *bare = [l stringByTrimmingCharactersInSet: [NSCharacterSet newlineCharacterSet]];
		if ([bare isEqualToString: @"-- "] || [bare isEqualToString: @"--"])
			inSig = YES;
		NSUInteger d = 0, i;
		for (i = 0; i < [l length]; i++) {
			unichar c = [l characterAtIndex: i];
			if (c == '>') d++;
			else if (c != ' ') break;
		}
		if (d > 0 && colorQuotes)
			[as addAttribute: NSForegroundColorAttributeName value: MailQuoteColor(d) range: line];
		else if (inSig)
			[as addAttribute: NSForegroundColorAttributeName value: [NSColor colorWithCalibratedWhite: 0.45 alpha: 1] range: line];
		start = NSMaxRange(line);
	}
	/* links: http(s)://, www., mailto: and bare addresses, to the first space or closing bracket */
	NSCharacterSet *stop = [NSCharacterSet characterSetWithCharactersInString: @" \t\r\n<>\"()[]{}"];
	static NSString *starts[] = { @"https://", @"http://", @"www.", @"mailto:" };
	unsigned k;
	for (k = 0; k < 4; k++) {
		NSRange r = NSMakeRange(0, n);
		for (;;) {
			NSRange f = [t rangeOfString: starts[k] options: NSCaseInsensitiveSearch range: r];
			if (f.location == NSNotFound)
				break;
			/* "www." inside a link already found */
			if (f.location > 0 && ![stop characterIsMember: [t characterAtIndex: f.location - 1]] && k == 2) {
				r = NSMakeRange(NSMaxRange(f), n - NSMaxRange(f));
				continue;
			}
			NSUInteger e = f.location;
			while (e < n && ![stop characterIsMember: [t characterAtIndex: e]])
				e++;
			/* a sentence's full stop or comma is not part of it */
			while (e > NSMaxRange(f) && [@".,;:!?'" rangeOfString: [t substringWithRange: NSMakeRange(e - 1, 1)]].location != NSNotFound)
				e--;
			if (e > NSMaxRange(f)) {
				NSString *u = [t substringWithRange: NSMakeRange(f.location, e - f.location)];
				if (k == 2)
					u = [@"http://" stringByAppendingString: u];
				if ([as attribute: NSLinkAttributeName atIndex: f.location effectiveRange: NULL] == nil) {
					NSRange lr = NSMakeRange(f.location, e - f.location);
					[as addAttribute: NSLinkAttributeName value: u range: lr];
					[as addAttribute: NSForegroundColorAttributeName value: MailQuoteColor(1) range: lr];
					[as addAttribute: NSUnderlineStyleAttributeName value: [NSNumber numberWithInt: NSUnderlineStyleSingle] range: lr];
				}
			}
			r = NSMakeRange(e, n - e);
		}
	}
	[as endEditing];
}

/* A table's rows, a tab between their cells: each column starts where the widest cell before it ends, so the
 * columns line up. A cell wider than MAX_COLUMN leaves its row's later cells at the next stop. Nested tables come
 * later in the runs, and their rows take their own stops. */
#define MAX_COLUMN 260.0
#define COLUMN_GAP 18.0
static void
align_table(NSMutableAttributedString *as, NSRange r)
{
	NSString *s = [as string];
	NSMutableArray *widths = [NSMutableArray array];
	NSMutableArray *rows = [NSMutableArray array];
	NSUInteger i = r.location;
	while (i < NSMaxRange(r)) {
		NSRange line = [s lineRangeForRange: NSMakeRange(i, 0)];
		NSRange body = NSIntersectionRange(line, r);
		i = NSMaxRange(line) > i ? NSMaxRange(line) : i + 1;
		if ([s rangeOfString: @"\t" options: 0 range: body].location == NSNotFound) {
			continue;
		}
		[rows addObject: [NSValue valueWithRange: line]];
		/* the cells but the last: the last ends the row, its width sets no stop */
		NSUInteger c = body.location, col = 0;
		while (c < NSMaxRange(body)) {
			NSRange tab = [s rangeOfString: @"\t" options: 0 range: NSMakeRange(c, NSMaxRange(body) - c)];
			if (tab.location == NSNotFound) {
				break;
			}
			CGFloat w = MIN(MAX_COLUMN, ceil([[as attributedSubstringFromRange: NSMakeRange(c, tab.location - c)] size].width));
			if (col < [widths count]) {
				w = MAX(w, [[widths objectAtIndex: col] doubleValue]);
				[widths replaceObjectAtIndex: col withObject: [NSNumber numberWithDouble: w]];
			} else {
				[widths addObject: [NSNumber numberWithDouble: w]];
			}
			col++;
			c = NSMaxRange(tab);
		}
	}
	if ([rows count] == 0) {
		return;
	}
	NSMutableArray *stops = [NSMutableArray array];
	CGFloat x = 0;
	NSEnumerator *we = [widths objectEnumerator];
	NSNumber *w;
	while ((w = [we nextObject]) != nil) {
		x += [w doubleValue] + COLUMN_GAP;
		[stops addObject: [[[NSTextTab alloc] initWithType: NSLeftTabStopType location: x] autorelease]];
	}
	NSEnumerator *re = [rows objectEnumerator];
	NSValue *v;
	while ((v = [re nextObject]) != nil) {
		NSRange line = [v rangeValue];
		NSParagraphStyle *old = [as attribute: NSParagraphStyleAttributeName atIndex: line.location effectiveRange: NULL];
		NSMutableParagraphStyle *ps = [[(old ? old : [NSParagraphStyle defaultParagraphStyle]) mutableCopy] autorelease];
		CGFloat lead = [ps headIndent];
		NSMutableArray *moved = [NSMutableArray array];
		NSEnumerator *se = [stops objectEnumerator];
		NSTextTab *t;
		while ((t = [se nextObject]) != nil) {
			[moved addObject: [[[NSTextTab alloc] initWithType: NSLeftTabStopType location: [t location] + lead] autorelease]];
		}
		[ps setTabStops: moved];
		[as addAttribute: NSParagraphStyleAttributeName value: ps range: line];
	}
}

/* HTML shown as text keeps its emphasis: bold and italic, headings larger and bold, links on their words, quotes
 * indented; on the text where it stands in the body (not at all if it is not there as such) */
static void
style_html(NSMutableAttributedString *as, NSString *html)
{
	NSString *t = nil;
	NSArray *runs = MailHTMLStyleRuns(html, &t);
	if ([runs count] == 0 || [t length] == 0) {
		return;
	}
	NSRange at = [[as string] rangeOfString: t];
	if (at.location == NSNotFound) {
		return;
	}
	NSFontManager *fm = [NSFontManager sharedFontManager];
	NSColor *blue = [NSColor colorWithCalibratedRed: 0.16 green: 0.42 blue: 0.80 alpha: 1];
	NSMutableParagraphStyle *indent = [[[NSParagraphStyle defaultParagraphStyle] mutableCopy] autorelease];
	[indent setFirstLineHeadIndent: 16];
	[indent setHeadIndent: 16];
	[as beginEditing];
	NSEnumerator *e = [runs objectEnumerator];
	NSDictionary *run;
	while ((run = [e nextObject]) != nil) {
		NSRange r = [[run objectForKey: @"Range"] rangeValue];
		NSString *kind = [run objectForKey: @"Kind"];
		r.location += at.location;
		if (NSMaxRange(r) > [as length]) {
			continue;
		}
		if ([kind isEqualToString: @"link"]) {
			[as addAttribute: NSLinkAttributeName value: [run objectForKey: @"Value"] range: r];
			[as addAttribute: NSForegroundColorAttributeName value: blue range: r];
			[as addAttribute: NSUnderlineStyleAttributeName value: [NSNumber numberWithInt: NSUnderlineStyleSingle] range: r];
			continue;
		}
		if ([kind isEqualToString: @"quote"]) {
			[as addAttribute: NSParagraphStyleAttributeName value: indent range: r];
			[as addAttribute: NSForegroundColorAttributeName value: blue range: r];
			continue;
		}
		if ([kind isEqualToString: @"table"]) {
			continue;	/* after the fonts, which its columns are measured in */
		}
		/* the fonts of the run (a fallback font for other scripts among them), each made bold, italic or larger */
		int level = [kind isEqualToString: @"heading"] ? [[run objectForKey: @"Value"] intValue] : 0;
		CGFloat scale = level == 1 ? 1.5 : level == 2 ? 1.3 : level == 3 ? 1.15 : 1.0;
		NSUInteger i = r.location;
		while (i < NSMaxRange(r)) {
			NSRange fr;
			NSFont *f = [as attribute: NSFontAttributeName atIndex: i longestEffectiveRange: &fr inRange: r];
			if (f != nil) {
				NSFont *g = [kind isEqualToString: @"italic"] ? [fm convertFont: f toHaveTrait: NSItalicFontMask]
				    : [fm convertFont: f toHaveTrait: NSBoldFontMask];
				if (scale > 1) {
					g = [fm convertFont: g toSize: floor([g pointSize] * scale)];
				}
				if (g != nil) {
					[as addAttribute: NSFontAttributeName value: g range: fr];
				}
			}
			i = NSMaxRange(fr) > i ? NSMaxRange(fr) : i + 1;
		}
	}
	e = [runs objectEnumerator];
	while ((run = [e nextObject]) != nil) {
		NSRange r = [[run objectForKey: @"Range"] rangeValue];
		r.location += at.location;
		if ([[run objectForKey: @"Kind"] isEqualToString: @"table"] && NSMaxRange(r) <= [as length]) {
			align_table(as, r);
		}
	}
	[as endEditing];
}

- (void) highlightWords: (NSArray *)words
{
	NSTextStorage *ts = [text textStorage];
	NSString *s = [ts string];
	NSColor *marker = [NSColor colorWithCalibratedRed: 1.0 green: 0.93 blue: 0.35 alpha: 1];
	NSRange first = NSMakeRange(NSNotFound, 0);
	/* searched folded, since GNUstep base finds nothing when case and diacritic insensitive search are
	 * combined; the ranges hold for the text only while folding keeps its length */
	NSStringCompareOptions o = NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch;
	NSString *f0 = [s stringByFoldingWithOptions: o locale: nil];
	BOOL fold = [f0 length] == [s length];
	NSString *hay = fold ? f0 : s;
	NSEnumerator *e = [words objectEnumerator];
	NSString *w;
	[ts beginEditing];
	while ((w = [e nextObject]) != nil) {
		if ([w length] < 2) {
			continue;	/* one letter would mark half the text */
		}
		NSRange at = NSMakeRange(0, [s length]);
		while (at.length > 0) {
			NSRange f = fold ? [hay rangeOfString: [w stringByFoldingWithOptions: o locale: nil] options: 0 range: at]
				: [hay rangeOfString: w options: NSCaseInsensitiveSearch range: at];
			if (f.location == NSNotFound) {
				break;
			}
			[ts addAttribute: NSBackgroundColorAttributeName value: marker range: f];
			if (first.location == NSNotFound || f.location < first.location) {
				first = f;
			}
			at = NSMakeRange(NSMaxRange(f), [s length] - NSMaxRange(f));
		}
	}
	[ts endEditing];
	if (first.location != NSNotFound) {
		[text scrollRangeToVisible: first];
	}
}

/* ---- Unsubscribe ---- */

- (void) setLabels: (NSArray *)l
{
	ASSIGN(labelsShown, [l count] ? l : nil);
	[(MailHeaderView *)header setLabels: l];
	[self layoutAttachments];
}

- (void) setParsed: (MailParsedMessage *)p
{
	ASSIGN(shown, p);
	NSString *b = [[p bcc] length] ? [p bcc] : nil;
	if ([p priority] != priorityShown || (b != bccShown && ![b isEqualToString: bccShown])) {
		priorityShown = [p priority];
		ASSIGN(bccShown, b);
		[self layoutAttachments];
	}
	BOOL can = [p unsubscribeURL] != nil || [p unsubscribeMailto] != nil;
	if (can && unsubButton == nil) {
		/* a small button, as it sits in the header beside small text */
		unsubButton = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 100, METRICS_BUTTON_SMALL_HEIGHT)];
		[unsubButton setTitle: NSLocalizedString(@"Unsubscribe", nil)];
		[unsubButton setBezelStyle: NSRoundedBezelStyle];
		[[unsubButton cell] setControlSize: NSSmallControlSize];
		[unsubButton setFont: METRICS_FONT_SYSTEM_REGULAR_11];
		[unsubButton setTarget: self];
		[unsubButton setAction: @selector(unsubscribe:)];
		[unsubButton setAutoresizingMask: NSViewMinXMargin];
		[unsubButton setToolTip: NSLocalizedString(@"Ask the sender to stop sending this list (List-Unsubscribe)", nil)];
		[self addSubview: unsubButton];
	}
	/* beside the subject, the header's second line */
	[unsubButton setFrameOrigin: NSMakePoint(NSWidth([self bounds]) - 116,
	    HEADER_TOP + HEADER_LINE + floor((HEADER_LINE - METRICS_BUTTON_SMALL_HEIGHT) / 2) - 1)];
	[unsubButton setHidden: !can];
}

- (void) unsubscribe: (id)sender
{
	MailParsedMessage *p = shown;
	NSString *who = [msg sender] ? [msg sender] : @"this sender";
	if (p == nil || NSRunAlertPanel(NSLocalizedString(@"Unsubscribe?", nil), NSLocalizedString(@"Ask %@ to stop sending you this mail?", nil), NSLocalizedString(@"Unsubscribe", nil), NSLocalizedString(@"Cancel", nil),
	    nil, who) != NSAlertDefaultReturn) {
		return;
	}
	if ([p unsubscribeOneClick]) {
		/* RFC 8058: a POST does it, nothing to open */
		NSString *url = [[p unsubscribeURL] copy];
		[unsubButton setEnabled: NO];
		[unsubButton setTitle: NSLocalizedString(@"Unsubscribing…", nil)];
		dispatch_async(dispatch_get_global_queue(0, 0), ^{
			int status = 0;
			NSString *err = nil;
			NSDictionary *d = MailPostForm(url, [NSDictionary dictionaryWithObject: @"One-Click" forKey: @"List-Unsubscribe"],
			    &status, &err);
			BOOL ok = d != nil && status >= 200 && status < 300;
			[err retain];
			MailRunOnMain(^{
				[unsubButton setEnabled: YES];
				[unsubButton setTitle: NSLocalizedString(@"Unsubscribe", nil)];
				if (ok)
					[unsubButton setHidden: YES];
				NSRunAlertPanel(ok ? NSLocalizedString(@"Unsubscribed", nil) : NSLocalizedString(@"Not Unsubscribed", nil), ok ? NSLocalizedString(@"The sender was asked to stop sending this mail.", nil)
				    : NSLocalizedString(@"The request failed (%@).", nil), @"OK", nil, nil, err ? err : [NSString stringWithFormat: NSLocalizedString(@"HTTP %d", nil), status]);
				[err release];
				[url release];
			});
		});
		return;
	}
	if ([p unsubscribeMailto]) {	/* a message to the list's address, ready to send */
		id d = [NSApp delegate];
		if ([d respondsToSelector: @selector(application:openFile:)])
			[d application: NSApp openFile: [p unsubscribeMailto]];
		return;
	}
	[self openLink: [p unsubscribeURL]];	/* the list's own page, in the browser */
}

/* a link in the plain text */
- (BOOL) textView: (NSTextView *)tv clickedOnLink: (id)link atIndex: (NSUInteger)i
{
	NSString *u = [link isKindOfClass: [NSURL class]] ? [link absoluteString] : [link description];
	[self openLink: u];
	return YES;
}

/* a link from the text or the Unsubscribe button: mailto in a new message, the web in the browser */
- (void) openLink: (NSString *)url
{
	if ([[url lowercaseString] hasPrefix: @"mailto:"]) {
		id d = [NSApp delegate];
		if ([d respondsToSelector: @selector(application:openFile:)])
			[d application: NSApp openFile: url];
		return;
	}
	NSURL *u = [NSURL URLWithString: url];
	if (u != nil && ([[[u scheme] lowercaseString] isEqualToString: @"http"] || [[[u scheme] lowercaseString] isEqualToString: @"https"]))
		[[NSWorkspace sharedWorkspace] openURL: u];
}

- (void) showMessage: (MailMessageInfo *)m body: (NSString *)body attachments: (NSArray *)att
                html: (NSString *)html inlineParts: (NSDictionary *)parts
{
	/* no HTML engine yet: the body is the HTML as text (with its emphasis) when the message has no plain part */
	ASSIGN(msg, m);
	ASSIGN(attachments, att);
	[(MailHeaderView *)header setMessage: m];
	priorityShown = 0;	/* -setParsed: gives it and the Bcc, when there is a message to read them from */
	DESTROY(bccShown);
	[self layoutAttachments];
	NSDictionary *attrs = [NSDictionary dictionaryWithObjectsAndKeys: MailMessageFont(), NSFontAttributeName,
	    [NSColor blackColor], NSForegroundColorAttributeName, nil];
	NSMutableAttributedString *as = [[MailDisplayString(body ? body : @"", attrs) mutableCopy] autorelease];
	MailStyleBody(as);
	if ([html length] > 0) {
		style_html(as, html);
	}
	/* attached pictures under the text (at most the pane's width) */
	NSEnumerator *ie = [att objectEnumerator];
	MailAttachment *ia;
	CGFloat maxW = MAX(120, NSWidth([self bounds]) - 60);
	int shownImages = 0;
	while ((ia = [ie nextObject]) != nil && shownImages < 8) {
		NSString *t = [[ia mimeType] lowercaseString];
		if (![t hasPrefix: @"image/"] || [[ia data] length] > 8 * 1024 * 1024)
			continue;
		NSImage *img = [[[NSImage alloc] initWithData: [ia data]] autorelease];
		if (img == nil || [img size].width < 1)
			continue;
		NSSize sz = [img size];
		if (sz.width > maxW) {
			sz = NSMakeSize(maxW, floor(sz.height * maxW / sz.width));
			[img setScalesWhenResized: YES];
			[img setSize: sz];
		}
		NSTextAttachmentCell *cell = [[[NSTextAttachmentCell alloc] initImageCell: img] autorelease];
		NSTextAttachment *ta = [[[NSTextAttachment alloc] init] autorelease];
		[ta setAttachmentCell: cell];
		[as appendAttributedString: [[[NSAttributedString alloc] initWithString: @"\n\n" attributes: attrs] autorelease]];
		[as appendAttributedString: [NSAttributedString attributedStringWithAttachment: ta]];
		shownImages++;
	}
	NSString *headers = [[NSUserDefaults standardUserDefaults] boolForKey: @"MailShowAllHeaders"] ? raw_header_text(m) : nil;
	if ([headers length]) {
		NSFont *fixed = [NSFont userFixedPitchFontOfSize: 11];
		NSDictionary *ha = [NSDictionary dictionaryWithObjectsAndKeys: fixed ? fixed : [NSFont systemFontOfSize: 11],
		    NSFontAttributeName, gray(), NSForegroundColorAttributeName, nil];
		[as insertAttributedString: [[[NSAttributedString alloc] initWithString:
		    [headers stringByAppendingString: @"\n\n"] attributes: ha] autorelease] atIndex: 0];
	}
	[[text textStorage] setAttributedString: as];
	[text setDelegate: (id)self];
	[text scrollRangeToVisible: NSMakeRange(0, 0)];
	[header setHidden: NO];
	[attachBar setHidden: [att count] == 0];
	[scroll setHidden: NO];
	[empty setHidden: YES];
	[self setNeedsDisplay: YES];
}


- (BOOL) scrollPage: (BOOL)down
{
	NSClipView *clip = [scroll contentView];
	NSRect vis = [clip documentVisibleRect];
	CGFloat docH = NSHeight([[scroll documentView] frame]);
	/* the text view can be taller than its text (a longer message was shown in it before): the text is what counts */
	if ([scroll documentView] == text) {
		NSLayoutManager *lm = [text layoutManager];
		[lm ensureLayoutForTextContainer: [text textContainer]];
		CGFloat used = NSMaxY([lm usedRectForTextContainer: [text textContainer]]) + [text textContainerOrigin].y +
		    [text textContainerInset].height;
		docH = MIN(docH, MAX(used, NSHeight(vis)));
	}
	/* a line of the old page stays in sight, to read on from */
	CGFloat page = MAX(NSHeight(vis) - 24, 20), y;
	if (down) {
		if (NSMaxY(vis) >= docH - 1) {
			return NO;
		}
		y = MIN(NSMinY(vis) + page, docH - NSHeight(vis));
	} else {
		if (NSMinY(vis) <= 0) {
			return NO;
		}
		y = MAX(NSMinY(vis) - page, 0);
	}
	[clip scrollToPoint: [clip constrainScrollPoint: NSMakePoint(NSMinX(vis), y)]];
	[scroll reflectScrolledClipView: clip];
	return YES;
}
@end

/* ---- windows with a fixed Tab order ---- */

/* the view after (step 1) or before (step -1) v in order, or nil if v is not in it */
static NSView *
step_in(NSArray *order, NSView *v, int step)
{
	NSUInteger i, n = [order count];
	/* the shared field editor stands for the text field it is editing */
	if ([v isKindOfClass: [NSTextView class]] && [(NSTextView *)v isFieldEditor] && [[(NSTextView *)v delegate] isKindOfClass: [NSView class]])
		v = (NSView *)[(NSTextView *)v delegate];
	if (![v isKindOfClass: [NSView class]])
		return nil;
	if (MailDebug())
		NSLog(@"Mail: Tab order step %d from %@ at y=%.0f", step, [v class], NSMinY([v frame]));
	for (i = 0; i < n; i++) {
		NSView *o = [order objectAtIndex: i];
		/* v may be the view itself or something inside it (an NSTextView in its scroll view) */
		if (o == v || [v isDescendantOf: o] || [o isDescendantOf: v]) {
			/* skip what cannot take typing now, as the password under OAuth: Tab would stay put */
			NSUInteger k;
			for (k = 1; k < n; k++) {
				NSView *c = [order objectAtIndex: (i + n + step * (int)k) % n];
				if (![c isHiddenOrHasHiddenAncestor] && (![c isKindOfClass: [NSControl class]] || [(NSControl *)c isEnabled])) {
					return c;
				}
			}
			return o;
		}
	}
	return nil;
}

#define KEY_ORDER_METHODS \
- (void) dealloc { [keyOrder release]; [super dealloc]; } \
- (void) setKeyOrder: (NSArray *)views { ASSIGN(keyOrder, views); } \
- (void) selectKeyViewFollowingView: (NSView *)v \
{ \
	NSView *n = step_in(keyOrder, v, 1); \
	if (n) [self makeFirstResponder: n]; else [super selectKeyViewFollowingView: v]; \
} \
- (void) selectKeyViewPrecedingView: (NSView *)v \
{ \
	NSView *n = step_in(keyOrder, v, -1); \
	if (n) [self makeFirstResponder: n]; else [super selectKeyViewPrecedingView: v]; \
} \
- (void) selectNextKeyView: (id)sender \
{ \
	NSView *n = step_in(keyOrder, (NSView *)[self firstResponder], 1); \
	if (n) [self makeFirstResponder: n]; else [super selectNextKeyView: sender]; \
} \
- (void) selectPreviousKeyView: (id)sender \
{ \
	NSView *n = step_in(keyOrder, (NSView *)[self firstResponder], -1); \
	if (n) [self makeFirstResponder: n]; else [super selectPreviousKeyView: sender]; \
}

@implementation MailKeyOrderWindow
KEY_ORDER_METHODS
@end

@implementation MailKeyOrderPanel
KEY_ORDER_METHODS
@end

/* ---- small questions ---- */

@interface MailAsker : NSObject
@end
@implementation MailAsker
- (void) ok: (id)s { [NSApp stopModalWithCode: NSOKButton]; }
- (void) cancel: (id)s { [NSApp stopModalWithCode: NSCancelButton]; }
@end

/* a panel with a line of text, a control, Cancel and OK; runs it modally */
static NSInteger
run_question(NSString *title, NSString *message, NSView *control, NSString *okTitle)
{
	const CGFloat W = 420, side = METRICS_CONTENT_SIDE_MARGIN, ch = METRICS_TEXT_INPUT_FIELD_HEIGHT;
	const CGFloat H = METRICS_CONTENT_TOP_MARGIN + 18 + METRICS_SPACE_8 + ch + METRICS_SPACE_20 + METRICS_BUTTON_HEIGHT +
	    METRICS_CONTENT_BOTTOM_MARGIN;
	NSRect v = [[NSScreen mainScreen] visibleFrame];
	NSRect r = NSMakeRect(floor(NSMidX(v) - W / 2), floor(NSMidY(v)), W, H);
	NSPanel *p = [[NSPanel alloc] initWithContentRect: r styleMask: NSTitledWindowMask backing: NSBackingStoreBuffered defer: NO];
	MailAsker *a = [[MailAsker alloc] init];
	[p setTitle: title];
	[p setHidesOnDeactivate: NO];
	NSView *cv = [p contentView];
	CGFloat y = H - METRICS_CONTENT_TOP_MARGIN - 18;
	NSTextField *l = [[[NSTextField alloc] initWithFrame: NSMakeRect(side, y, W - 2 * side, 18)] autorelease];
	[l setStringValue: message];
	[l setFont: METRICS_FONT_SYSTEM_REGULAR_13];
	[l setEditable: NO];
	[l setSelectable: NO];
	[l setBezeled: NO];
	[l setDrawsBackground: NO];
	[cv addSubview: l];
	y -= METRICS_SPACE_8 + ch;
	/* a pop-up is a button: 20 px, in the middle of the field's height */
	if ([control isKindOfClass: [NSPopUpButton class]]) {
		[control setFrame: NSMakeRect(side, y + (ch - METRICS_BUTTON_HEIGHT) / 2, W - 2 * side, METRICS_BUTTON_HEIGHT)];
	} else {
		[control setFrame: NSMakeRect(side, y, W - 2 * side, ch)];
	}
	[cv addSubview: control];
	NSButton *ok = MailPushButton(okTitle ? okTitle : @"OK", a, @selector(ok:));
	[ok setKeyEquivalent: @"\r"];
	NSButton *cancel = MailPushButton(NSLocalizedString(@"Cancel", nil), a, @selector(cancel:));
	[cancel setKeyEquivalent: @"\e"];
	MailPlaceButtons([NSArray arrayWithObjects: ok, cancel, nil], W - side, METRICS_CONTENT_BOTTOM_MARGIN);
	[cv addSubview: ok];
	[cv addSubview: cancel];
	[NSApp activateIgnoringOtherApps: YES];
	[p makeKeyAndOrderFront: nil];
	[p makeFirstResponder: control];
	[p display];
	NSInteger rc = [NSApp runModalForWindow: p];
	[p orderOut: nil];
	[p release];
	[a release];
	return rc;
}

NSString *
MailAskString(NSString *title, NSString *message, NSString *initial, NSString *okTitle)
{
	NSTextField *f = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 368, 24)] autorelease];
	[f setStringValue: initial ? initial : @""];
	NSInteger rc = run_question(title, message, f, okTitle);
	NSString *v = [[f stringValue] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
	return rc == NSOKButton && [v length] ? v : nil;
}

MailMailbox *
MailChooseMailbox(NSString *title, NSString *message, NSArray *mailboxes, NSString *okTitle)
{
	NSPopUpButton *pop = [[[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 368, 26) pullsDown: NO] autorelease];
	NSEnumerator *e = [mailboxes objectEnumerator];
	MailMailbox *m;
	while ((m = [e nextObject]) != nil) {
		NSString *indent = [@"" stringByPaddingToLength: (NSUInteger)[m depth] * 3 withString: @" " startingAtIndex: 0];
		[pop addItemWithTitle: [NSString stringWithFormat: @"%@%@", indent, [m displayName]]];
		[[pop lastItem] setRepresentedObject: m];
	}
	if ([mailboxes count] == 0)
		return nil;
	NSInteger rc = run_question(title, message, pop, okTitle);
	return rc == NSOKButton ? [[pop selectedItem] representedObject] : nil;
}

NSDate *
MailChooseSendTime(void)
{
	NSCalendarDate *now = [NSCalendarDate calendarDate];
	NSCalendarDate *today8 = [NSCalendarDate dateWithYear: [now yearOfCommonEra] month: [now monthOfYear] day: [now dayOfMonth]
	    hour: 8 minute: 0 second: 0 timeZone: [now timeZone]];
	NSCalendarDate *evening = [today8 dateByAddingYears: 0 months: 0 days: 0 hours: 10 minutes: 0 seconds: 0];
	if ([evening timeIntervalSinceNow] < 600)
		evening = [evening dateByAddingYears: 0 months: 0 days: 1 hours: 0 minutes: 0 seconds: 0];
	NSCalendarDate *tomorrow = [today8 dateByAddingYears: 0 months: 0 days: 1 hours: 0 minutes: 0 seconds: 0];
	int toMonday = (8 - [now dayOfWeek]) % 7;
	NSCalendarDate *monday = [today8 dateByAddingYears: 0 months: 0 days: toMonday ? toMonday : 7 hours: 0 minutes: 0 seconds: 0];
	NSArray *when = [NSArray arrayWithObjects: [NSDate dateWithTimeIntervalSinceNow: 3600], evening, tomorrow, monday, nil];
	NSArray *titles = [NSArray arrayWithObjects: NSLocalizedString(@"In an hour", nil), [NSString stringWithFormat: NSLocalizedString(@"This evening (%@)", nil), MailLongDate(evening)],
	    [NSString stringWithFormat: NSLocalizedString(@"Tomorrow morning (%@)", nil), MailLongDate(tomorrow)],
	    [NSString stringWithFormat: NSLocalizedString(@"Monday morning (%@)", nil), MailLongDate(monday)], NSLocalizedString(@"At a time I type…", nil), nil];
	NSPopUpButton *pop = [[[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 368, 26) pullsDown: NO] autorelease];
	[pop addItemsWithTitles: titles];
	if (run_question(NSLocalizedString(@"Send Later", nil), NSLocalizedString(@"Send the message:", nil), pop, NSLocalizedString(@"Schedule", nil)) != NSOKButton) {
		return nil;
	}
	NSInteger i = [pop indexOfSelectedItem];
	if (i >= 0 && i < (NSInteger)[when count])
		return [when objectAtIndex: i];
	NSString *typed = MailAskString(NSLocalizedString(@"Send Later", nil), NSLocalizedString(@"Date and time (YYYY-MM-DD HH:MM):", nil),
	    [tomorrow descriptionWithCalendarFormat: @"%Y-%m-%d %H:%M"], NSLocalizedString(@"Schedule", nil));
	NSCalendarDate *d = typed ? [NSCalendarDate dateWithString: typed calendarFormat: @"%Y-%m-%d %H:%M"] : nil;
	if (typed != nil && (d == nil || [d timeIntervalSinceNow] < 0)) {
		NSRunAlertPanel(NSLocalizedString(@"Send Later", nil), NSLocalizedString(@"“%@” is not a time to come (YYYY-MM-DD HH:MM).", nil), @"OK", nil, nil, typed);
		return nil;
	}
	return d;
}

NSDate *
MailChooseSnoozeTime(void)
{
	NSCalendarDate *now = [NSCalendarDate calendarDate];
	NSCalendarDate *today8 = [NSCalendarDate dateWithYear: [now yearOfCommonEra] month: [now monthOfYear] day: [now dayOfMonth]
	    hour: 8 minute: 0 second: 0 timeZone: [now timeZone]];
	NSCalendarDate *evening = [today8 dateByAddingYears: 0 months: 0 days: 0 hours: 10 minutes: 0 seconds: 0];
	if ([evening timeIntervalSinceNow] < 600)
		evening = [evening dateByAddingYears: 0 months: 0 days: 1 hours: 0 minutes: 0 seconds: 0];
	NSCalendarDate *tomorrow = [today8 dateByAddingYears: 0 months: 0 days: 1 hours: 0 minutes: 0 seconds: 0];
	int toMonday = (8 - [now dayOfWeek]) % 7;
	NSCalendarDate *monday = [today8 dateByAddingYears: 0 months: 0 days: toMonday ? toMonday : 7 hours: 0 minutes: 0 seconds: 0];
	NSArray *when = [NSArray arrayWithObjects: [NSDate dateWithTimeIntervalSinceNow: 3 * 3600], evening, tomorrow, monday, nil];
	NSArray *titles = [NSArray arrayWithObjects: NSLocalizedString(@"Later today (in 3 hours)", nil), [NSString stringWithFormat: NSLocalizedString(@"This evening (%@)", nil), MailLongDate(evening)],
	    [NSString stringWithFormat: NSLocalizedString(@"Tomorrow morning (%@)", nil), MailLongDate(tomorrow)],
	    [NSString stringWithFormat: NSLocalizedString(@"Next week (%@)", nil), MailLongDate(monday)], NSLocalizedString(@"At a time I type…", nil), nil];
	NSPopUpButton *pop = [[[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 368, 26) pullsDown: NO] autorelease];
	[pop addItemsWithTitles: titles];
	if (run_question(NSLocalizedString(@"Snooze", nil), NSLocalizedString(@"Bring it back:", nil), pop, NSLocalizedString(@"Snooze", nil)) != NSOKButton) {
		return nil;
	}
	NSInteger i = [pop indexOfSelectedItem];
	if (i >= 0 && i < (NSInteger)[when count])
		return [when objectAtIndex: i];
	NSString *typed = MailAskString(NSLocalizedString(@"Snooze", nil), NSLocalizedString(@"Date and time (YYYY-MM-DD HH:MM):", nil),
	    [tomorrow descriptionWithCalendarFormat: @"%Y-%m-%d %H:%M"], NSLocalizedString(@"Snooze", nil));
	NSCalendarDate *d = typed ? [NSCalendarDate dateWithString: typed calendarFormat: @"%Y-%m-%d %H:%M"] : nil;
	if (typed != nil && (d == nil || [d timeIntervalSinceNow] < 0)) {
		NSRunAlertPanel(NSLocalizedString(@"Snooze", nil), NSLocalizedString(@"“%@” is not a time to come (YYYY-MM-DD HH:MM).", nil), @"OK", nil, nil, typed);
		return nil;
	}
	return d;
}

int
MailChooseFollowUpDays(void)
{
	static const int days[] = { 1, 2, 3, 5, 7 };
	NSPopUpButton *pop = [[[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 368, 26) pullsDown: NO] autorelease];
	unsigned i;
	for (i = 0; i < 5; i++)
		[pop addItemWithTitle: days[i] == 1 ? NSLocalizedString(@"After a day", nil) : [NSString stringWithFormat: NSLocalizedString(@"After %d days", nil), days[i]]];
	[pop selectItemAtIndex: 2];
	if (run_question(NSLocalizedString(@"Remind Me If No Reply", nil), NSLocalizedString(@"If nobody answers, list it in Follow Up:", nil), pop, NSLocalizedString(@"Remind Me", nil)) != NSOKButton) {
		return 0;
	}
	return days[[pop indexOfSelectedItem]];
}
