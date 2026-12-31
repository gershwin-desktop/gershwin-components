/* MailWindow: the three-pane viewer (see MailWindow.h). */
#import "MailWindow.h"
#import "MailMessageWindow.h"
#import "MailRules.h"
#import "MailSmartMailboxPanel.h"
#import "MailSort.h"
#include <objc/runtime.h>
#include <string.h>
#import "MailCompose.h"
#import "MailUtil.h"
#import "MailOutbox.h"
#import "MailSnooze.h"
#import "MailAppearance.h"
#include <dispatch/dispatch.h>

#define SIDEBAR_W 200.0
#define LIST_W 340.0
#define STATUS_H 24.0	/* the bar under the mailboxes: +, the action menu, what is going on */
#define ACTIVITY_H 38.0	/* over it while mail is fetched: what, how many, a progress bar */
#define UNDO_H 32.0
#define ACTIVITY_DELAY 1.0	/* work shorter than this shows no bar, so a quick check does not flicker */
#define LIST_LIMIT 3000


/* the sidebar pane: the mailbox table over a status line */
@interface MailSidebarPane : NSView
@end
@implementation MailSidebarPane
- (void) drawRect: (NSRect)r
{
	[MailSourceListColor() set];
	NSRectFill(r);
	/* the bar along the bottom: a light gradient under a hairline, as the bars at the foot of source lists were */
	NSRect bar = NSMakeRect(0, 0, NSWidth([self bounds]), STATUS_H);
	if (NSIntersectsRect(r, bar)) {
		NSGradient *g = [[[NSGradient alloc] initWithStartingColor: [NSColor colorWithCalibratedWhite: 0.97 alpha: 1]
		    endingColor: [NSColor colorWithCalibratedWhite: 0.88 alpha: 1]] autorelease];
		[g drawInRect: bar angle: 270];
		[[NSColor colorWithCalibratedWhite: 0.68 alpha: 1] set];
		NSRectFill(NSMakeRect(0, STATUS_H - 1, NSWidth(bar), 1));
		/* a divider after each of the two buttons */
		[[NSColor colorWithCalibratedWhite: 0.74 alpha: 1] set];
		NSRectFill(NSMakeRect(32, 3, 1, STATUS_H - 7));
		NSRectFill(NSMakeRect(60, 3, 1, STATUS_H - 7));
	}
}
@end

/* the list's pane: while searching, a scope bar over the list says where and in what to look */
#define SCOPE_H 26
@interface MailListPane : NSView
{
	NSView *bar, *content;
}
- (id) initWithFrame: (NSRect)f bar: (NSView *)b content: (NSView *)c;
- (void) setShowsBar: (BOOL)shows;
@end
@implementation MailListPane
- (id) initWithFrame: (NSRect)f bar: (NSView *)b content: (NSView *)c
{
	if ((self = [super initWithFrame: f]) != nil) {
		bar = b;
		content = c;
		[self addSubview: content];
		[self addSubview: bar];
		[bar setHidden: YES];
		/* the override below lays the bar and the list out, not their masks */
		[self setAutoresizesSubviews: YES];
		[self resizeSubviewsWithOldSize: f.size];
	}
	return self;
}
- (void) resizeSubviewsWithOldSize: (NSSize)old
{
	NSRect b = [self bounds];
	CGFloat top = [bar isHidden] ? 0 : SCOPE_H;
	[bar setFrame: NSMakeRect(0, NSHeight(b) - SCOPE_H, NSWidth(b), SCOPE_H)];
	[content setFrame: NSMakeRect(0, 0, NSWidth(b), NSHeight(b) - top)];
}
- (void) setShowsBar: (BOOL)shows
{
	if ([bar isHidden] == !shows) {
		return;
	}
	[bar setHidden: !shows];
	[self resizeSubviewsWithOldSize: [self bounds].size];
	[self setNeedsDisplay: YES];
}
@end

/* the scope bar: a light gradient over a hairline, as the bars across the top of a search's results were */
@interface MailScopeBar : NSView
@end
@implementation MailScopeBar
- (void) drawRect: (NSRect)r
{
	NSRect b = [self bounds];
	NSGradient *g = [[[NSGradient alloc] initWithStartingColor: [NSColor colorWithCalibratedWhite: 0.93 alpha: 1]
	    endingColor: [NSColor colorWithCalibratedWhite: 0.84 alpha: 1]] autorelease];
	[g drawInRect: b angle: 270];
	[[NSColor colorWithCalibratedWhite: 0.62 alpha: 1] set];
	NSRectFill(NSMakeRect(0, 0, NSWidth(b), 1));
}
- (BOOL) isFlipped { return NO; }
@end

/* the field each segment of the scope bar's second control narrows to (nil: the entire message) */
static NSString *
scope_field(NSInteger segment)
{
	switch (segment) {
	case 1: return @"from";
	case 2: return @"to";
	case 3: return @"subject";
	default: return nil;
	}
}

static NSSegmentedControl *
scope_control(NSArray *labels, id target, SEL action)
{
	NSSegmentedControl *c = [[[NSSegmentedControl alloc] initWithFrame: NSZeroRect] autorelease];
	NSUInteger i;
	[[c cell] setControlSize: NSSmallControlSize];
	[c setFont: [NSFont systemFontOfSize: [NSFont smallSystemFontSize]]];
	[c setSegmentCount: [labels count]];
	for (i = 0; i < [labels count]; i++) {
		NSString *l = [labels objectAtIndex: i];
		[c setLabel: l forSegment: i];
		[c setWidth: [l sizeWithAttributes: [NSDictionary dictionaryWithObject: [c font] forKey: NSFontAttributeName]].width + 18
		    forSegment: i];
	}
	[c setSelectedSegment: 0];
	[c setTarget: target];
	[c setAction: action];
	[c sizeToFit];
	return c;
}

/* a glyph button of the bar under the mailboxes; its menu comes up under it on a press */
static NSButton *
bar_button(NSString *icon, NSString *tip, CGFloat x, id target, SEL action)
{
	NSButton *b = [[[NSButton alloc] initWithFrame: NSMakeRect(x, 0, 28, STATUS_H - 1)] autorelease];
	[b setBordered: NO];
	[b setImage: MailIcon(icon)];
	[b setImagePosition: NSImageOnly];
	[b setToolTip: tip];
	[b setTarget: target];
	[b setAction: action];
	[b setAutoresizingMask: NSViewMaxXMargin | NSViewMaxYMargin];
	return b;
}

/* a header that shows a glyph instead of a title, drawn after the theme drew the header itself */
@interface MailGlyphHeaderCell : NSTableHeaderCell
{
	NSImage *glyph;
}
- (void) setGlyph: (NSImage *)g;
@end

@implementation MailGlyphHeaderCell
- (void) dealloc
{
	[glyph release];
	[super dealloc];
}

- (id) copyWithZone: (NSZone *)z
{
	MailGlyphHeaderCell *c = [super copyWithZone: z];
	c->glyph = [glyph retain];
	return c;
}

- (void) setGlyph: (NSImage *)g
{
	ASSIGN(glyph, g);
}

- (void) drawWithFrame: (NSRect)f inView: (NSView *)v
{
	[super drawWithFrame: f inView: v];
	CGFloat side = 11;
	NSRect r = NSMakeRect(floor(NSMidX(f) - side / 2), floor(NSMidY(f) - side / 2), side, side);
	[glyph drawInRect: r fromRect: NSZeroRect operation: NSCompositeSourceOver fraction: 0.6 respectFlipped: YES hints: nil];
}
@end

@implementation MailWindow


/* the toolbar: icons only, the tools of a group the touching segments of one control, as the toolbars of the
 * desktop's other viewers */
/* (selectors by name: a selector is not a constant this runtime can put in a static table) */
static const struct { NSString *icon, *label, *tip; NSString *action; int group; } tools[] = {
	{ @"getmail", GSLocalizedStaticString(@"Get Mail", @""), GSLocalizedStaticString(@"Get new mail for all accounts", @""), @"getMail:", 0 },
	{ @"delete", GSLocalizedStaticString(@"Delete", @""), GSLocalizedStaticString(@"Move the selected messages to the Trash", @""), @"deleteMessages:", 1 },
	{ @"junk", GSLocalizedStaticString(@"Junk", @""), GSLocalizedStaticString(@"Mark the selected messages as junk mail", @""), @"markJunk:", 1 },
	{ @"archive", GSLocalizedStaticString(@"Archive", @""), GSLocalizedStaticString(@"Move the selected messages to the Archive", @""), @"archive:", 1 },
	{ @"reply", GSLocalizedStaticString(@"Reply", @""), GSLocalizedStaticString(@"Reply to the sender", @""), @"reply:", 2 },
	{ @"replyall", GSLocalizedStaticString(@"Reply All", @""), GSLocalizedStaticString(@"Reply to the sender and all recipients", @""), @"replyAll:", 2 },
	{ @"forward", GSLocalizedStaticString(@"Forward", @""), GSLocalizedStaticString(@"Forward the message", @""), @"forward:", 2 },
	{ @"compose", GSLocalizedStaticString(@"New Message", @""), GSLocalizedStaticString(@"Write a new message", @""), @"compose:", 3 },
	{ @"flag", GSLocalizedStaticString(@"Flag", @""), GSLocalizedStaticString(@"Flag or unflag the selected messages", @""), @"toggleFlag:", 4 },
};
static NSString *const kSearchItem = @"MailSearch";

/* a tool's action as the @selector constant validateAction: compares with: NSSelectorFromString gives a selector of
 * the same name that does not compare equal to it on this runtime, so every button would always be enabled */
static SEL
tool_action(unsigned i)
{
	SEL all[] = { @selector(getMail:), @selector(deleteMessages:), @selector(markJunk:), @selector(archive:),
	    @selector(reply:), @selector(replyAll:), @selector(forward:), @selector(compose:), @selector(toggleFlag:) };
	unsigned k;
	for (k = 0; k < sizeof(all) / sizeof(all[0]); k++) {
		if (strcmp(sel_getName(all[k]), [tools[i].action UTF8String]) == 0) {
			return all[k];
		}
	}
	return NSSelectorFromString(tools[i].action);
}
#define TOOL_COUNT (sizeof(tools) / sizeof(tools[0]))

/* the first tool of a group names the group's toolbar item */
static BOOL
starts_group(unsigned i)
{
	return i == 0 || tools[i].group != tools[i - 1].group;
}

- (MailTable *) makeTable: (id)cell rowHeight: (CGFloat)h sidebar: (BOOL)sb
{
	MailTable *t = [[MailTable alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
	NSTableColumn *c = [[[NSTableColumn alloc] initWithIdentifier: @"main"] autorelease];
	[c setDataCell: cell];
	[c setEditable: NO];
	[c setResizingMask: NSTableColumnAutoresizingMask];
	[t addTableColumn: c];
	[t setHeaderView: nil];
	[t setCornerView: nil];
	[t setRowHeight: h];
	[t setIntercellSpacing: NSMakeSize(0, 0)];
	[t setColumnAutoresizingStyle: NSTableViewUniformColumnAutoresizingStyle];
	[t setAllowsEmptySelection: YES];
	[t setAllowsMultipleSelection: !sb];
	[t setSidebarStyle: sb];
	[t setDataSource: (id)self];
	[t setDelegate: (id)self];
	if (sb)
		[t registerForDraggedTypes: [NSArray arrayWithObject: @"MailMessageRows"]];
	else
		/* messages dragged out of Mail are copies: the files of the drag */
		[t setDraggingSourceOperationMask: NSDragOperationCopy forLocal: NO];
	return t;
}

static NSScrollView *
scroller_for(NSTableView *t, NSRect r)
{
	NSScrollView *s = [[[NSScrollView alloc] initWithFrame: r] autorelease];
	[s setHasVerticalScroller: YES];
	[s setAutohidesScrollers: YES];
	[s setBorderType: NSNoBorder];
	[s setDocumentView: t];
	[s setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
	[t setFrameSize: NSMakeSize([s contentSize].width, NSHeight([t frame]))];
	[[[t tableColumns] objectAtIndex: 0] setWidth: [s contentSize].width];
	return s;
}

- (id) initWithSessions: (NSArray *)s
{
	if ((self = [super init]) == nil)
		return nil;
	sessions = [s retain];
	sidebarItems = [[NSMutableArray alloc] init];
	buttons = [[NSMutableDictionary alloc] init];

	NSRect fr = NSMakeRect(80, 80, 1120, 700);
	NSRect screen = [[NSScreen mainScreen] visibleFrame];
	if (NSWidth(screen) > 0) {
		fr.size.width = MIN(fr.size.width, NSWidth(screen) - 40);
		fr.size.height = MIN(fr.size.height, NSHeight(screen) - 60);
		fr.origin.x = NSMinX(screen) + (NSWidth(screen) - NSWidth(fr)) / 2;
		fr.origin.y = NSMinY(screen) + (NSHeight(screen) - NSHeight(fr)) / 2;
	}
	window = [[NSWindow alloc] initWithContentRect: fr
	    styleMask: NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask | NSResizableWindowMask
	    backing: NSBackingStoreBuffered defer: NO];
	[window setReleasedWhenClosed: NO];
	[window setTitle: NSLocalizedString(@"Mail", nil)];
	[window setDelegate: self];
	[window setMinSize: NSMakeSize(760, 400)];
	[window setFrameAutosaveName: @"MailViewer"];

	/* the toolbar: Get Mail | Delete, Junk, Archive | Reply, Reply All, Forward | New Message | Flag, then Search */
	unsigned i, k;
	for (i = 0; i < TOOL_COUNT; i = k) {
		NSMutableArray *icons = [NSMutableArray array], *tips = [NSMutableArray array];
		for (k = i; k < TOOL_COUNT && tools[k].group == tools[i].group; k++) {
			[icons addObject: tools[k].icon];
			[tips addObject: NSLocalizedString(tools[k].tip, nil)];
		}
		/* the tag is the index of the group's first tool; a segment adds its own index */
		NSSegmentedControl *c = MailToolGroup(icons, tips, self, @selector(toolClicked:));
		[c setTag: i];
		for (k = i; k < TOOL_COUNT && tools[k].group == tools[i].group; k++) {
			[buttons setObject: c forKey: tools[k].icon];
			/* Delete has no menu shortcut: the list takes the Delete key itself */
			MailSetToolShortcut(c, k - i, tools[k].action, [tools[k].action isEqualToString: @"deleteMessages:"] ? @"\u232B" : nil);
		}
	}
	searchField = [[NSSearchField alloc] initWithFrame: NSMakeRect(0, 0, METRICS_TOOLBAR_SEARCH_WIDTH,
	    METRICS_TEXT_INPUT_FIELD_HEIGHT)];
	[[searchField cell] setPlaceholderString: NSLocalizedString(@"Search", nil)];
	[[searchField cell] setSendsSearchStringImmediately: NO];
	[searchField setTarget: self];
	[searchField setAction: @selector(search:)];
	/* (a new name: the toolbar of one item per tool, with labels, is not brought back from the defaults) */
	NSToolbar *tb = [[[NSToolbar alloc] initWithIdentifier: @"MailViewerTools"] autorelease];
	/* the items are the window's own controls, which a palette of copies could not show, so the set is fixed;
	 * how it is shown is remembered */
	[tb setAllowsUserCustomization: NO];
	[tb setAutosavesConfiguration: YES];
	if ([[NSUserDefaults standardUserDefaults] objectForKey: @"NSToolbar Config MailViewerTools"] == nil) {
		[tb setDisplayMode: NSToolbarDisplayModeIconOnly];
	}
	[tb setDelegate: self];
	[window setToolbar: tb];
	/* the toolbar made the window taller: it stays on the screen */
	if (NSWidth(screen) > 0 && !NSContainsRect(screen, [window frame])) {
		NSRect wf = NSIntersectionRect([window frame], screen);
		[window setFrame: wf display: NO];
	}
	/* the panes fill what the toolbar left of the window */
	NSView *cv = [window contentView];
	NSRect b = [cv bounds];

	outerSplit = [[NSSplitView alloc] initWithFrame: NSMakeRect(0, 0, NSWidth(b), NSHeight(b))];
	[outerSplit setVertical: YES];
	[outerSplit setDelegate: self];
	[outerSplit setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
	CGFloat h = NSHeight([outerSplit bounds]);

	/* pane 1: mailboxes and the status line */
	MailSidebarPane *sp = [[[MailSidebarPane alloc] initWithFrame: NSMakeRect(0, 0, SIDEBAR_W, h)] autorelease];
	sidebarPane = [sp retain];
	sidebarCell = [[MailSidebarCell alloc] initTextCell: @""];
	sidebar = [self makeTable: sidebarCell rowHeight: 26 sidebar: YES];
	NSScrollView *ss = scroller_for(sidebar, NSMakeRect(0, STATUS_H, SIDEBAR_W, h - STATUS_H));
	sidebarScroll = [ss retain];
	/* Undo Send: over the status line while a message waits its few seconds */
	undoBar = [[NSView alloc] initWithFrame: NSMakeRect(0, STATUS_H, SIDEBAR_W, 32)];
	[undoBar setAutoresizingMask: NSViewWidthSizable | NSViewMaxYMargin];
	undoLabel = [[NSTextField alloc] initWithFrame: NSMakeRect(10, 7, SIDEBAR_W - 10 - METRICS_BUTTON_MIN_WIDTH - 2 * METRICS_SPACE_8, 18)];
	[undoLabel setEditable: NO];
	[undoLabel setSelectable: NO];
	[undoLabel setBezeled: NO];
	[undoLabel setDrawsBackground: NO];
	[undoLabel setFont: [NSFont systemFontOfSize: 11]];
	[undoLabel setStringValue: NSLocalizedString(@"Sending...", nil)];
	[undoBar addSubview: undoLabel];
	NSButton *ub = MailPushButton(NSLocalizedString(@"Undo", nil), self, @selector(undoSend:));
	[ub setFrameOrigin: NSMakePoint(SIDEBAR_W - NSWidth([ub frame]) - METRICS_SPACE_8, floor((32 - METRICS_BUTTON_HEIGHT) / 2))];
	[ub setAutoresizingMask: NSViewMinXMargin];
	[undoBar addSubview: ub];
	[undoBar setHidden: YES];
	[ss setDrawsBackground: NO];
	[sp addSubview: ss];
	[sp addSubview: bar_button(@"sb-add", NSLocalizedString(@"Add a mailbox or an account", nil), 3, self, @selector(showAddMenu:))];
	[sp addSubview: bar_button(@"sb-action", NSLocalizedString(@"Actions for the selected mailbox", nil), 33, self, @selector(showActionMenu:))];
	statusField = [[NSTextField alloc] initWithFrame: NSMakeRect(66, 4, SIDEBAR_W - 72, STATUS_H - 8)];
	[statusField setEditable: NO];
	[statusField setSelectable: NO];
	[statusField setBezeled: NO];
	[statusField setDrawsBackground: NO];
	[statusField setFont: [NSFont systemFontOfSize: 11]];
	[statusField setTextColor: [NSColor colorWithCalibratedWhite: 0.40 alpha: 1]];
	[statusField setAutoresizingMask: NSViewWidthSizable | NSViewMaxYMargin];
	[sp addSubview: statusField];
	[sp addSubview: undoBar];
	/* the activity strip: one line saying what, a count at its right, the bar under them */
	activityBar = [[NSView alloc] initWithFrame: NSMakeRect(0, STATUS_H, SIDEBAR_W, ACTIVITY_H)];
	[activityBar setAutoresizingMask: NSViewWidthSizable | NSViewMaxYMargin];
	activityCount = [[NSTextField alloc] initWithFrame: NSMakeRect(SIDEBAR_W - 10 - 80, 20, 80, 14)];
	activityLabel = [[NSTextField alloc] initWithFrame: NSMakeRect(10, 20, SIDEBAR_W - 20, 14)];
	NSTextField *tf[2] = { activityLabel, activityCount };
	for (i = 0; i < 2; i++) {
		[tf[i] setEditable: NO];
		[tf[i] setSelectable: NO];
		[tf[i] setBezeled: NO];
		[tf[i] setDrawsBackground: NO];
		[tf[i] setFont: [NSFont systemFontOfSize: 10]];
		[tf[i] setTextColor: [NSColor colorWithCalibratedWhite: 0.30 alpha: 1]];
		[[tf[i] cell] setLineBreakMode: NSLineBreakByTruncatingTail];
		[activityBar addSubview: tf[i]];
	}
	[activityLabel setAutoresizingMask: NSViewWidthSizable];
	[activityCount setAlignment: NSRightTextAlignment];
	[activityCount setAutoresizingMask: NSViewMinXMargin];
	activityProgress = [[NSProgressIndicator alloc] initWithFrame: NSMakeRect(10, 6, SIDEBAR_W - 20, 12)];
	[activityProgress setStyle: NSProgressIndicatorBarStyle];
	[activityProgress setControlSize: NSSmallControlSize];
	[activityProgress setMinValue: 0];
	[activityProgress setMaxValue: 1];
	[activityProgress setAutoresizingMask: NSViewWidthSizable];
	[activityBar addSubview: activityProgress];
	[activityBar setHidden: YES];
	[sp addSubview: activityBar];

	/* pane 2: messages */
	messageCell = [[MailMessageCell alloc] initTextCell: @""];
	columnCell = [[MailColumnCell alloc] initTextCell: @""];
	list = [self makeTable: messageCell rowHeight: 62 sidebar: NO];
	[list setTarget: self];
	[list setDoubleAction: @selector(listDoubleClicked:)];
	[list setAutosaveName: @"MailMessageList"];
	listHeader = [[NSTableHeaderView alloc] initWithFrame: NSMakeRect(0, 0, LIST_W, 18)];
	childRows = [[NSMutableSet alloc] init];
	stickyRows = [[NSMutableSet alloc] init];
	listScroll = [scroller_for(list, NSMakeRect(0, 0, LIST_W, h)) retain];
	scopeBar = [[MailScopeBar alloc] initWithFrame: NSMakeRect(0, 0, LIST_W, SCOPE_H)];
	scopeWhere = [scope_control([NSArray arrayWithObjects: NSLocalizedString(@"All Mailboxes", nil), NSLocalizedString(@"Inbox", nil), nil], self, @selector(changeScope:)) retain];
	scopeField = [scope_control([NSArray arrayWithObjects: NSLocalizedString(@"Entire Message", nil), NSLocalizedString(@"From", nil), NSLocalizedString(@"To", nil), NSLocalizedString(@"Subject", nil), nil], self,
	    @selector(changeScope:)) retain];
	[scopeBar addSubview: scopeWhere];
	[scopeBar addSubview: scopeField];
	listPane = [[MailListPane alloc] initWithFrame: NSMakeRect(0, 0, LIST_W, h) bar: scopeBar content: listScroll];

	/* pane 3: the message */
	messageView = [[MailMessageView alloc] initWithFrame: NSMakeRect(0, 0, NSWidth(b) - SIDEBAR_W - LIST_W - 2, h)];

	innerSplit = [[NSSplitView alloc] initWithFrame: NSMakeRect(0, 0, NSWidth(b) - SIDEBAR_W, h)];
	[innerSplit setVertical: NO];
	[innerSplit setDelegate: self];
	[innerSplit setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];

	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	ASSIGN(sortKey, [d stringForKey: @"MailSortKey"] ? [d stringForKey: @"MailSortKey"] : MailSortDate);
	sortAscending = [d boolForKey: @"MailSortAscending"];
	mailboxesHidden = [d boolForKey: @"MailHideMailboxes"];
	[self arrangePanes: ![[d stringForKey: @"MailLayout"] isEqualToString: @"widescreen"]];
	[cv addSubview: outerSplit];

	NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
	[nc addObserver: self selector: @selector(mailboxesChanged:) name: MailMailboxesChanged object: nil];
	[nc addObserver: self selector: @selector(messagesChanged:) name: MailMessagesChanged object: nil];
	[nc addObserver: self selector: @selector(statusChanged:) name: MailStatusChanged object: nil];
	[nc addObserver: self selector: @selector(outboxChanged:) name: MailOutboxChanged object: nil];
	[nc addObserver: self selector: @selector(laterChanged:) name: MailLaterChanged object: nil];

	[self reloadSidebar];
	[self updateButtons];
	[window makeKeyAndOrderFront: nil];
	[window makeFirstResponder: list];
	return self;
}

- (void) dealloc
{
	[NSObject cancelPreviousPerformRequestsWithTarget: self];
	[[NSNotificationCenter defaultCenter] removeObserver: self];
	[window release]; [sessions release]; [sidebarItems release]; [sidebar release]; [list release];
	[sidebarCell release]; [messageCell release]; [messageView release]; [statusField release]; [buttons release];
	[current release]; [messages release]; [parsed release]; [textEncoding release];
	[searchField release]; [searchText release]; [serverHits release]; [expanded release]; [childRows release];
	[stickyRows release];
	[undo release]; [undoBar release]; [undoLabel release]; [sidebarScroll release];
	[activityBar release]; [activityLabel release]; [activityCount release]; [activityProgress release]; [busySince release];
	[NSObject cancelPreviousPerformRequestsWithTarget: self selector: @selector(statusChanged:) object: nil];
	[outerSplit release]; [innerSplit release]; [sidebarPane release]; [listScroll release]; [columnCell release];
	[listPane release]; [scopeBar release]; [scopeWhere release]; [scopeField release];
	[listHeader release]; [sortKey release];
	[super dealloc];
}

- (NSWindow *) window { return window; }

- (void) setSessions: (NSArray *)s
{
	ASSIGN(sessions, s);
	[self reloadSidebar];
}

/* ---- the panes ---- */

/* the list's columns: one drawn row in widescreen, the classic columns with their header otherwise */
- (void) configureList
{
	NSEnumerator *e = [[[[list tableColumns] copy] autorelease] objectEnumerator];
	NSTableColumn *c;
	while ((c = [e nextObject]) != nil) {
		[list removeTableColumn: c];
	}
	if (!classic) {
		c = [[[NSTableColumn alloc] initWithIdentifier: @"main"] autorelease];
		[c setDataCell: messageCell];
		[c setEditable: NO];
		[c setResizingMask: NSTableColumnAutoresizingMask];
		[list addTableColumn: c];
		[list setHeaderView: nil];
		[list setRowHeight: 62];
		[list setUsesAlternatingRowBackgroundColors: NO];
		[list setBackgroundColor: [NSColor whiteColor]];
		[list sizeLastColumnToFit];
		return;
	}
	/* identifier, title, width, whether it takes the spare width */
	static const struct { NSString *const *ident; NSString *title; CGFloat width; BOOL flexible; } cols[] = {
		{ &MailSortStatus, @"", 20, NO },
		{ &MailSortFlag, @"", 20, NO },
		{ &MailSortPriority, @"!", 20, NO },
		{ &MailSortAttachment, @"", 20, NO },
		{ &MailSortFrom, GSLocalizedStaticString(@"From", @""), 170, NO },
		{ &MailSortTo, GSLocalizedStaticString(@"To", @""), 170, NO },
		{ &MailSortSubject, GSLocalizedStaticString(@"Subject", @""), 300, YES },
		{ &MailSortMailbox, GSLocalizedStaticString(@"Mailbox", @""), 110, NO },
		{ &MailSortDate, GSLocalizedStaticString(@"Date Received", @""), 150, NO },
		{ &MailSortSize, GSLocalizedStaticString(@"Size", @""), 80, NO },
	};
	unsigned i;
	for (i = 0; i < sizeof(cols) / sizeof(cols[0]); i++) {
		if (![MailWindow showsColumn: *cols[i].ident]) {
			continue;
		}
		c = [[[NSTableColumn alloc] initWithIdentifier: *cols[i].ident] autorelease];
		[c setDataCell: columnCell];
		[c setEditable: NO];
		[[c headerCell] setStringValue: NSLocalizedString(cols[i].title, nil)];
		[c setWidth: cols[i].width];
		if (cols[i].width <= 20) {
			/* the marks: as narrow as their glyphs, not to be squeezed; the flag's and the attachment's
			 * columns say which they are with the same glyph, small and gray, in the header */
			NSString *glyph = *cols[i].ident == MailSortFlag ? @"tb-flag-normal"
			    : *cols[i].ident == MailSortAttachment ? @"sb-attachment" : nil;
			if (glyph != nil) {
				MailGlyphHeaderCell *hc = [[[MailGlyphHeaderCell alloc] initTextCell: @""] autorelease];
				[hc setGlyph: MailIcon(glyph)];
				[c setHeaderCell: hc];
			}
			[c setMinWidth: 20];
			[c setMaxWidth: 20];
			[c setResizingMask: NSTableColumnNoResizing];
		} else {
			/* a date and time ("12/10/26 10:28 PM") stays whole when the scroller comes and takes its width */
			[c setMinWidth: *cols[i].ident == MailSortDate ? 132 : 60];
			[c setResizingMask: cols[i].flexible ? (NSTableColumnAutoresizingMask | NSTableColumnUserResizingMask)
			    : NSTableColumnUserResizingMask];
		}
		[list addTableColumn: c];
	}
	/* back from widescreen the header is in no window until the scroll view takes it again, and the table, laying
	 * itself out as the header is set, then asks the header for its columns' places, which raised: in the scroll
	 * view meanwhile, it is in the window */
	if ([listHeader window] == nil) {
		[[list enclosingScrollView] addSubview: listHeader];
	}
	[list setHeaderView: listHeader];
	[list setRowHeight: MailColumnRowHeight()];
	[list setUsesAlternatingRowBackgroundColors: YES];
	[list setAutosaveTableColumns: YES];
	[self updateColumnTitles];
	[self updateSortIndicator];
}

/* View > Columns: the list's columns besides the subject, which is always there; To, Mailbox and Size start hidden */
+ (BOOL) showsColumn: (NSString *)ident
{
	if ([ident isEqualToString: MailSortPriority]) {
		/* came after MailHiddenColumns, whose lists say nothing of it: hidden unless chosen */
		return [[NSUserDefaults standardUserDefaults] boolForKey: @"MailShowPriorityColumn"];
	}
	NSArray *hidden = [[NSUserDefaults standardUserDefaults] arrayForKey: @"MailHiddenColumns"];
	if (hidden == nil) {
		hidden = [NSArray arrayWithObjects: MailSortTo, MailSortMailbox, MailSortSize, nil];
	}
	return [ident isEqualToString: MailSortSubject] || ![hidden containsObject: ident];
}

- (void) toggleColumn: (id)sender
{
	NSString *ident = [sender representedObject];
	NSMutableArray *hidden = [NSMutableArray array];
	if ([ident isEqualToString: MailSortPriority]) {
		[[NSUserDefaults standardUserDefaults] setBool: ![MailWindow showsColumn: ident] forKey: @"MailShowPriorityColumn"];
	}
	NSArray *all = [NSArray arrayWithObjects: MailSortStatus, MailSortFlag, MailSortAttachment, MailSortFrom, MailSortTo,
	    MailSortMailbox, MailSortDate, MailSortSize, nil];
	NSEnumerator *e = [all objectEnumerator];
	NSString *k;
	while ((k = [e nextObject]) != nil) {
		BOOL shown = [MailWindow showsColumn: k];
		if ([k isEqualToString: ident]) {
			shown = !shown;
		}
		if (!shown) {
			[hidden addObject: k];
		}
	}
	[[NSUserDefaults standardUserDefaults] setObject: hidden forKey: @"MailHiddenColumns"];
	/* the list sorted by a column that went keeps that order, as the header no longer shows it, by date */
	if (![MailWindow showsColumn: sortKey] && ![sortKey isEqualToString: MailSortDate]) {
		[self sortByKey: MailSortDate];
	}
	if (classic) {
		[self configureList];
		[list reloadData];
	}
}

/* in Sent and Drafts the From column shows the recipients, and the date is when the mail left (or was last saved) */
- (BOOL) listShowsRecipients
{
	NSString *sp = [current special];
	return [sp isEqualToString: @"sent"] || [sp isEqualToString: @"drafts"] || [current mbid] == MailOutboxID;
}

- (void) updateColumnTitles
{
	NSTableColumn *c = [list tableColumnWithIdentifier: MailSortFrom];
	[[c headerCell] setStringValue: [self listShowsRecipients] ? NSLocalizedString(@"To", nil) : NSLocalizedString(@"From", nil)];
	c = [list tableColumnWithIdentifier: MailSortDate];
	[[c headerCell] setStringValue: [self listShowsRecipients] ? NSLocalizedString(@"Date Sent", nil) : NSLocalizedString(@"Date Received", nil)];
	[listHeader setNeedsDisplay: YES];
}

/* the sort direction in the sorted column's header: a small gray triangle, up for ascending (the gui library has no
 * image of its own for it) */
static NSImage *
sort_indicator(BOOL ascending)
{
	static NSImage *images[2];
	NSImage *i = images[ascending ? 1 : 0];
	if (i == nil) {
		NSBezierPath *p = [NSBezierPath bezierPath];
		i = [[NSImage alloc] initWithSize: NSMakeSize(9, 8)];
		[i lockFocus];
		if (ascending) {
			[p moveToPoint: NSMakePoint(0.5, 1.5)];
			[p lineToPoint: NSMakePoint(8.5, 1.5)];
			[p lineToPoint: NSMakePoint(4.5, 7)];
		} else {
			[p moveToPoint: NSMakePoint(0.5, 7)];
			[p lineToPoint: NSMakePoint(8.5, 7)];
			[p lineToPoint: NSMakePoint(4.5, 1.5)];
		}
		[p closePath];
		[[NSColor colorWithCalibratedWhite: 0.30 alpha: 1] set];
		[p fill];
		[i unlockFocus];
		images[ascending ? 1 : 0] = i;
	}
	return i;
}

- (void) updateSortIndicator
{
	NSEnumerator *e = [[list tableColumns] objectEnumerator];
	NSTableColumn *c;
	while ((c = [e nextObject]) != nil) {
		BOOL on = [[c identifier] isEqual: sortKey];
		/* the narrow mark columns have no room for the arrow beside their glyph: their highlight says it */
		[list setIndicatorImage: on && [c width] > 20 ? sort_indicator(sortAscending) : nil inTableColumn: c];
		if (on) {
			[list setHighlightedTableColumn: c];
		}
	}
	[listHeader setNeedsDisplay: YES];
}

/* puts the list and the message into the window as the layout has them, keeping the sidebar's width */
- (void) arrangePanes: (BOOL)useClassic
{
	CGFloat sideW = [[outerSplit subviews] count] ? NSWidth([sidebarPane frame]) : SIDEBAR_W;
	classic = useClassic;
	[sidebarPane retain];
	[listPane retain];
	[messageView retain];
	[sidebarPane removeFromSuperview];
	[listPane removeFromSuperview];
	[messageView removeFromSuperview];
	[innerSplit removeFromSuperview];
	if (!mailboxesHidden) {
		[outerSplit addSubview: sidebarPane];
	}
	if (classic) {
		[innerSplit addSubview: listPane];
		[innerSplit addSubview: messageView];
		[outerSplit addSubview: innerSplit];
	} else {
		/* beside the message the list has its own width again, not the classic one across the window */
		[listPane setFrameSize: NSMakeSize(LIST_W, NSHeight([outerSplit bounds]))];
		[outerSplit addSubview: listPane];
		[outerSplit addSubview: messageView];
	}
	[sidebarPane release];
	[listPane release];
	[messageView release];
	[sidebarPane setFrameSize: NSMakeSize(sideW, NSHeight([outerSplit bounds]))];
	[self configureList];
	[self layoutSplit: outerSplit keepFirst: NO];
	if (classic) {
		[self layoutSplit: innerSplit keepFirst: YES];
	}
	[outerSplit setNeedsDisplay: YES];
	[list reloadData];
}

- (BOOL) usesClassicLayout { return classic; }
- (BOOL) mailboxesHidden { return mailboxesHidden; }

/* the mailbox list out of the way, for more room for the messages; the keys of Go To still choose a mailbox */
- (void) toggleMailboxes: (id)sender
{
	mailboxesHidden = !mailboxesHidden;
	[[NSUserDefaults standardUserDefaults] setBool: mailboxesHidden forKey: @"MailHideMailboxes"];
	if (mailboxesHidden && [[window firstResponder] isKindOfClass: [NSView class]] &&
	    [(NSView *)[window firstResponder] isDescendantOf: sidebarPane]) {
		[window makeFirstResponder: list];
	}
	[self arrangePanes: classic];
}
- (NSString *) sortKey { return sortKey; }
- (BOOL) sortAscending { return sortAscending; }

- (void) useClassicLayout: (id)sender
{
	[[NSUserDefaults standardUserDefaults] setObject: @"classic" forKey: @"MailLayout"];
	if (!classic) {
		[self arrangePanes: YES];
	}
}

- (void) useWidescreenLayout: (id)sender
{
	[[NSUserDefaults standardUserDefaults] setObject: @"widescreen" forKey: @"MailLayout"];
	if (classic) {
		[self arrangePanes: NO];
	}
}

/* View > Sort By, and a click on a column's header: the same key again turns the order around */
- (void) sortByKey: (NSString *)key
{
	if ([key isEqualToString: sortKey]) {
		sortAscending = !sortAscending;
	} else {
		ASSIGN(sortKey, key);
		/* dates newest first, sizes largest first, the marks marked first, names A to Z */
		sortAscending = ![key isEqualToString: MailSortDate] && ![key isEqualToString: MailSortSize];
	}
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	[d setObject: sortKey forKey: @"MailSortKey"];
	[d setBool: sortAscending forKey: @"MailSortAscending"];
	[self updateSortIndicator];
	[self reloadMessages];
}

- (void) sortBy: (id)sender
{
	[self sortByKey: [sender representedObject]];
}

- (void) sortOrder: (id)sender
{
	if (([sender tag] == 1) != sortAscending) {
		[self sortByKey: sortKey];
	}
}

- (void) tableView: (NSTableView *)t didClickTableColumn: (NSTableColumn *)c
{
	if (t == list) {
		[self sortByKey: [c identifier]];
	}
}

- (NSArray *) sorted: (NSArray *)rows
{
	if ([sortKey isEqualToString: MailSortDate] && !sortAscending) {
		return rows;	/* the index's own order */
	}
	return MailSortedMessages(rows, sortKey, sortAscending);
}

/* the sidebar keeps its width; widescreen's list too, and classic's list its height */
- (void) layoutSplit: (NSSplitView *)sv keepFirst: (BOOL)keep
{
	NSArray *v = [sv subviews];
	NSRect b = [sv bounds];
	CGFloat d = [sv dividerThickness];
	if (sv == innerSplit) {
		if ([v count] != 2) {
			return;
		}
		CGFloat h0 = NSHeight([[v objectAtIndex: 0] frame]);
		if (keep) {
			CGFloat saved = [[NSUserDefaults standardUserDefaults] floatForKey: @"MailListHeight"];
			h0 = saved > 0 ? saved : floor(NSHeight(b) * 0.4);
		}
		h0 = MAX(80, MIN(h0, NSHeight(b) - d - 120));
		CGFloat h1 = MAX(0, NSHeight(b) - h0 - d);
		BOOL flip = [sv isFlipped];
		[[v objectAtIndex: 0] setFrame: NSMakeRect(0, flip ? 0 : h1 + d, NSWidth(b), h0)];
		[[v objectAtIndex: 1] setFrame: NSMakeRect(0, flip ? h0 + d : 0, NSWidth(b), h1)];
		return;
	}
	if (mailboxesHidden) {
		/* the classic panes fill the window; widescreen's list keeps its width */
		if ([v count] == 1) {
			[[v objectAtIndex: 0] setFrame: b];
			return;
		}
		if ([v count] != 2) {
			return;
		}
		CGFloat wl = NSWidth([[v objectAtIndex: 0] frame]);
		if (keep || wl < 1) {
			wl = LIST_W;
		}
		wl = MAX(220, MIN(wl, NSWidth(b) - d - 240));
		[[v objectAtIndex: 0] setFrame: NSMakeRect(0, 0, wl, NSHeight(b))];
		[[v objectAtIndex: 1] setFrame: NSMakeRect(wl + d, 0, MAX(0, NSWidth(b) - wl - d), NSHeight(b))];
		return;
	}
	CGFloat w0 = NSWidth([[v objectAtIndex: 0] frame]);
	if (keep) {
		w0 = SIDEBAR_W;
	}
	w0 = MAX(140, MIN(w0, 320));
	if ([v count] == 2) {
		[[v objectAtIndex: 0] setFrame: NSMakeRect(0, 0, w0, NSHeight(b))];
		[[v objectAtIndex: 1] setFrame: NSMakeRect(w0 + d, 0, MAX(0, NSWidth(b) - w0 - d), NSHeight(b))];
		return;
	}
	if ([v count] != 3) {
		return;
	}
	CGFloat w1 = NSWidth([[v objectAtIndex: 1] frame]);
	if (keep || w1 < 1) {
		w1 = LIST_W;
	}
	w1 = MAX(220, MIN(w1, NSWidth(b) - w0 - 2 * d - 240));
	CGFloat w2 = MAX(0, NSWidth(b) - w0 - w1 - 2 * d);
	[[v objectAtIndex: 0] setFrame: NSMakeRect(0, 0, w0, NSHeight(b))];
	[[v objectAtIndex: 1] setFrame: NSMakeRect(w0 + d, 0, w1, NSHeight(b))];
	[[v objectAtIndex: 2] setFrame: NSMakeRect(w0 + w1 + 2 * d, 0, w2, NSHeight(b))];
}

- (void) splitView: (NSSplitView *)sv resizeSubviewsWithOldSize: (NSSize)old
{
	[self layoutSplit: sv keepFirst: NO];
}

- (void) splitViewDidResizeSubviews: (NSNotification *)n
{
	/* the list's height, as the user dragged it, for the next window */
	if ([n object] == innerSplit && [[innerSplit subviews] count] == 2) {
		[[NSUserDefaults standardUserDefaults] setFloat: NSHeight([[[innerSplit subviews] objectAtIndex: 0] frame])
		    forKey: @"MailListHeight"];
	}
}

- (CGFloat) splitView: (NSSplitView *)sv constrainMinCoordinate: (CGFloat)p ofSubviewAt: (NSInteger)i
{
	if (sv == innerSplit) {
		return 80;
	}
	if (mailboxesHidden) {
		return 220;
	}
	return i == 0 ? 140 : NSMaxX([[[sv subviews] objectAtIndex: 0] frame]) + 220;
}

- (CGFloat) splitView: (NSSplitView *)sv constrainMaxCoordinate: (CGFloat)p ofSubviewAt: (NSInteger)i
{
	if (sv == innerSplit) {
		return NSHeight([sv bounds]) - 120;
	}
	if (mailboxesHidden) {
		return NSWidth([sv bounds]) - 240;
	}
	return i == 0 ? 320 : NSWidth([sv bounds]) - 240;
}

- (MailSession *) sessionForAccount: (NSString *)ident
{
	NSEnumerator *e = [sessions objectEnumerator];
	MailSession *s;
	while ((s = [e nextObject]) != nil)
		if ([[[s account] identifier] isEqualToString: ident])
			return s;
	return nil;
}

/* All Inboxes or Flagged: messages of several mailboxes and accounts */
- (BOOL) showingAllInboxes
{
	return current != nil && [current isVirtual];
}

/* the account of the mailbox shown; in All Inboxes, of the selected message (else the first account) */
- (MailSession *) currentSession
{
	if ([self showingAllInboxes]) {
		MailMessageInfo *m = [[self selectedMessages] count] ? [[self selectedMessages] objectAtIndex: 0] : nil;
		MailSession *s = m ? [self sessionForMessage: m] : nil;
		return s ? s : ([sessions count] ? [sessions objectAtIndex: 0] : nil);
	}
	return current ? [self sessionForAccount: [current account]] : nil;
}

- (MailSession *) sessionForMessage: (MailMessageInfo *)m
{
	MailMailbox *mb = [[MailStore sharedStore] mailboxWithID: [m mbid]];
	return mb ? [self sessionForAccount: [mb account]] : nil;
}

/* runs the action once per account with that account's messages (All Inboxes mixes them) */
- (void) eachSession: (NSArray *)msgs do: (void (^)(MailSession *s, NSArray *mine))action
{
	NSMutableDictionary *by = [NSMutableDictionary dictionary];
	NSEnumerator *e = [msgs objectEnumerator];
	MailMessageInfo *m;
	while ((m = [e nextObject]) != nil) {
		MailSession *s = [self sessionForMessage: m];
		if (s == nil)
			continue;
		NSValue *k = [NSValue valueWithNonretainedObject: s];
		NSMutableArray *a = [by objectForKey: k];
		if (a == nil)
			[by setObject: (a = [NSMutableArray array]) forKey: k];
		[a addObject: m];
	}
	NSEnumerator *ke = [by keyEnumerator];
	NSValue *k;
	while ((k = [ke nextObject]) != nil)
		action([k nonretainedObjectValue], [by objectForKey: k]);
}

- (void) reloadSidebar
{
	NSEnumerator *e = [sessions objectEnumerator];
	MailSession *s;
	[sidebarItems removeAllObjects];
	if ([sessions count] > 1)
		[sidebarItems addObject: [MailMailbox allInboxes]];
	/* the Outbox, while something waits to go: a mailbox of mail, so above the smart mailboxes */
	NSUInteger waiting = [[[MailOutbox shared] items] count];
	if (waiting > 0 || [current mbid] == MailOutboxID)
		[sidebarItems addObject: [MailMailbox outbox: (int)waiting]];
	/* Unread, while there is something unread (or it is shown) */
	if ([sessions count] > 0 && ([[MailStore sharedStore] unreadCount] > 0 || [current mbid] == MailUnreadID))
		[sidebarItems addObject: [MailMailbox unreadSmart]];
	/* Follow Up, while a reminder is due */
	NSUInteger due = [[[MailLater shared] dueFollowUps] count];
	if (due > 0 || [current mbid] == MailFollowUpID)
		[sidebarItems addObject: [MailMailbox followUp: (int)due]];
	/* Flagged, while there is something flagged (or it is the mailbox shown) */
	MailMailbox *fl = [MailMailbox flagged];
	if ([sessions count] > 0 && ([fl unread] > 0 || [current mbid] == MailFlaggedID))
		[sidebarItems addObject: fl];
	/* saved searches */
	NSArray *saved = [[NSUserDefaults standardUserDefaults] arrayForKey: @"MailSavedSearches"];
	NSUInteger si;
	for (si = 0; si < [saved count] && [sessions count] > 0; si++) {
		NSDictionary *d = [saved objectAtIndex: si];
		if ([d isKindOfClass: [NSDictionary class]] && [[d objectForKey: @"Query"] length])
			[sidebarItems addObject: [MailMailbox savedSearch: [d objectForKey: @"Name"] query: [d objectForKey: @"Query"] index: (int)si]];
	}
	while ((s = [e nextObject]) != nil) {
		NSArray *boxes = [[MailStore sharedStore] mailboxesForAccount: [[s account] identifier]];
		[sidebarItems addObject: [[s account] email]];
		[sidebarItems addObjectsFromArray: boxes];
	}
	[sidebar reloadData];
	/* keep (or make) the selection */
	NSInteger sel = -1, first = -1;
	NSUInteger i;
	for (i = 0; i < [sidebarItems count]; i++) {
		id it = [sidebarItems objectAtIndex: i];
		if (![it isKindOfClass: [MailMailbox class]])
			continue;
		if (current && [it mbid] == [current mbid])
			sel = i;
		if (first < 0 && ([[it special] isEqualToString: @"inbox"] || [[it special] isEqualToString: @"allinboxes"]))
			first = i;
	}
	syncingSelection = YES;
	if (sel >= 0) {
		ASSIGN(current, [sidebarItems objectAtIndex: sel]);	/* fresh counts */
		[sidebar selectRowIndexes: [NSIndexSet indexSetWithIndex: sel] byExtendingSelection: NO];
	} else if (first >= 0) {	/* nothing chosen yet, or the mailbox shown is gone (its account removed) */
		DESTROY(current);
		[sidebar selectRowIndexes: [NSIndexSet indexSetWithIndex: first] byExtendingSelection: NO];
		syncingSelection = NO;
		[self selectMailbox: [sidebarItems objectAtIndex: first]];
	}
	syncingSelection = NO;
	[self updateTitle];
}

/* Mailbox > Go To: the mailbox of that kind of the account shown, else of the first account; Inbox with more than
 * one account is All Inboxes */
- (void) goToMailbox: (id)sender
{
	NSString *want = [sender representedObject];
	NSString *account = [current isVirtual] ? nil : [current account];
	NSInteger found = -1;
	NSUInteger i;
	if ([want isEqualToString: @"inbox"] && [sessions count] > 1) {
		want = @"allinboxes";
	}
	for (i = 0; i < [sidebarItems count]; i++) {
		id it = [sidebarItems objectAtIndex: i];
		if (![it isKindOfClass: [MailMailbox class]] || ![[it special] isEqualToString: want]) {
			continue;
		}
		if (found < 0 || (account != nil && [[it account] isEqualToString: account])) {
			found = (NSInteger)i;
		}
	}
	if (found >= 0) {
		[sidebar selectRowIndexes: [NSIndexSet indexSetWithIndex: (NSUInteger)found] byExtendingSelection: NO];
		[sidebar scrollRowToVisible: found];
	}
}

- (void) updateTitle
{
	if (current == nil) {
		[window setTitle: NSLocalizedString(@"Mail", nil)];
		return;
	}
	if (searchText != nil) {
		NSString *where = searchEverywhere && [current mbid] > MailSavedSearchBase ? NSLocalizedString(@"All Mailboxes", nil) : [current displayName];
		[window setTitle: [NSString stringWithFormat: NSLocalizedString(@"%@ - %lu found for “%@”", nil), where,
		    (unsigned long)[messages count], searchText]];
		return;
	}
	int unread = [[MailStore sharedStore] unreadInMailbox: [current mbid]];
	[window setTitle: unread > 0 ? [NSString stringWithFormat: NSLocalizedString(@"%@ (%d unread)", nil), [current displayName], unread]
	                             : [NSString stringWithFormat: @"%@ (%@)", [current displayName], MailCountOf([messages count], @"message")]];
}

- (NSArray *) selectedMessages
{
	NSMutableArray *r = [NSMutableArray array];
	NSIndexSet *rows = [list selectedRowIndexes];
	NSUInteger i;
	for (i = [rows firstIndex]; i != NSNotFound; i = [rows indexGreaterThanIndex: i])
		if (i < [messages count])
			[r addObject: [messages objectAtIndex: i]];
	return r;
}

- (MailMessageInfo *) selectedMessage
{
	NSArray *s = [self selectedMessages];
	return [s count] == 1 ? [s objectAtIndex: 0] : nil;
}

+ (BOOL) organizesByConversation
{
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	return [d objectForKey: @"MailConversations"] == nil || [d boolForKey: @"MailConversations"];
}

- (BOOL) showsConversations
{
	return searchText == nil && [MailWindow organizesByConversation] && [current mbid] != MailUnreadID &&
	    [current mbid] != MailFollowUpID &&
	    [current mbid] > MailSavedSearchBase;
}

/* the rows: search results; or the newest message of each conversation, with the opened one's other messages under
 * it; or every message */
- (NSArray *) rowsForCurrent
{
	MailStore *store = [MailStore sharedStore];
	[childRows removeAllObjects];
	if (current == nil)
		return [NSArray array];
	if ([current mbid] == MailOutboxID)
		return [self outboxRows];
	if ([current mbid] == MailFollowUpID)
		return [self sorted: [store messagesWithMessageIDs: [[MailLater shared] dueFollowUps]]];
	if ([current mbid] <= MailSavedSearchBase) {	/* a saved search, narrowed by the search field */
		NSString *q = searchText ? [NSString stringWithFormat: @"%@ %@", [current name], [self effectiveSearch]] : [current name];
		return [self sorted: [store searchMailbox: MailEverywhereID text: q alsoUids: nil limit: LIST_LIMIT]];
	}
	if ([current mbid] == MailUnreadID && searchText == nil) {
		/* what was read here stays until the mailbox is left */
		NSMutableArray *r = [NSMutableArray arrayWithArray: [store messagesInMailbox: MailUnreadID limit: LIST_LIMIT]];
		NSMutableSet *have = [NSMutableSet set];
		NSEnumerator *ue = [r objectEnumerator];
		MailMessageInfo *um;
		while ((um = [ue nextObject]) != nil)
			[have addObject: [NSNumber numberWithLongLong: [um rowid]]];
		ue = [[stickyRows allObjects] objectEnumerator];
		NSNumber *rid;
		while ((rid = (NSNumber *)[ue nextObject]) != nil)
			if (![have containsObject: rid]) {
				MailMessageInfo *sm = [store messageWithRowID: [rid longLongValue]];
				if (sm != nil && ([sm flags] & MailFlagDeleted) == 0)
					[r addObject: sm];
			}
		[r setArray: MailSortedMessages(r, sortKey, sortAscending)];
		ue = [r objectEnumerator];
		while ((um = [ue nextObject]) != nil)
			[stickyRows addObject: [NSNumber numberWithLongLong: [um rowid]]];
		return r;
	}
	if (searchText != nil) {
		if (searchEverywhere) {
			return [self sorted: [store searchMailbox: MailEverywhereID text: [self effectiveSearch] alsoUids: nil limit: LIST_LIMIT]];
		}
		return [self sorted: [store searchMailbox: [current mbid] text: [self effectiveSearch] alsoUids: serverHits limit: LIST_LIMIT]];
	}
	if (![self showsConversations])
		return [self sorted: [store messagesInMailbox: [current mbid] limit: LIST_LIMIT]];
	NSArray *heads = [self sorted: [store conversationsInMailbox: [current mbid] limit: LIST_LIMIT]];
	if (expanded == nil)
		return heads;
	NSMutableArray *rows = [NSMutableArray arrayWithCapacity: [heads count] + 8];
	NSEnumerator *e = [heads objectEnumerator];
	MailMessageInfo *h;
	while ((h = [e nextObject]) != nil) {
		[rows addObject: h];
		if ([h threadCount] > 1 && [[h thread] isEqualToString: expanded]) {
			NSEnumerator *ce = [[store messagesInConversation: expanded mailbox: [current mbid]] objectEnumerator];
			MailMessageInfo *c;
			while ((c = [ce nextObject]) != nil) {
				if ([c rowid] == [h rowid])
					continue;
				[rows addObject: c];
				[childRows addObject: [NSNumber numberWithLongLong: [c rowid]]];
			}
		}
	}
	return rows;
}

/* reloads the list from the index, keeping the selection by row id */
- (void) reloadMessages
{
	NSTimeInterval started = [NSDate timeIntervalSinceReferenceDate];
	NSMutableSet *keep = [NSMutableSet set];
	NSEnumerator *e = [[self selectedMessages] objectEnumerator];
	MailMessageInfo *m;
	while ((m = [e nextObject]) != nil)
		[keep addObject: [NSNumber numberWithLongLong: [m rowid]]];
	ASSIGN(messages, [self rowsForCurrent]);
	/* reloading a shorter list drops the selection for a moment: that is no choice of the user's, and must not
	 * clear the message shown when it is still in the list */
	syncingSelection = YES;
	[list reloadData];
	NSMutableIndexSet *rows = [NSMutableIndexSet indexSet];
	NSUInteger i;
	for (i = 0; i < [messages count]; i++)
		if ([keep containsObject: [NSNumber numberWithLongLong: [[messages objectAtIndex: i] rowid]]])
			[rows addIndex: i];
	[list selectRowIndexes: rows byExtendingSelection: NO];
	syncingSelection = NO;
	/* the shown message vanished (moved, deleted on another device) */
	if ([messageView message] != nil && [rows count] == 0)
		[self showSelection];
	[self updateTitle];
	[self updateButtons];
	if (MailDebug())
		NSLog(@"mail: the list of %@ read again in %.0f ms (%lu rows)", [current displayName],
		    ([NSDate timeIntervalSinceReferenceDate] - started) * 1000.0, (unsigned long)[messages count]);
}

/* opens the conversation of the selected row, and closes the one open when the selection leaves it */
- (BOOL) updateExpansion
{
	NSArray *sel = [self selectedMessages];
	NSString *want = expanded;
	if (![self showsConversations])
		return NO;
	if ([sel count] == 1) {
		MailMessageInfo *m = [sel objectAtIndex: 0];
		BOOL isChild = [childRows containsObject: [NSNumber numberWithLongLong: [m rowid]]];
		if (!isChild)
			want = [m threadCount] > 1 ? [m thread] : nil;
	} else if ([sel count] == 0)
		want = nil;
	if (want == expanded || [want isEqualToString: expanded])
		return NO;
	ASSIGN(expanded, want);
	[self reloadMessages];
	return YES;
}

/* the messages an action applies to: a closed conversation's row stands for all its messages */
- (NSArray *) actionMessages
{
	NSMutableArray *r = [NSMutableArray array];
	NSEnumerator *e = [[self selectedMessages] objectEnumerator];
	MailMessageInfo *m;
	while ((m = [e nextObject]) != nil) {
		if ([self showsConversations] && [m threadCount] > 1 && ![[m thread] isEqualToString: expanded])
			[r addObjectsFromArray: [[MailStore sharedStore] messagesInConversation: [m thread] mailbox: [m mbid]]];
		else
			[r addObject: m];
	}
	return r;
}

- (void) selectMailbox: (MailMailbox *)m
{
	if (current != nil && m != nil && [current mbid] == [m mbid])
		return;
	ASSIGN(current, m);
	DESTROY(expanded);
	[stickyRows removeAllObjects];
	if (searchText != nil) {	/* a search is of one mailbox */
		DESTROY(searchText);
		DESTROY(serverHits);
		[searchField setStringValue: @""];
	}
	searchEverywhere = NO;
	[self updateScopeBar];
	loadingOlder = NO;
	[self updateColumnTitles];
	[list deselectAll: nil];
	DESTROY(messages);
	[self reloadMessages];
	[list scrollRowToVisible: 0];
	[self showSelection];
	if ([self showingAllInboxes]) {
		NSEnumerator *e = [sessions objectEnumerator];
		MailSession *ss;
		while ((ss = [e nextObject]) != nil)
			[ss checkInboxAnd: nil];
	} else if (m != nil && [m selectable])
		[[self currentSession] syncMailbox: m];
}

/* ---- notifications ---- */

- (void) mailboxesChanged: (NSNotification *)n
{
	[self reloadSidebar];
}

- (void) messagesChanged: (NSNotification *)n
{
	long long mbid = [[[n userInfo] objectForKey: @"Mailbox"] longLongValue];
	if (current != nil && (mbid == [current mbid] || [current mbid] == MailFlaggedID || [current mbid] == MailUnreadID ||
	    [current mbid] <= MailSavedSearchBase ||
	    ([current mbid] == MailAllInboxesID && [[[[MailStore sharedStore] mailboxWithID: mbid] special] isEqualToString: @"inbox"])))
		[self reloadMessages];
	/* Flagged comes and goes with the flagged messages */
	BOOL listed = NO;
	NSUInteger j;
	for (j = 0; j < [sidebarItems count]; j++)
		if ([[sidebarItems objectAtIndex: j] isKindOfClass: [MailMailbox class]] && [[sidebarItems objectAtIndex: j] mbid] == MailFlaggedID)
			listed = YES;
	BOOL unreadListed = NO;
	for (j = 0; j < [sidebarItems count]; j++)
		if ([[sidebarItems objectAtIndex: j] isKindOfClass: [MailMailbox class]] && [[sidebarItems objectAtIndex: j] mbid] == MailUnreadID)
			unreadListed = YES;
	if (listed != ([[MailStore sharedStore] flaggedCount] > 0 || [current mbid] == MailFlaggedID) ||
	    unreadListed != ([[MailStore sharedStore] unreadCount] > 0 || [current mbid] == MailUnreadID))
		[self reloadSidebar];
	/* the unread counts */
	NSUInteger i;
	for (i = 0; i < [sidebarItems count]; i++) {
		id it = [sidebarItems objectAtIndex: i];
		if ([it isKindOfClass: [MailMailbox class]] && ([it mbid] == mbid || [it isVirtual])) {
			((MailMailbox *)it)->unread = [[MailStore sharedStore] unreadInMailbox: [it mbid]];
			[sidebar setNeedsDisplayInRect: [sidebar rectOfRow: i]];
		}
	}
}

/* the bars over the status line, Undo Send lowest, and the mailboxes over them */
- (void) layoutSidebarBars
{
	CGFloat bottom = STATUS_H;
	if (![undoBar isHidden]) {
		[undoBar setFrameOrigin: NSMakePoint(0, bottom)];
		bottom += UNDO_H;
	}
	if (![activityBar isHidden]) {
		[activityBar setFrameOrigin: NSMakePoint(0, bottom)];
		bottom += ACTIVITY_H;
	}
	NSRect f = [sidebarScroll frame], sb = [[sidebarScroll superview] bounds];
	f.origin.y = bottom;
	f.size.height = NSHeight(sb) - bottom;
	[sidebarScroll setFrame: f];
	[[sidebarScroll superview] setNeedsDisplay: YES];
}

static NSString *count_text(NSUInteger n)
{
	static NSNumberFormatter *f;
	if (f == nil) {
		f = [[NSNumberFormatter alloc] init];
		[f setNumberStyle: NSNumberFormatterDecimalStyle];
	}
	return [f stringFromNumber: [NSNumber numberWithUnsignedInteger: n]];
}

/* The activity strip: a filling bar while messages are counted in, a moving one for other work that takes a
 * while; nothing for work done within ACTIVITY_DELAY. Returns YES when it shows, the status line then says less. */
- (BOOL) updateActivity
{
	NSEnumerator *e = [sessions objectEnumerator];
	MailSession *s, *counted = nil;
	NSString *st = nil;
	BOOL busy = NO;
	while ((s = [e nextObject]) != nil) {
		if ([s isBusy])
			busy = YES;
		if ([s status] && st == nil)
			st = [s status];
		if ([s progressTotal] > 0 && counted == nil)
			counted = s;
	}
	if (!busy) {
		DESTROY(busySince);
		[NSObject cancelPreviousPerformRequestsWithTarget: self selector: @selector(statusChanged:) object: nil];
	} else if (busySince == nil) {
		busySince = [[NSDate alloc] init];
		/* looked at again once the work has gone on long enough to be shown */
		[self performSelector: @selector(statusChanged:) withObject: nil afterDelay: ACTIVITY_DELAY + 0.05];
	}
	BOOL show = counted != nil || (busy && -[busySince timeIntervalSinceNow] >= ACTIVITY_DELAY);
	if (show && counted != nil) {
		NSUInteger done = [counted progressDone], total = [counted progressTotal];
		NSString *n = [NSString stringWithFormat: NSLocalizedString(@"%@ of %@", nil), count_text(MIN(done, total)), count_text(total)];
		[activityLabel setStringValue: [counted progressWhat]];
		[activityCount setStringValue: n];
		[activityProgress stopAnimation: nil];
		[activityProgress setIndeterminate: NO];
		[activityProgress setDoubleValue: (double)done / total];
	} else if (show) {
		[activityLabel setStringValue: st ? st : NSLocalizedString(@"Working...", nil)];
		[activityCount setStringValue: @""];
		[activityProgress setIndeterminate: YES];
		[activityProgress startAnimation: nil];
	} else {
		[activityProgress stopAnimation: nil];
	}
	/* the count as wide as it needs, the label the rest */
	CGFloat bw = NSWidth([activityBar bounds]), cw = 0;
	if ([[activityCount stringValue] length])
		cw = ceil([[activityCount attributedStringValue] size].width) + 6;
	[activityCount setFrame: NSMakeRect(bw - 10 - cw, 20, cw, 14)];
	NSRect lf = [activityLabel frame];
	lf.size.width = bw - 20 - (cw > 0 ? cw + 4 : 0);
	[activityLabel setFrame: lf];
	if ([activityBar isHidden] == show) {
		[activityBar setHidden: !show];
		[self layoutSidebarBars];
	}
	return show;
}

- (void) statusChanged: (NSNotification *)n
{
	NSEnumerator *e = [sessions objectEnumerator];
	MailSession *s;
	NSString *st = nil, *err = nil;
	while ((s = [e nextObject]) != nil) {
		if ([s status] && st == nil)
			st = [s status];
		if ([s lastError] && err == nil)
			err = [s lastError];
	}
	/* what the strip says is not said twice */
	if ([self updateActivity])
		st = nil;
	if (st != nil) {
		[statusField setTextColor: [NSColor colorWithCalibratedWhite: 0.40 alpha: 1]];
		[statusField setStringValue: st];
		[statusField setToolTip: nil];
	} else if (err != nil) {
		[statusField setTextColor: [NSColor colorWithCalibratedRed: 0.75 green: 0.1 blue: 0.1 alpha: 1]];
		[statusField setStringValue: err];
		[statusField setToolTip: err];
	} else {
		[statusField setStringValue: @""];
		[statusField setToolTip: nil];
	}
}

/* ---- table data ---- */

- (NSInteger) numberOfRowsInTableView: (NSTableView *)t
{
	return t == sidebar ? (NSInteger)[sidebarItems count] : (NSInteger)[messages count];
}

- (id) tableView: (NSTableView *)t objectValueForTableColumn: (NSTableColumn *)c row: (NSInteger)r
{
	return nil;	/* the cells draw their items, set in willDisplayCell */
}

- (void) tableView: (NSTableView *)t willDisplayCell: (id)cell forTableColumn: (NSTableColumn *)c row: (NSInteger)r
{
	if (t == sidebar && r < (NSInteger)[sidebarItems count])
		[(MailSidebarCell *)cell setItem: [sidebarItems objectAtIndex: r] selected: [t isRowSelected: r]];
	else if (t == list && r < (NSInteger)[messages count]) {
		MailMessageInfo *m = [messages objectAtIndex: r];
		BOOL child = [childRows containsObject: [NSNumber numberWithLongLong: [m rowid]]];
		int n = [self showsConversations] && !child ? [m threadCount] : 1;
		if (classic) {
			[(MailColumnCell *)cell setMessage: m column: [c identifier] selected: [t isRowSelected: r] child: child
			    count: n recipients: [self listShowsRecipients]];
		} else {
			[(MailMessageCell *)cell setMessage: m selected: [t isRowSelected: r] child: child count: n];
		}
		/* the end of the list is in view: fetch what came before the first sync's 30 days */
		if (r == (NSInteger)[messages count] - 1 && searchText == nil)
			[self performSelector: @selector(loadOlderIfNeeded) withObject: nil afterDelay: 0];
	}
}

- (NSColor *) tableView: (NSTableView *)t colorOfRow: (NSInteger)r
{
	if (t != list || r < 0 || r >= (NSInteger)[messages count])
		return nil;
	return MailMessageColor([[MailStore sharedStore] colorOfMessage: [messages objectAtIndex: r]]);
}

- (void) loadOlderIfNeeded
{
	MailSession *s = [self currentSession];
	if (loadingOlder || current == nil || [self showingAllInboxes] || searchText != nil || ![s hasOlderMessagesIn: current] || [s isBusy])
		return;
	[self getOlderMessages: nil];
}

- (void) getOlderMessages: (id)sender
{
	MailSession *s = [self currentSession];
	if (loadingOlder || current == nil || [self showingAllInboxes] || ![s hasOlderMessagesIn: current])
		return;
	loadingOlder = YES;
	long long mbid = [current mbid];
	[s loadOlderMessagesIn: current count: 100 completion: ^(int added) {
		if (current != nil && [current mbid] == mbid)
			loadingOlder = NO;
	}];
}

/* ---- search ---- */

- (void) focusSearch: (id)sender
{
	[window makeKeyAndOrderFront: nil];
	[window makeFirstResponder: searchField];
}

/* GNUstep's search field sends its action at every keystroke: the list follows at once (the index is quick), the
 * server is asked once typing pauses */
- (void) search: (id)sender
{
	NSString *q = [[searchField stringValue] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
	searchGeneration++;
	[NSObject cancelPreviousPerformRequestsWithTarget: self selector: @selector(searchServer) object: nil];
	if ([q length] == 0 || current == nil) {
		DESTROY(searchText);
		DESTROY(serverHits);
		[self updateScopeBar];
		[self reloadMessages];
		[self statusChanged: nil];
		return;
	}
	if (![q isEqualToString: searchText])
		DESTROY(serverHits);
	ASSIGN(searchText, q);
	[self updateScopeBar];
	DESTROY(expanded);
	[self reloadMessages];
	[list scrollRowToVisible: 0];
	[self performSelector: @selector(searchServer) withObject: nil afterDelay: 0.8];
}

/* the search as the scope bar narrows it */
- (NSString *) effectiveSearch
{
	return MailScopedSearch(searchText, scope_field([scopeField selectedSegment]));
}

/* shows the scope bar while searching, its first control naming the mailbox searched */
- (void) updateScopeBar
{
	BOOL shows = searchText != nil && current != nil && [current mbid] != MailOutboxID && [current mbid] != MailFollowUpID;
	if (shows) {
		/* a smart mailbox already looks everywhere */
		BOOL saved = [current mbid] <= MailSavedSearchBase;
		[scopeWhere setLabel: [current displayName] forSegment: 1];
		[scopeWhere setWidth: [[current displayName] sizeWithAttributes: [NSDictionary dictionaryWithObject: [scopeWhere font]
		    forKey: NSFontAttributeName]].width + 18 forSegment: 1];
		[scopeWhere sizeToFit];
		[scopeWhere setSelectedSegment: (searchEverywhere || saved) ? 0 : 1];
		[scopeWhere setEnabled: !saved];
		NSSize ws = [scopeWhere frame].size, fs = [scopeField frame].size;
		CGFloat y = floor((SCOPE_H - ws.height) / 2) + 1;
		[scopeWhere setFrameOrigin: NSMakePoint(8, y)];
		[scopeField setFrameOrigin: NSMakePoint(8 + ws.width + 12, floor((SCOPE_H - fs.height) / 2) + 1)];
		[scopeBar setNeedsDisplay: YES];
	}
	[(MailListPane *)listPane setShowsBar: shows];
}

/* the address menu's Search for: every mailbox, whole messages, the address alone */
- (void) searchForAddress: (id)sender
{
	NSString *addr = MailAddressPart([sender representedObject]);
	if ([addr length] == 0) {
		return;
	}
	[window makeKeyAndOrderFront: nil];
	/* in the field, selected, as if typed there: what was being typed in it goes */
	[searchField abortEditing];
	[searchField setStringValue: addr];
	[window makeFirstResponder: searchField];
	[scopeWhere setSelectedSegment: 0];
	[scopeField setSelectedSegment: 0];
	searchEverywhere = YES;
	[self search: searchField];
}

- (void) changeScope: (id)sender
{
	if (sender == scopeWhere) {
		searchEverywhere = [scopeWhere selectedSegment] == 0;
	}
	searchGeneration++;
	DESTROY(serverHits);
	DESTROY(expanded);
	[self reloadMessages];
	[list scrollRowToVisible: 0];
	[NSObject cancelPreviousPerformRequestsWithTarget: self selector: @selector(searchServer) object: nil];
	[self searchServer];
}

/* the server's matches, which also finds mail older than what was synced */
- (void) searchServer
{
	/* All Inboxes and a search of every mailbox: what is here */
	if (searchText == nil || current == nil || [self showingAllInboxes] || searchEverywhere || [current isVirtual])
		return;
	unsigned gen = searchGeneration;
	NSString *q = [self effectiveSearch];
	[statusField setStringValue: NSLocalizedString(@"Searching the server…", nil)];
	[[self currentSession] searchServer: q inMailbox: current completion: ^(NSArray *uids, NSString *err) {
		if (gen != searchGeneration)
			return;
		[self statusChanged: nil];
		if (uids != nil) {
			ASSIGN(serverHits, uids);
			[self reloadMessages];
		} else if (err != nil)
			[statusField setStringValue: err];
	}];
}

/* ---- drafts ---- */

- (void) listDoubleClicked: (id)sender
{
	if ([list clickedRow] >= 0)
		[self openMessage: sender];
}

/* the right click menus of the message list and the mailbox list: what the menus offer for the chosen rows */
static NSMenuItem *
context_item(NSMenu *m, NSString *title, SEL action, id target)
{
	if (title == nil) {
		[m addItem: [NSMenuItem separatorItem]];
		return nil;
	}
	NSMenuItem *i = (NSMenuItem *)[m addItemWithTitle: title action: action keyEquivalent: @""];
	[i setTarget: target];
	return i;
}

/* an action of the right click menu: now when the message is read, else as soon as it is */
- (void) contextAction: (id)sender
{
	SEL a = NSSelectorFromString([sender representedObject]);
	if (a == NULL) {
		return;
	}
	if (parsed != nil) {
		[self performSelector: a withObject: sender];
	} else {
		pendingAction = a;
	}
}

- (void) performPendingAction
{
	SEL a = pendingAction;
	pendingAction = NULL;
	if (a != NULL && parsed != nil) {
		[self performSelector: a withObject: nil];
	}
}

- (NSMenu *) contextMenuForTable: (NSTableView *)t
{
	NSMenu *m = [[[NSMenu alloc] initWithTitle: @""] autorelease];
	if (t == list) {
		/* these need the message read, which the click that chose its row has only started */
		[context_item(m, NSLocalizedString(@"Open Message", nil), @selector(contextAction:), self) setRepresentedObject: @"openMessage:"];
		context_item(m, nil, NULL, nil);
		[context_item(m, NSLocalizedString(@"Reply", nil), @selector(contextAction:), self) setRepresentedObject: @"reply:"];
		[context_item(m, NSLocalizedString(@"Reply All", nil), @selector(contextAction:), self) setRepresentedObject: @"replyAll:"];
		[context_item(m, NSLocalizedString(@"Forward", nil), @selector(contextAction:), self) setRepresentedObject: @"forward:"];
		context_item(m, NSLocalizedString(@"Forward as Attachment", nil), @selector(forwardAsAttachment:), self);
		context_item(m, NSLocalizedString(@"Redirect", nil), @selector(redirect:), self);
		context_item(m, nil, NULL, nil);
		context_item(m, NSLocalizedString(@"Mark as Read", nil), @selector(toggleRead:), self);
		context_item(m, NSLocalizedString(@"Flag", nil), @selector(toggleFlag:), self);
		context_item(m, NSLocalizedString(@"Mark as Junk", nil), @selector(markJunk:), self);
		{
			NSMenu *cm = [[[NSMenu alloc] initWithTitle: NSLocalizedString(@"Color", nil)] autorelease];
			NSArray *names = MailMessageColorNames();
			NSUInteger c;
			[context_item(cm, NSLocalizedString(@"None", nil), @selector(setMessageColor:), self) setTag: 0];
			context_item(cm, nil, NULL, nil);
			for (c = 0; c < [names count]; c++)
				[context_item(cm, [names objectAtIndex: c], @selector(setMessageColor:), self) setTag: (NSInteger)c + 1];
			[m setSubmenu: cm forItem: context_item(m, NSLocalizedString(@"Color", nil), NULL, nil)];
		}
		context_item(m, nil, NULL, nil);
		context_item(m, NSLocalizedString(@"Archive", nil), @selector(archive:), self);
		context_item(m, NSLocalizedString(@"Move to Trash", nil), @selector(deleteMessages:), self);
		context_item(m, NSLocalizedString(@"Move To…", nil), @selector(moveTo:), self);
		context_item(m, NSLocalizedString(@"Copy To…", nil), @selector(labelAs:), self);
		context_item(m, NSLocalizedString(@"Apply Rules", nil), @selector(applyRules:), self);
		context_item(m, nil, NULL, nil);
		context_item(m, NSLocalizedString(@"Remove Attachments", nil), @selector(removeAttachments:), self);
	} else if (t == sidebar) {
		context_item(m, NSLocalizedString(@"Mark All Messages as Read", nil), @selector(markAllRead:), self);
		context_item(m, nil, NULL, nil);
		context_item(m, NSLocalizedString(@"New Mailbox…", nil), @selector(newMailbox:), self);
		context_item(m, NSLocalizedString(@"Rename Mailbox…", nil), @selector(renameMailbox:), self);
		context_item(m, NSLocalizedString(@"Delete Mailbox…", nil), @selector(deleteMailbox:), self);
		context_item(m, nil, NULL, nil);
		context_item(m, NSLocalizedString(@"Export Mailbox…", nil), @selector(exportMailbox:), self);
		context_item(m, NSLocalizedString(@"Erase Deleted Items…", nil), @selector(eraseDeletedItems:), self);
		context_item(m, NSLocalizedString(@"Rebuild", nil), @selector(rebuildMailbox:), self);
	} else {
		return nil;
	}
	return m;
}

/* Space reads on: the message a page further, then the next message; Shift-Space goes back the same way */
- (void) tableSpaceKey: (NSTableView *)t
{
	[self readOn: YES in: t];
}

- (void) tableShiftSpaceKey: (NSTableView *)t
{
	[self readOn: NO in: t];
}

- (void) readOn: (BOOL)forward in: (NSTableView *)t
{
	if (t != list || [[list selectedRowIndexes] count] != 1) {
		return;
	}
	if ([messageView scrollPage: forward]) {
		return;
	}
	NSInteger r = [list selectedRow] + (forward ? 1 : -1);
	if (r >= 0 && r < [list numberOfRows]) {
		[list selectRowIndexes: [NSIndexSet indexSetWithIndex: (NSUInteger)r] byExtendingSelection: NO];
		[list scrollRowToVisible: r];
	}
}

- (void) tableReturnKey: (NSTableView *)t
{
	if (t == list)
		[self openMessage: t];
}

/* a draft opens to be written on, any other message in a window of its own */
- (void) openMessage: (id)sender
{
	MailMessageInfo *m = [self selectedMessage];
	if ([m outboxId] || [m isDraft] || [[current special] isEqualToString: @"drafts"]) {
		[self editDraft: sender];
		return;
	}
	if (m == nil || parsed == nil || [[messageView message] rowid] != [m rowid]) {
		return;	/* still downloading: the next try works */
	}
	[MailMessageWindow openMessage: m parsed: parsed viewer: self near: [window frame]];
}

- (NSArray *) sessions
{
	return sessions;
}

/* whether m's account has the mailbox it would go to (an account without a Junk mailbox cannot mark junk) */
- (BOOL) canMoveMessage: (MailMessageInfo *)m toSpecial: (NSString *)special
{
	MailSession *s = [self sessionForMessage: m];
	return s != nil && [m outboxId] == 0 && [self destination: special of: s] != nil;
}

/* one message from a window of its own to its account's Trash, Junk, Inbox or Archive, undoable as a move from the
 * list; from the Trash, deleting is for good */
- (BOOL) moveMessage: (MailMessageInfo *)m toSpecial: (NSString *)special action: (NSString *)name
{
	MailSession *s = [self sessionForMessage: m];
	MailMailbox *dest = s ? [self destination: special of: s] : nil;
	if (dest == nil) {
		return NO;
	}
	NSArray *one = [NSArray arrayWithObject: m];
	/* the viewer showing it moves on to the next one down, as after a delete in the list */
	NSInteger shown = [[self selectedMessage] rowid] == [m rowid] ? [list selectedRow] : -1;
	if ([m mbid] == [dest mbid]) {
		[s moveMessages: one toSpecial: special];
	} else {
		[self move: one of: s to: dest action: name];
	}
	[self reloadMessages];
	if (shown >= 0 && [list selectedRow] < 0 && [messages count] > 0) {
		shown = MIN(shown, (NSInteger)[messages count] - 1);
		[list selectRowIndexes: [NSIndexSet indexSetWithIndex: shown] byExtendingSelection: NO];
		[list scrollRowToVisible: shown];
	}
	return YES;
}

- (void) printMessage: (id)sender
{
	[self printMessage: [messageView message] shown: [messageView textView] window: window];
}

/* m on paper: its header lines, then the text as shown (styled by the viewer) */
- (void) printMessage: (MailMessageInfo *)m shown: (NSTextView *)shown window: (NSWindow *)owner
{
	if (m == nil || shown == nil) {
		return;
	}
	NSString *from = [[m fromName] length] ? [NSString stringWithFormat: @"%@ <%@>", [m fromName], [m fromAddr]]
	    : ([m fromAddr] ? [m fromAddr] : @"");
	NSArray *rows = [NSArray arrayWithObjects:
	    [NSArray arrayWithObjects: NSLocalizedString(@"From:", nil), from, nil],
	    [NSArray arrayWithObjects: NSLocalizedString(@"Subject:", nil), [m subject] ? [m subject] : @"", nil],
	    [NSArray arrayWithObjects: NSLocalizedString(@"Date:", nil), MailLongDate([m date]), nil],
	    [NSArray arrayWithObjects: NSLocalizedString(@"To:", nil), [m to] ? [m to] : @"", nil],
	    [NSArray arrayWithObjects: NSLocalizedString(@"Cc:", nil), [m cc] ? [m cc] : @"", nil], nil];
	MailPrintMessage(rows, [shown textStorage], owner);
}

/* the selected message to a file: as it came (to open in another mail program) or as plain text */
- (void) saveAttachments: (id)sender
{
	[messageView saveAllAttachments: sender];
}

- (void) saveMessageAs: (id)sender
{
	MailMessageInfo *m = [self selectedMessage];
	[self saveMessage: m text: [[messageView message] rowid] == [m rowid] ? [[[messageView textView] textStorage] string]
	                                                                  : [parsed body]];
}

/* m to a file: as it came (to open in another mail program) or as the text shown */
- (void) saveMessage: (MailMessageInfo *)m text: (NSString *)text
{
	NSData *raw = [self rawMessage: m];
	if (raw == nil) {
		return;
	}
	NSSavePanel *sp = [NSSavePanel savePanel];
	NSPopUpButton *format = [[[NSPopUpButton alloc] initWithFrame: NSMakeRect(70, 8, 200, METRICS_BUTTON_HEIGHT)
	    pullsDown: NO] autorelease];
	[format addItemWithTitle: NSLocalizedString(@"Raw Message Source", nil)];
	[format addItemWithTitle: NSLocalizedString(@"Plain Text", nil)];
	NSTextField *fl = [[[NSTextField alloc] initWithFrame: NSMakeRect(8, 10, 58, 17)] autorelease];
	[fl setStringValue: NSLocalizedString(@"Format:", nil)];
	[fl setAlignment: NSRightTextAlignment];
	[fl setBezeled: NO];
	[fl setDrawsBackground: NO];
	[fl setEditable: NO];
	[fl setSelectable: NO];
	NSView *acc = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 280, 36)] autorelease];
	[acc addSubview: fl];
	[acc addSubview: format];
	[sp setAccessoryView: acc];
	NSString *name = MailFileNameForSubject([m subject]);
	if ([sp runModalForDirectory: nil file: [name stringByAppendingPathExtension: @"eml"]] != NSOKButton) {
		return;
	}
	NSString *dest = [sp filename];
	BOOL ok;
	if ([format indexOfSelectedItem] == 1) {
		if ([[dest pathExtension] isEqualToString: @"eml"]) {
			dest = [[dest stringByDeletingPathExtension] stringByAppendingPathExtension: @"txt"];
		}
		ok = [(text ? text : @"") writeToFile: dest atomically: YES encoding: NSUTF8StringEncoding error: NULL];
	} else {
		ok = [raw writeToFile: dest atomically: YES];
	}
	if (!ok) {
		NSRunAlertPanel(NSLocalizedString(@"Cannot Save the Message", nil), NSLocalizedString(@"The message could not be written to %@.", nil), @"OK", nil, nil, dest);
	}
}

- (void) sendAgain: (id)sender
{
	MailMessageInfo *m = [self selectedMessage];
	if (m == nil || parsed == nil || [[messageView message] rowid] != [m rowid]) {
		return;	/* still downloading: the next try works */
	}
	[MailCompose sendAgain: m parsed: parsed session: [self sessionForMessage: m] sessions: sessions];
}

- (void) editDraft: (id)sender
{
	MailMessageInfo *m = [self selectedMessage];
	if ([m outboxId]) {	/* back out of the Outbox, into a compose window */
		NSDictionary *back = [[MailOutbox shared] takeBack: [m outboxId]];
		if (back != nil)
			[MailCompose reopenOutgoing: back sessions: sessions];
		return;
	}
	if (m == nil || !([m isDraft] || [[current special] isEqualToString: @"drafts"]))
		return;
	if (parsed == nil || [[messageView message] rowid] != [m rowid])
		return;	/* still downloading: the next try works */
	[MailCompose editDraft: m parsed: parsed session: [self sessionForMessage: m] sessions: sessions];
}

- (BOOL) tableView: (NSTableView *)t shouldSelectRow: (NSInteger)r
{
	if (t != sidebar)
		return YES;
	id it = r < (NSInteger)[sidebarItems count] ? [sidebarItems objectAtIndex: r] : nil;
	return [it isKindOfClass: [MailMailbox class]] && [it selectable];
}

- (void) tableViewSelectionDidChange: (NSNotification *)n
{
	if (syncingSelection)
		return;
	if ([n object] == sidebar) {
		NSInteger r = [sidebar selectedRow];
		if (r >= 0 && r < (NSInteger)[sidebarItems count])
			[self selectMailbox: [sidebarItems objectAtIndex: r]];
	} else if ([n object] == list) {
		[self updateExpansion];
		[self showSelection];
		[self updateButtons];
	}
}

- (void) tableDeleteKey: (NSTableView *)t
{
	if (t == list)
		[self deleteMessages: t];
}

/* ---- showing a message ---- */

- (void) display: (MailMessageInfo *)m path: (NSString *)path generation: (unsigned)gen
{
	/* the encoding chosen holds for the message it was chosen for */
	NSString *charset = [m rowid] == encodingRowid ? [[textEncoding copy] autorelease] : nil;
	[charset retain];
	[m retain];
	[path retain];
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
		NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
		NSData *raw = MailReadMessageFile(path);
		NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
		/* no HTML engine yet: the plain part when there is one (MailPreferPlainText, default YES), else the HTML as text */
		BOOL plain = (![ud objectForKey: @"MailPreferPlainText"] || [ud boolForKey: @"MailPreferPlainText"]);
		MailParsedMessage *p = [[MailParsedMessage parseData: raw preferPlainText: plain charset: charset] retain];
		MailRunOnMain(^{
			if (MailDebug())
				NSLog(@"Mail: parsed uid %u: %lu characters, %s", [m uid], (unsigned long)[[p body] length], gen == showGeneration ? "shown" : "stale");
			if (gen == showGeneration) {
				ASSIGN(parsed, p);
				if (p != nil) {
					[messageView showMessage: m body: [p body] attachments: [p attachments] html: [p htmlSource]
					    inlineParts: [p inlineParts]];
					[messageView setParsed: p];
					if ([searchText length] > 0) {
						/* what was searched for in the whole message, found in the text (none when the scope
						 * bar narrows the search to the sender, recipients or subject) */
						[messageView highlightWords: [MailParseSearch([self effectiveSearch]) objectForKey: @"Words"]];
					}
					if ([p priority] != [m priority]) {
						/* fetched before the index kept priorities: its row learns it now */
						[[MailStore sharedStore] setPriority: [p priority] forMessage: m];
						[list setNeedsDisplay: YES];
					}
					[[self sessionForMessage: m] labelsOf: m completion: ^(NSArray *labels) {
						if (gen == showGeneration && labels)
							[messageView setLabels: labels];
					}];
				}
				else
					[messageView showMessage: m body: NSLocalizedString(@"This message could not be read.", nil) attachments: nil];
				[self updateButtons];
				[self performPendingAction];
			}
			[p release];
			[m release];
			[path release];
			[charset release];
		});
		[pool release];
	});
}

- (void) showSelection
{
	NSArray *sel = [self selectedMessages];
	showGeneration++;
	DESTROY(parsed);
	pendingAction = NULL;	/* it was for the message chosen before */
	if ([sel count] != 1) {
		[messageView showNothing: [sel count] > 1 ? [NSString stringWithFormat: NSLocalizedString(@"%lu messages selected", nil), (unsigned long)[sel count]]
		                                          : NSLocalizedString(@"No Message Selected", nil)];
		return;
	}
	MailMessageInfo *m = [sel objectAtIndex: 0];
	if ([m outboxId]) {	/* waiting in the Outbox: its own file */
		MailParsedMessage *op = [MailParsedMessage parseData: [[MailOutbox shared] messageFor: [m outboxId]] preferPlainText: NO];
		ASSIGN(parsed, op);
		[messageView showMessage: m body: [op body] attachments: [op attachments] html: [op htmlSource] inlineParts: [op inlineParts]];
		[self updateButtons];
		return;
	}
	/* a closed conversation's row: all of it, one after the other */
	if ([self showsConversations] && [m threadCount] > 1 && ![childRows containsObject: [NSNumber numberWithLongLong: [m rowid]]]) {
		[self showConversationOf: m generation: showGeneration];
		return;
	}
	MailSession *s = [self sessionForMessage: m];
	if (MailDebug())
		NSLog(@"Mail: show message uid %u (%@)", [m uid], [m file] ? @"downloaded" : @"to download");
	unsigned gen = showGeneration;
	NSString *path = [[MailStore sharedStore] pathForMessage: m];
	if (path != nil && [[NSFileManager defaultManager] fileExistsAtPath: path])
		[self display: m path: path generation: gen];
	else {
		[messageView showMessage: m body: NSLocalizedString(@"Downloading…", nil) attachments: nil];
		[s fetchMessage: m completion: ^(NSString *err) {
			if (gen != showGeneration)
				return;
			NSString *p = [[MailStore sharedStore] pathForMessage: m];
			if (err == nil && p != nil)
				[self display: m path: p generation: gen];
			else
				[messageView showMessage: m body: [NSString stringWithFormat: NSLocalizedString(@"The message could not be downloaded.\n\n%@", nil),
				    err ? err : @""] attachments: nil];
		}];
	}
	/* read as soon as it is shown */
	if ([m isUnread])
		[s setFlag: MailFlagSeen on: YES forMessages: [NSArray arrayWithObject: m]];
}

/* ---- actions ---- */

- (BOOL) validateAction: (SEL)a
{
	if ([current mbid] == MailOutboxID) {	/* only what makes sense for messages not sent yet */
		if (a == @selector(deleteMessages:) || a == @selector(sendNow:) || a == @selector(showSource:))
			return [[self selectedMessages] count] > 0;
		if (a == @selector(editDraft:))
			return [self selectedMessage] != nil;
		if (a == @selector(getMail:) || a == @selector(compose:) || a == @selector(newMailbox:))
			return [sessions count] > 0;
		return NO;
	}
	if (a == @selector(sendNow:) || a == @selector(undoSend:))
		return NO;
	if (a == @selector(getMail:) || a == @selector(compose:))
		return [sessions count] > 0;
	if (a == @selector(reply:) || a == @selector(replyAll:) || a == @selector(forward:))
		return [self selectedMessage] != nil && parsed != nil;
	if (a == @selector(archive:))
		return [[self selectedMessages] count] > 0 && ![[current special] isEqualToString: @"archive"] &&
		    ![[current special] isEqualToString: @"all"];
	if (a == @selector(deleteMessages:) || a == @selector(toggleFlag:) || a == @selector(toggleRead:))
		return [[self selectedMessages] count] > 0;
	if (a == @selector(showSource:) || a == @selector(saveMessageAs:))
		return [self selectedMessage] != nil;
	if (a == @selector(forwardAsAttachment:))
		return [[self selectedMessages] count] > 0;
	if (a == @selector(redirect:))
		return [self selectedMessage] != nil && ![[self selectedMessage] outboxId];
	if (a == @selector(openMessage:))
		return [self selectedMessage] != nil && parsed != nil;
	if (a == @selector(printMessage:))
		return [messageView message] != nil;
	if (a == @selector(saveAttachments:))
		return [messageView hasAttachments];
	if (a == @selector(toggleMute:))
		return [[self selectedMessage] thread] != nil;
	if (a == @selector(removeAttachments:))
		return [[self attachmentsToRemove] count] > 0;
	if (a == @selector(setMessageColor:))
		return [[self selectedMessages] count] > 0 && [[self selectedMessage] outboxId] == nil;
	if (a == @selector(labelAs:))
		return [[self selectedMessages] count] > 0 && [self sessionOfSelection] != nil;
	if (a == @selector(snooze:))
		return [[self selectedMessages] count] > 0 && ([self inSnoozed] || ![current isVirtual] || [current mbid] == MailAllInboxesID);
	if (a == @selector(stopReminding:))
		return [current mbid] == MailFollowUpID && [[self selectedMessages] count] > 0;
	if (a == @selector(toggleBlock:))
		return [[self selectedMessage] fromAddr] != nil;
	/* a sent message waiting in the Outbox has no account's rules to go by */
	if (a == @selector(makeRuleFromSender:))
		return [[self selectedMessage] fromAddr] != nil && [[self selectedMessage] outboxId] == nil;
	if (a == @selector(moveTo:) || a == @selector(markJunk:) || a == @selector(applyRules:))
		return [[self selectedMessages] count] > 0;
	if (a == @selector(saveSearch:))
		return searchText != nil;
	if (a == @selector(newSmartMailbox:))
		return YES;
	if (a == @selector(editSmartMailbox:))
		return current != nil && [current mbid] <= MailSavedSearchBase;
	if (a == @selector(eraseDeletedItems:))
		return [self anyAccountHas: @"trash"];
	if (a == @selector(eraseJunkMail:))
		return [self anyAccountHas: @"junk"];
	if (a == @selector(markAllRead:))
		return current != nil && [[MailStore sharedStore] unreadInMailbox: [current mbid]] > 0;
	if (a == @selector(deleteMailbox:))
		return [self currentIsOwnFolder] || [current mbid] <= MailSavedSearchBase;
	if (a == @selector(renameMailbox:))
		return [self currentIsOwnFolder];
	if (a == @selector(importMailboxes:))
		return [sessions count] > 0;
	if (a == @selector(exportMailbox:))
		return current != nil && [messages count] > 0;
	if (a == @selector(rebuildMailbox:))
		return current != nil && ![current isVirtual] && [current mbid] >= 0 && [current selectable] &&
		    [self currentSession] != nil;
	if (a == @selector(newMailbox:))
		return [sessions count] > 0;
	if (a == @selector(getOlderMessages:))
		return current != nil && ![self showingAllInboxes] && !loadingOlder && [[self currentSession] hasOlderMessagesIn: current];
	if (a == @selector(editDraft:))
		return [[self selectedMessage] isDraft] && parsed != nil;
	if (a == @selector(contextAction:))
		return [[self selectedMessages] count] == 1;
	if (a == @selector(sendAgain:))
		return [self selectedMessage] != nil && parsed != nil && [[current special] isEqualToString: @"sent"];
	return YES;
}

- (void) updateButtons
{
	unsigned i;
	for (i = 0; i < TOOL_COUNT; i++) {
		BOOL on = [self validateAction: tool_action(i)];
		NSSegmentedControl *c = [buttons objectForKey: tools[i].icon];
		NSInteger seg = (NSInteger)i - [c tag];
		if ([c isEnabledForSegment: seg] != on) {
			[c setEnabled: on forSegment: seg];
			[c setImage: MailToolImage(tools[i].icon, on) forSegment: seg];
		}
		/* in Junk the button takes mail out of it */
		if ([tools[i].icon isEqualToString: @"junk"]) {
			BOOL inJunk = [[current special] isEqualToString: @"junk"];
			[[c cell] setToolTip: inJunk ? NSLocalizedString(@"Move the selected messages back to the Inbox (Not Junk)", nil)
			                             : NSLocalizedString(tools[i].tip, nil) forSegment: seg];
		}
	}
}

/* a toolbar item: its action (the tag is the index of its tool) */
- (void) toolClicked: (NSSegmentedControl *)sender
{
	NSInteger seg = [sender selectedSegment];
	if (seg < 0) {
		return;
	}
	/* the gui library leaves a momentary segment selected, as if it were a switch */
	[sender setSelected: NO forSegment: seg];
	NSUInteger i = (NSUInteger)([sender tag] + seg);
	if (i < TOOL_COUNT && [sender isEnabledForSegment: seg]) {
		[self performSelector: tool_action((unsigned)i) withObject: sender];
	}
}

/* ---- the toolbar's items ---- */

- (NSToolbarItem *) toolbar: (NSToolbar *)t itemForItemIdentifier: (NSString *)ident willBeInsertedIntoToolbar: (BOOL)flag
{
	unsigned i;
	if ([ident isEqualToString: kSearchItem]) {
		NSString *key = MailMenuShortcut(@"focusSearch:");
		return MailToolbarItem(ident, NSLocalizedString(@"Search", nil), key ? [NSString stringWithFormat: NSLocalizedString(@"Search the mailbox (%@)", nil), key] :
		    NSLocalizedString(@"Search the mailbox", nil), searchField);
	}
	for (i = 0; i < TOOL_COUNT; i++) {
		if (starts_group(i) && [ident isEqualToString: tools[i].icon]) {
			NSMutableArray *labels = [NSMutableArray array];
			unsigned k;
			for (k = i; k < TOOL_COUNT && tools[k].group == tools[i].group; k++) {
				[labels addObject: NSLocalizedString(tools[k].label, nil)];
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
	for (i = 0; i < TOOL_COUNT; i++) {
		if (starts_group(i)) {
			[a addObject: tools[i].icon];
		}
	}
	/* the flexible space is the only item that changes width: the toolbar hands out spare width in one pass */
	[a addObject: NSToolbarFlexibleSpaceItemIdentifier];
	[a addObject: kSearchItem];
	return a;
}

- (NSArray *) toolbarAllowedItemIdentifiers: (NSToolbar *)t
{
	return [self toolbarDefaultItemIdentifiers: t];
}

/* View > Text Encoding: the selected message read again in another character set, for mail that names the
 * wrong one; Automatic (an empty name) goes back to what it says */
- (void) setTextEncoding: (id)sender
{
	MailMessageInfo *m = [self selectedMessage];
	if (m == nil) {
		return;
	}
	NSString *cs = [sender representedObject];
	ASSIGN(textEncoding, [cs length] ? cs : nil);
	encodingRowid = [m rowid];
	[self showSelection];
}

- (BOOL) validateMenuItem: (NSMenuItem *)item
{
	MailMessageInfo *m = [self selectedMessage];
	if ([item action] == @selector(moveAgain:)) {
		MailMailbox *dest = [self moveAgainDestination];
		[item setTitle: dest ? [NSString stringWithFormat: NSLocalizedString(@"Move Again to %@", nil), [dest displayName]] : NSLocalizedString(@"Move Again", nil)];
		return dest != nil && [[self selectedMessages] count] > 0;
	}
	if ([item action] == @selector(setTextEncoding:)) {
		NSString *chosen = m != nil && [m rowid] == encodingRowid && textEncoding ? textEncoding : @"";
		[item setState: [chosen isEqualToString: [item representedObject]] ? NSOnState : NSOffState];
		return m != nil && [m outboxId] == nil && [[self selectedMessages] count] == 1;
	}
	if ([item action] == @selector(labelAs:))
		[item setTitle: [[self sessionOfSelection] isGmail] ? NSLocalizedString(@"Label As…", nil) : NSLocalizedString(@"Copy To…", nil)];
	if ([item action] == @selector(snooze:))
		[item setTitle: [self inSnoozed] ? NSLocalizedString(@"Unsnooze", nil) : NSLocalizedString(@"Snooze…", nil)];
	if ([item action] == @selector(useMailboxFor:)) {
		[item setState: [[current special] isEqualToString: [item representedObject]] ? NSOnState : NSOffState];
		return [self currentCanTakeUse];
	}
	/* what the item will do, worked out as the toggles do: from the first message acted on */
	if ([item action] == @selector(toggleRead:) || [item action] == @selector(toggleFlag:)) {
		NSArray *acted = [self actionMessages];
		MailMessageInfo *first = [acted count] ? [acted objectAtIndex: 0] : nil;
		if ([item action] == @selector(toggleRead:)) {
			[item setTitle: first && ![first isUnread] ? NSLocalizedString(@"Mark as Unread", nil) : NSLocalizedString(@"Mark as Read", nil)];
		} else {
			[item setTitle: first && ([first flags] & MailFlagFlagged) ? NSLocalizedString(@"Unflag", nil) : NSLocalizedString(@"Flag", nil)];
		}
	}
	if ([item action] == @selector(markJunk:))
		[item setTitle: [[current special] isEqualToString: @"junk"] ? NSLocalizedString(@"Not Junk", nil) : NSLocalizedString(@"Mark as Junk", nil)];
	if ([item action] == @selector(setMessageColor:))
		[item setState: m && [[MailStore sharedStore] colorOfMessage: m] == [item tag] ? NSOnState : NSOffState];
	if ([item action] == @selector(toggleMute:))
		[item setTitle: m && [[MailStore sharedStore] isThreadMuted: [m thread]] ? NSLocalizedString(@"Unmute Conversation", nil) : NSLocalizedString(@"Mute Conversation", nil)];
	if ([item action] == @selector(toggleBlock:))
		[item setTitle: m && [[MailStore sharedStore] isAddressBlocked: [m fromAddr]] ? NSLocalizedString(@"Unblock Sender", nil) : NSLocalizedString(@"Block Sender", nil)];
	return [self validateAction: [item action]];
}

- (void) preferenceChanged: (NSString *)key
{
	if ([key isEqualToString: @"MailLayout"]) {
		BOOL want = ![[[NSUserDefaults standardUserDefaults] stringForKey: @"MailLayout"] isEqualToString: @"widescreen"];
		if (want != classic) {
			[self arrangePanes: want];
		}
	} else if ([key isEqualToString: @"MailConversations"]) {
		DESTROY(expanded);
		[self reloadMessages];
	} else if ([key isEqualToString: @"MailPreferPlainText"] || [key isEqualToString: @"MailShowAllHeaders"] ||
	    [key isEqualToString: @"MailMessageFontSize"] || [key isEqualToString: @"MailFixedWidthText"] ||
	    [key isEqualToString: @"MailColorQuotes"] || [key isEqualToString: @"MailSmartAddresses"]) {
		[self showSelection];
	} else if ([key isEqualToString: @"MailUnreadBold"]) {
		[list reloadData];
	} else if ([key isEqualToString: @"MailListFontSize"]) {
		if (classic) {
			[list setRowHeight: MailColumnRowHeight()];
		}
		[list reloadData];
	}
}

- (void) toggleConversations: (id)sender
{
	[[NSUserDefaults standardUserDefaults] setBool: ![MailWindow organizesByConversation] forKey: @"MailConversations"];
	DESTROY(expanded);
	[self reloadMessages];
}

- (void) getMail: (id)sender
{
	NSEnumerator *e = [sessions objectEnumerator];
	MailSession *s;
	while ((s = [e nextObject]) != nil) {
		[s refreshMailboxes];
		[s checkInboxAnd: current];
		[s watchFolders];
	}
}

- (void) compose: (id)sender
{
	if (MailDebug())
		NSLog(@"Mail: compose");
	[self newMessageTo: nil];
}

- (void) newMessageTo: (NSString *)address
{
	if ([sessions count] == 0)
		return;
	NSMutableArray *ordered = [NSMutableArray arrayWithArray: sessions];
	MailSession *s = [self currentSession];
	if (s != nil) {	/* From: the account being looked at */
		[ordered removeObject: s];
		[ordered insertObject: s atIndex: 0];
	}
	[MailCompose newMessageWithSessions: ordered to: address];
}

- (void) reply: (id)sender
{
	MailMessageInfo *m = [self selectedMessage];
	if (m != nil && parsed != nil)
		[MailCompose replyTo: m parsed: parsed session: [self sessionForMessage: m] sessions: sessions replyAll: NO
		    quoting: [messageView selectedText]];
}

- (void) replyAll: (id)sender
{
	MailMessageInfo *m = [self selectedMessage];
	if (m != nil && parsed != nil)
		[MailCompose replyTo: m parsed: parsed session: [self sessionForMessage: m] sessions: sessions replyAll: YES
		    quoting: [messageView selectedText]];
}

- (void) forward: (id)sender
{
	MailMessageInfo *m = [self selectedMessage];
	if (m != nil && parsed != nil)
		[MailCompose forward: m parsed: parsed session: [self sessionForMessage: m] sessions: sessions];
}

- (NSData *) rawMessage: (MailMessageInfo *)m
{
	if (m == nil) {
		return nil;
	}
	if ([m outboxId]) {
		return [[MailOutbox shared] messageFor: [m outboxId]];
	}
	NSString *path = [[MailStore sharedStore] pathForMessage: m];
	return path ? MailReadMessageFile(path) : nil;
}

- (void) forwardAsAttachment: (id)sender
{
	[self forwardMessagesAsAttachment: [self selectedMessages]];
}

/* each of msgs whose file is here, attached to one new message */
- (void) forwardMessagesAsAttachment: (NSArray *)msgs
{
	NSMutableArray *have = [NSMutableArray array], *raws = [NSMutableArray array];
	NSEnumerator *e = [msgs objectEnumerator];
	MailMessageInfo *m;
	while ((m = [e nextObject]) != nil) {
		NSData *raw = [self rawMessage: m];
		if (raw != nil) {
			[have addObject: m];
			[raws addObject: raw];
		}
	}
	if ([have count] == 0) {
		NSBeep();
		return;
	}
	[MailCompose forwardAsAttachments: have raws: raws session: [self sessionForMessage: [have objectAtIndex: 0]] sessions: sessions];
}

- (void) redirect: (id)sender
{
	MailMessageInfo *m = [self selectedMessage];
	[self redirectMessage: m parsed: [[messageView message] rowid] == [m rowid] ? parsed : nil];
}

- (void) redirectMessage: (MailMessageInfo *)m parsed: (MailParsedMessage *)p
{
	NSData *raw = [self rawMessage: m];
	if (raw == nil) {
		NSBeep();
		return;
	}
	if (p == nil) {
		p = [MailParsedMessage parseData: raw preferPlainText: YES];
	}
	[MailCompose redirect: m raw: raw parsed: p session: [self sessionForMessage: m] sessions: sessions];
}

/* after removing rows: select the next message down */
- (void) removeSelectedThen: (void (^)(NSArray *msgs))action
{
	NSArray *sel = [self selectedMessages];
	if ([sel count] == 0)
		return;
	NSInteger next = (NSInteger)[[list selectedRowIndexes] lastIndex] + 1 - (NSInteger)[sel count];
	action([self actionMessages]);
	DESTROY(expanded);
	[self reloadMessages];
	if ([messages count] > 0) {
		next = MAX(0, MIN(next, (NSInteger)[messages count] - 1));
		[list selectRowIndexes: [NSIndexSet indexSetWithIndex: next] byExtendingSelection: NO];
		[list scrollRowToVisible: next];
	}
	[self showSelection];
}

/* ---- a conversation in the message pane ---- */

/* downloads what is missing (one after the other), parses them all off the main thread, shows them, marks them read */
- (void) showConversationOf: (MailMessageInfo *)head generation: (unsigned)gen
{
	NSArray *newestFirst = [[MailStore sharedStore] messagesInConversation: [head thread] mailbox: [current mbid]];
	NSArray *msgs = [[newestFirst reverseObjectEnumerator] allObjects];
	NSMutableArray *missing = [NSMutableArray array];
	NSEnumerator *e = [msgs objectEnumerator];
	MailMessageInfo *m;
	while ((m = [e nextObject]) != nil)
		if ([[MailStore sharedStore] pathForMessage: m] == nil)
			[missing addObject: m];
	if ([missing count]) {
		[messageView showMessage: head body: NSLocalizedString(@"Downloading the conversation…", nil) attachments: nil];
		MailMessageInfo *first = [missing objectAtIndex: 0];
		[[self sessionForMessage: first] fetchMessage: first completion: ^(NSString *err) {
			if (gen != showGeneration)
				return;
			if (err != nil) {
				[messageView showMessage: head body: [NSString stringWithFormat: NSLocalizedString(@"The conversation could not be downloaded.\n\n%@", nil), err]
				    attachments: nil];
				return;
			}
			[self showConversationOf: head generation: gen];
		}];
		return;
	}
	[msgs retain];
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
		NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
		NSMutableArray *parsedAll = [NSMutableArray array];
		NSEnumerator *pe = [msgs objectEnumerator];
		MailMessageInfo *pm;
		while ((pm = [pe nextObject]) != nil) {
			NSString *path = [[MailStore sharedStore] pathForMessage: pm];
			MailParsedMessage *p = path ? [MailParsedMessage parseData: MailReadMessageFile(path) preferPlainText: YES] : nil;
			[parsedAll addObject: p ? (id)p : (id)[NSNull null]];
		}
		[parsedAll retain];
		MailRunOnMain(^{
			if (gen == showGeneration) {
				[messageView showConversation: msgs parsed: parsedAll];
				id last = [parsedAll lastObject];
				if ([last isKindOfClass: [MailParsedMessage class]])
					ASSIGN(parsed, last);	/* Reply answers the newest */
				[self updateButtons];
				[self performPendingAction];
				NSMutableArray *unread = [NSMutableArray array];
				NSEnumerator *ue = [msgs objectEnumerator];
				MailMessageInfo *um;
				while ((um = [ue nextObject]) != nil)
					if ([um isUnread])
						[unread addObject: um];
				[self eachSession: unread do: ^(MailSession *s, NSArray *mine) { [s setFlag: MailFlagSeen on: YES forMessages: mine]; }];
			}
			[parsedAll release];
			[msgs release];
		});
		[pool release];
	});
}

/* ---- the Outbox ---- */

/* its items as rows: To, Subject, when (or why not yet) */
- (NSArray *) outboxRows
{
	NSMutableArray *r = [NSMutableArray array];
	NSEnumerator *e = [[[MailOutbox shared] items] reverseObjectEnumerator];
	NSDictionary *d;
	long long n = 0;
	while ((d = [e nextObject]) != nil) {
		MailMessageInfo *m = [[[MailMessageInfo alloc] init] autorelease];
		m->rowid = -(++n);
		m->mbid = MailOutboxID;
		m->flags = MailFlagSeen;
		m->fromName = [[NSString stringWithFormat: NSLocalizedString(@"To: %@", nil), [d objectForKey: @"To"] ? [d objectForKey: @"To"] : @""] retain];
		m->to = [[d objectForKey: @"To"] retain];
		m->subject = [[d objectForKey: @"Subject"] retain];
		m->date = [[d objectForKey: @"SendAt"] retain];
		m->outboxId = [[d objectForKey: @"Id"] retain];
		NSString *state;
		if ([[MailOutbox shared] isSending: [d objectForKey: @"Id"]])
			state = NSLocalizedString(@"Sending now…", nil);
		else if ([d objectForKey: @"Error"])
			state = [NSString stringWithFormat: NSLocalizedString(@"Not sent yet: %@", nil), [d objectForKey: @"Error"]];
		else if ([[d objectForKey: @"SendAt"] timeIntervalSinceNow] > 60)
			state = [NSString stringWithFormat: NSLocalizedString(@"Sends %@", nil), MailLongDate([d objectForKey: @"SendAt"])];
		else
			state = NSLocalizedString(@"Sending...", nil);
		m->snippet = [state retain];
		[r addObject: m];
	}
	return r;
}

- (void) outboxChanged: (NSNotification *)n
{
	NSArray *items = [[MailOutbox shared] items];
	NSDictionary *undoable = nil;
	NSEnumerator *e = [items objectEnumerator];
	NSDictionary *d;
	while ((d = [e nextObject]) != nil)
		if ([d objectForKey: @"Undoable"])
			undoable = d;
	if (undoable)
		[undoLabel setStringValue: [NSString stringWithFormat: NSLocalizedString(@"Sending “%@”…", nil), [undoable objectForKey: @"Subject"]]];
	BOOL show = undoable != nil;
	if ([undoBar isHidden] == show) {
		[undoBar setHidden: !show];
		[self layoutSidebarBars];
	}
	[self reloadSidebar];
	if ([current mbid] == MailOutboxID)
		[self reloadMessages];
}

/* the newest message still in its Undo moment comes back to a compose window */
- (void) undoSend: (id)sender
{
	NSString *ident = nil;
	NSEnumerator *e = [[[MailOutbox shared] items] objectEnumerator];
	NSDictionary *d;
	while ((d = [e nextObject]) != nil)
		if ([d objectForKey: @"Undoable"])
			ident = [d objectForKey: @"Id"];
	NSDictionary *back = ident ? [[MailOutbox shared] takeBack: ident] : nil;
	if (back != nil)
		[MailCompose reopenOutgoing: back sessions: sessions];
	else if (ident != nil)
		NSRunAlertPanel(NSLocalizedString(@"Undo Send", nil), NSLocalizedString(@"Too late: the message is on its way.", nil), @"OK", nil, nil);
}

- (void) sendNow: (id)sender
{
	NSEnumerator *e = [[self selectedMessages] objectEnumerator];
	MailMessageInfo *m;
	while ((m = [e nextObject]) != nil)
		if ([m outboxId])
			[[MailOutbox shared] sendNow: [m outboxId]];
}

/* ---- moves that Edit > Undo takes back ---- */

- (NSUndoManager *) windowWillReturnUndoManager: (NSWindow *)w
{
	if (undo == nil)
		undo = [[NSUndoManager alloc] init];
	return undo;
}

/* moves the account's messages to dest and remembers how to bring them back (by Message-ID, per source mailbox) */
- (void) move: (NSArray *)mine of: (MailSession *)s to: (MailMailbox *)dest action: (NSString *)name
{
	if ([name isEqualToString: NSLocalizedString(@"Move", nil)]) {	/* the undo name the moves pass */
		lastMoveMbid = [dest mbid];
	}
	NSMutableDictionary *bySource = [NSMutableDictionary dictionary];
	NSEnumerator *e = [mine objectEnumerator];
	MailMessageInfo *m;
	while ((m = [e nextObject]) != nil) {
		if ([m messageId] == nil || [m mbid] == [dest mbid])
			continue;
		NSNumber *k = [NSNumber numberWithLongLong: [m mbid]];
		NSMutableArray *a = [bySource objectForKey: k];
		if (a == nil)
			[bySource setObject: (a = [NSMutableArray array]) forKey: k];
		[a addObject: [m messageId]];
	}
	[s moveMessages: mine toMailbox: dest];
	NSUndoManager *um = [self windowWillReturnUndoManager: window];
	NSEnumerator *ke = [bySource keyEnumerator];
	NSNumber *k;
	while ((k = [ke nextObject]) != nil) {
		MailMailbox *src = [[MailStore sharedStore] mailboxWithID: [k longLongValue]];
		if (src == nil)
			continue;
		[[um prepareWithInvocationTarget: self] moveBack: [bySource objectForKey: k] of: s from: dest to: src action: name];
		[um setActionName: name];
	}
}

/* the undo (and, the other way round, the redo) of a move */
- (void) moveBack: (NSArray *)ids of: (MailSession *)s from: (MailMailbox *)from to: (MailMailbox *)to action: (NSString *)name
{
	[s moveBackMessageIDs: ids from: from to: to];
	NSUndoManager *um = [self windowWillReturnUndoManager: window];
	[[um prepareWithInvocationTarget: self] moveBack: ids of: s from: to to: from action: name];
	[um setActionName: name];
}

/* the destination of Archive, Delete or Junk for an account; nil when it has none (Delete in the Trash: for good) */
- (MailMailbox *) destination: (NSString *)special of: (MailSession *)s
{
	MailMailbox *d = [s mailboxWithSpecial: special];
	if (d == nil && [special isEqualToString: @"archive"])
		d = [s mailboxWithSpecial: @"all"];
	return d;
}

- (void) archive: (id)sender
{
	if (![self validateAction: _cmd])
		return;
	__block BOOL missing = NO;
	[self eachSession: [self selectedMessages] do: ^(MailSession *s, NSArray *mine) {
		if ([s mailboxWithSpecial: @"archive"] == nil && [s mailboxWithSpecial: @"all"] == nil)
			missing = YES;
	}];
	if (missing) {
		NSRunAlertPanel(NSLocalizedString(@"No Archive Mailbox", nil), NSLocalizedString(@"The account has no Archive mailbox.", nil), @"OK", nil, nil);
		return;
	}
	[self removeSelectedThen: ^(NSArray *msgs) {
		[self eachSession: msgs do: ^(MailSession *s, NSArray *mine) {
			[self move: mine of: s to: [self destination: @"archive" of: s] action: NSLocalizedString(@"Archive", nil)];
		}];
	}];
}

- (void) deleteMessages: (id)sender
{
	if ([current mbid] == MailOutboxID) {	/* unsent: they never go */
		NSArray *sel = [self selectedMessages];
		if ([sel count] == 0 || NSRunAlertPanel(NSLocalizedString(@"Delete Unsent Messages?", nil), NSLocalizedString(@"They will not be sent.", nil), NSLocalizedString(@"Delete", nil), NSLocalizedString(@"Cancel", nil), nil)
		    != NSAlertDefaultReturn) {
			return;
		}
		NSEnumerator *e = [sel objectEnumerator];
		MailMessageInfo *m;
		while ((m = [e nextObject]) != nil)
			[[MailOutbox shared] takeBack: [m outboxId]];
		return;
	}
	if ([[current special] isEqualToString: @"trash"] &&
	    NSRunAlertPanel(NSLocalizedString(@"Delete Permanently?", nil), NSLocalizedString(@"Messages deleted from the Trash cannot be recovered.", nil),
	        NSLocalizedString(@"Delete", nil), NSLocalizedString(@"Cancel", nil), nil) != NSAlertDefaultReturn)
		return;
	[self removeSelectedThen: ^(NSArray *msgs) {
		[self eachSession: msgs do: ^(MailSession *s, NSArray *mine) {
			MailMailbox *trash = [self destination: @"trash" of: s];
			if (trash == nil || [[current special] isEqualToString: @"trash"])
				[s moveMessages: mine toSpecial: @"trash"];	/* for good: nothing to undo */
			else
				[self move: mine of: s to: trash action: NSLocalizedString(@"Delete", nil)];
		}];
	}];
}

/* ---- moving and folders ---- */

/* the selected messages' account, when they all have the same one */
- (MailSession *) sessionOfSelection
{
	MailSession *one = nil;
	NSEnumerator *e = [[self actionMessages] objectEnumerator];
	MailMessageInfo *m;
	while ((m = [e nextObject]) != nil) {
		MailSession *s = [self sessionForMessage: m];
		if (one != nil && s != one)
			return nil;
		one = s;
	}
	return one;
}

- (void) moveTo: (id)sender
{
	MailSession *s = [self sessionOfSelection];
	if (s == nil) {
		if ([[self selectedMessages] count])
			NSRunAlertPanel(NSLocalizedString(@"Move To", nil), NSLocalizedString(@"The messages are in different accounts: move them from each account's own mailbox.", nil),
			    @"OK", nil, nil);
		return;
	}
	NSMutableArray *boxes = [NSMutableArray array];
	NSEnumerator *e = [[[MailStore sharedStore] mailboxesForAccount: [[s account] identifier]] objectEnumerator];
	MailMailbox *m;
	while ((m = [e nextObject]) != nil)
		if ([m selectable] && [m mbid] != [current mbid])
			[boxes addObject: m];
	unsigned long n = (unsigned long)[[self actionMessages] count];
	MailMailbox *dest = MailChooseMailbox(NSLocalizedString(@"Move To", nil), [NSString stringWithFormat: n == 1 ? NSLocalizedString(@"Move the message to:", nil)
	    : NSLocalizedString(@"Move the %lu messages to:", nil), n], boxes, NSLocalizedString(@"Move", nil));
	if (dest != nil)
		[self removeSelectedThen: ^(NSArray *msgs) { [self move: msgs of: s to: dest action: NSLocalizedString(@"Move", nil)]; }];
}

/* Message > Move Again: the mailbox of the last Move To or drag, for the messages chosen now in the same account */
- (MailMailbox *) moveAgainDestination
{
	MailMailbox *dest = lastMoveMbid ? [[MailStore sharedStore] mailboxWithID: lastMoveMbid] : nil;
	MailSession *s = [self sessionOfSelection];
	if (dest == nil || s == nil || ![[dest account] isEqualToString: [[s account] identifier]] ||
	    [dest mbid] == [current mbid]) {
		return nil;
	}
	return dest;
}

- (void) moveAgain: (id)sender
{
	MailMailbox *dest = [self moveAgainDestination];
	MailSession *s = [self sessionOfSelection];
	if (dest == nil || [[self selectedMessages] count] == 0) {
		return;
	}
	[self removeSelectedThen: ^(NSArray *msgs) { [self move: msgs of: s to: dest action: NSLocalizedString(@"Move", nil)]; }];
}

/* the message as it came, in a window of its own */
- (void) showSource: (id)sender
{
	MailMessageInfo *m = [self selectedMessage];
	NSString *path = m && ![m outboxId] ? [[MailStore sharedStore] pathForMessage: m] : nil;
	NSData *raw = [m outboxId] ? [[MailOutbox shared] messageFor: [m outboxId]] : path ? MailReadMessageFile(path) : nil;
	if (raw == nil) {
		if (m != nil)
			NSRunAlertPanel(NSLocalizedString(@"Raw Source", nil), NSLocalizedString(@"The message is not downloaded yet: show it first.", nil), @"OK", nil, nil);
		return;
	}
	NSString *text = [[[NSString alloc] initWithData: raw encoding: NSUTF8StringEncoding] autorelease];
	if (text == nil)
		text = [[[NSString alloc] initWithData: raw encoding: NSISOLatin1StringEncoding] autorelease];
	NSRect f = NSOffsetRect([window frame], 40, -40);
	f.size = NSMakeSize(720, 560);
	NSWindow *w = [[NSWindow alloc] initWithContentRect: f
	    styleMask: NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask | NSResizableWindowMask
	    backing: NSBackingStoreBuffered defer: NO];
	[w setTitle: [NSString stringWithFormat: NSLocalizedString(@"Source: %@", nil), [[m subject] length] ? [m subject] : NSLocalizedString(@"(no subject)", nil)]];
	[w setReleasedWhenClosed: YES];
	NSScrollView *sv = [[[NSScrollView alloc] initWithFrame: [[w contentView] bounds]] autorelease];
	[sv setHasVerticalScroller: YES];
	[sv setHasHorizontalScroller: YES];
	[sv setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
	NSTextView *tv = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, [sv contentSize].width, [sv contentSize].height)] autorelease];
	[tv setEditable: NO];
	[tv setRichText: NO];
	[tv setFont: [NSFont userFixedPitchFontOfSize: 11]];
	[tv setHorizontallyResizable: YES];
	[tv setVerticallyResizable: YES];
	[tv setMaxSize: NSMakeSize(1e7, 1e7)];
	[[tv textContainer] setContainerSize: NSMakeSize(1e7, 1e7)];
	[[tv textContainer] setWidthTracksTextView: NO];
	[tv setString: text];
	[sv setDocumentView: tv];
	[[w contentView] addSubview: sv];
	[w makeKeyAndOrderFront: nil];
}

/* ---- snooze, follow up ---- */

- (BOOL) inSnoozed
{
	return current != nil && ![current isVirtual] && [current depth] == 0 && [[current displayName] isEqualToString: @"Snoozed"];
}

- (void) snooze: (id)sender
{
	if ([self inSnoozed]) {	/* Unsnooze: back now */
		NSEnumerator *e = [[self actionMessages] objectEnumerator];
		MailMessageInfo *m;
		while ((m = [e nextObject]) != nil)
			if ([m messageId])
				[[MailLater shared] wake: [m messageId]];
		return;
	}
	NSArray *msgs = [self actionMessages];
	if ([msgs count] == 0)
		return;
	NSDate *when = MailChooseSnoozeTime();
	if (when == nil)
		return;
	[self removeSelectedThen: ^(NSArray *sel) {
		[self eachSession: msgs do: ^(MailSession *s, NSArray *mine) { [[MailLater shared] snooze: mine of: s until: when]; }];
	}];
}

- (void) stopReminding: (id)sender
{
	NSEnumerator *e = [[self selectedMessages] objectEnumerator];
	MailMessageInfo *m;
	while ((m = [e nextObject]) != nil)
		if ([m messageId])
			[[MailLater shared] stopReminding: [m messageId]];
}

- (void) laterChanged: (NSNotification *)n
{
	BOOL listed = NO;
	NSUInteger j;
	for (j = 0; j < [sidebarItems count]; j++)
		if ([[sidebarItems objectAtIndex: j] isKindOfClass: [MailMailbox class]] && [[sidebarItems objectAtIndex: j] mbid] == MailFollowUpID)
			listed = YES;
	if (listed != ([[[MailLater shared] dueFollowUps] count] > 0 || [current mbid] == MailFollowUpID))
		[self reloadSidebar];
	if ([current mbid] == MailFollowUpID)
		[self reloadMessages];
}

/* ---- removing attachments ---- */

/* the chosen messages with files whose copy is here, from the index (not the Outbox) */
- (NSArray *) attachmentsToRemove
{
	NSMutableArray *r = [NSMutableArray array];
	NSEnumerator *e = [[self selectedMessages] objectEnumerator];
	MailMessageInfo *m;
	while ((m = [e nextObject]) != nil) {
		if ([m hasAttachment] && [m outboxId] == nil && [m file] != nil) {
			[r addObject: m];
		}
	}
	return r;
}

/* the files of the chosen messages deleted from the server, to save space; a note in each message names them */
- (void) removeAttachments: (id)sender
{
	NSArray *msgs = [self attachmentsToRemove];
	NSMutableDictionary *groups = [NSMutableDictionary dictionary];	/* mailbox -> [messages, raws] */
	NSEnumerator *e = [msgs objectEnumerator];
	MailMessageInfo *m;
	NSUInteger count = 0;
	while ((m = [e nextObject]) != nil) {
		NSData *raw = MailMessageWithoutAttachments([self rawMessage: m], NULL);
		if (raw == nil) {
			continue;
		}
		NSNumber *key = [NSNumber numberWithLongLong: [m mbid]];
		NSArray *g = [groups objectForKey: key];
		if (g == nil) {
			g = [NSArray arrayWithObjects: [NSMutableArray array], [NSMutableArray array], nil];
			[groups setObject: g forKey: key];
		}
		[[g objectAtIndex: 0] addObject: m];
		[[g objectAtIndex: 1] addObject: raw];
		count++;
	}
	if (count == 0) {
		NSRunAlertPanel(NSLocalizedString(@"Remove Attachments", nil), NSLocalizedString(@"The attachments of these messages cannot be taken out: each is the whole message.", nil), @"OK", nil, nil);
		return;
	}
	NSString *what = count == 1 ? @"this message" : [NSString stringWithFormat: NSLocalizedString(@"%lu messages", nil), (unsigned long)count];
	if (NSRunAlertPanel([NSString stringWithFormat: NSLocalizedString(@"Remove the attachments of %@?", nil), what],
	    NSLocalizedString(@"The files are deleted from the server and cannot be brought back. A note in each message names them.", nil),
	    NSLocalizedString(@"Remove", nil), NSLocalizedString(@"Cancel", nil), nil) != NSAlertDefaultReturn) {
		return;
	}
	NSEnumerator *ge = [groups objectEnumerator];
	NSArray *g;
	while ((g = [ge nextObject]) != nil) {
		MailSession *s = [self sessionForMessage: [[g objectAtIndex: 0] lastObject]];
		[s replaceMessages: [g objectAtIndex: 0] withData: [g objectAtIndex: 1] completion: ^(NSString *err) {
			if (err != nil) {
				NSRunAlertPanel(NSLocalizedString(@"Remove Attachments", nil), NSLocalizedString(@"The attachments could not be removed: %@", nil), @"OK", nil, nil, err);
			}
		}];
	}
}

/* ---- colors ---- */

- (void) setMessageColor: (id)sender
{
	NSEnumerator *e = [[self selectedMessages] objectEnumerator];
	MailMessageInfo *m;
	while ((m = [e nextObject]) != nil)
		[[MailStore sharedStore] setColor: (int)[sender tag] forMessage: m];
	[list setNeedsDisplay: YES];
}

/* ---- mute, block ---- */

- (void) toggleMute: (id)sender
{
	MailMessageInfo *m = [self selectedMessage];
	if ([m thread] == nil)
		return;
	[[MailStore sharedStore] setThread: [m thread] muted: ![[MailStore sharedStore] isThreadMuted: [m thread]]];
	[list setNeedsDisplay: YES];
}

- (void) toggleBlock: (id)sender
{
	MailMessageInfo *m = [self selectedMessage];
	NSString *addr = [m fromAddr];
	MailStore *store = [MailStore sharedStore];
	if (addr == nil)
		return;
	if ([store isAddressBlocked: addr]) {
		[store setAddress: addr blocked: NO];
		return;
	}
	NSInteger r = NSRunAlertPanel(NSLocalizedString(@"Block Sender?", nil), NSLocalizedString(@"New mail from %@ will go straight to the Trash.", nil),
	    NSLocalizedString(@"Block and Move Their Mail", nil), NSLocalizedString(@"Cancel", nil), NSLocalizedString(@"Block", nil), addr);
	if (r == NSAlertAlternateReturn)
		return;
	[store setAddress: addr blocked: YES];
	if (r == NSAlertDefaultReturn) {	/* what is here from them, to the Trash too */
		NSString *q = [NSString stringWithFormat: @"from:\"%@\"", addr];
		NSArray *theirs = [store searchMailbox: [current isVirtual] ? MailEverywhereID : [current mbid] text: q alsoUids: nil limit: 5000];
		[self eachSession: theirs do: ^(MailSession *s, NSArray *mine) {
			MailMailbox *trash = [s mailboxWithSpecial: @"trash"];
			NSMutableArray *notInTrash = [NSMutableArray array];
			NSEnumerator *e = [mine objectEnumerator];
			MailMessageInfo *x;
			while ((x = [e nextObject]) != nil)
				if ([x mbid] != [trash mbid])
					[notInTrash addObject: x];
			if (trash != nil && [notInTrash count])
				[self move: notInTrash of: s to: trash action: NSLocalizedString(@"Block Sender", nil)];
		}];
		[self reloadMessages];
		[self showSelection];
	}
}

/* Gmail: Label As (a copy in the label's mailbox adds the label); elsewhere Copy To */
- (void) labelAs: (id)sender
{
	MailSession *s = [self sessionOfSelection];
	if (s == nil)
		return;
	NSMutableArray *boxes = [NSMutableArray array];
	NSEnumerator *e = [[[MailStore sharedStore] mailboxesForAccount: [[s account] identifier]] objectEnumerator];
	MailMailbox *m;
	while ((m = [e nextObject]) != nil)
		if ([m selectable] && [m special] == nil && [m mbid] != [current mbid])
			[boxes addObject: m];
	if ([boxes count] == 0) {
		NSRunAlertPanel([s isGmail] ? NSLocalizedString(@"Label As", nil) : NSLocalizedString(@"Copy To", nil), NSLocalizedString(@"There is no label or folder of your own to use yet.", nil), @"OK", nil, nil);
		return;
	}
	MailMailbox *dest = MailChooseMailbox([s isGmail] ? NSLocalizedString(@"Label As", nil) : NSLocalizedString(@"Copy To", nil),
	    [s isGmail] ? NSLocalizedString(@"Add the label:", nil) : NSLocalizedString(@"Put a copy in:", nil), boxes, [s isGmail] ? NSLocalizedString(@"Label", nil) : NSLocalizedString(@"Copy", nil));
	if (dest != nil)
		[s copyMessages: [self actionMessages] toMailbox: dest];
}

- (void) applyRules: (id)sender
{
	[self eachSession: [self actionMessages] do: ^(MailSession *s, NSArray *mine) { [s applyRulesTo: mine]; }];
}

/* Junk; in the Junk mailbox, "not junk" back to the Inbox */
- (void) markJunk: (id)sender
{
	BOOL inJunk = [[current special] isEqualToString: @"junk"];
	__block BOOL missing = NO;
	[self eachSession: [self actionMessages] do: ^(MailSession *s, NSArray *mine) {
		if ([s mailboxWithSpecial: inJunk ? @"inbox" : @"junk"] == nil)
			missing = YES;
	}];
	if (missing) {
		NSRunAlertPanel(NSLocalizedString(@"No Junk Mailbox", nil), NSLocalizedString(@"The account has no Junk mailbox.", nil), @"OK", nil, nil);
		return;
	}
	[self removeSelectedThen: ^(NSArray *msgs) {
		[self eachSession: msgs do: ^(MailSession *s, NSArray *mine) {
			[self move: mine of: s to: [self destination: inJunk ? @"inbox" : @"junk" of: s]
			    action: inJunk ? NSLocalizedString(@"Not Junk", nil) : NSLocalizedString(@"Mark as Junk", nil)];
		}];
	}];
}

/* ---- erasing Trash and Junk ---- */

- (BOOL) anyAccountHas: (NSString *)special
{
	NSEnumerator *e = [sessions objectEnumerator];
	MailSession *s;
	while ((s = [e nextObject]) != nil) {
		if ([s mailboxWithSpecial: special] != nil) {
			return YES;
		}
	}
	return NO;
}

/* the Trash (or Junk) of every account emptied, on the server too, after asking */
- (void) erase: (NSString *)special title: (NSString *)title text: (NSString *)text
{
	if (NSRunAlertPanel(title, @"%@", NSLocalizedString(@"Erase", nil), NSLocalizedString(@"Cancel", nil), nil, text) != NSAlertDefaultReturn) {
		return;
	}
	NSEnumerator *e = [sessions objectEnumerator];
	MailSession *s;
	while ((s = [e nextObject]) != nil) {
		[s eraseMailboxWithSpecial: special];
	}
	DESTROY(expanded);
	[self reloadMessages];
	[self reloadSidebar];
}

- (void) eraseDeletedItems: (id)sender
{
	[self erase: @"trash" title: NSLocalizedString(@"Erase Deleted Items?", nil)
	    text: NSLocalizedString(@"The messages in the Trash of every account are erased for good. This cannot be undone.", nil)];
}

- (void) eraseJunkMail: (id)sender
{
	[self erase: @"junk" title: NSLocalizedString(@"Erase Junk Mail?", nil)
	    text: NSLocalizedString(@"The messages in the Junk mailbox of every account are erased for good. This cannot be undone.", nil)];
}

- (void) newMailbox: (id)sender
{
	MailSession *s = [self showingAllInboxes] || current == nil ? ([sessions count] ? [sessions objectAtIndex: 0] : nil)
	                                                             : [self currentSession];
	if (s == nil)
		return;
	NSString *name = MailAskString(NSLocalizedString(@"New Mailbox", nil), [NSString stringWithFormat: NSLocalizedString(@"A new mailbox in %@:", nil), [[s account] email]],
	    @"", NSLocalizedString(@"Create", nil));
	if (name != nil)
		[s createMailboxNamed: name];
}

/* the mbox files to import from what was chosen: a file as it is; a folder by its "mbox" file (the form mail
 * programs export a mailbox in), else each file in it */
static NSArray *
mbox_files(NSArray *chosen)
{
	NSFileManager *fm = [NSFileManager defaultManager];
	NSMutableArray *files = [NSMutableArray array];
	NSEnumerator *e = [chosen objectEnumerator];
	NSString *path;
	while ((path = [e nextObject]) != nil) {
		BOOL dir = NO;
		if (![fm fileExistsAtPath: path isDirectory: &dir]) {
			continue;
		}
		if (!dir) {
			[files addObject: path];
			continue;
		}
		NSString *inner = [path stringByAppendingPathComponent: @"mbox"];
		if ([fm fileExistsAtPath: inner isDirectory: &dir] && !dir) {
			[files addObject: inner];
			continue;
		}
		NSEnumerator *ie = [[[fm directoryContentsAtPath: path] sortedArrayUsingSelector: @selector(compare:)] objectEnumerator];
		NSString *name;
		while ((name = [ie nextObject]) != nil) {
			NSString *f = [path stringByAppendingPathComponent: name];
			if (![name hasPrefix: @"."] && [fm fileExistsAtPath: f isDirectory: &dir] && !dir) {
				[files addObject: f];
			}
		}
	}
	return files;
}

/* a mailbox's name from its file: "Work.mbox" and "Work.mbox/mbox" are Work */
static NSString *
mbox_name(NSString *file)
{
	if ([[file lastPathComponent] isEqualToString: @"mbox"]) {
		file = [file stringByDeletingLastPathComponent];
	}
	return [[file lastPathComponent] stringByDeletingPathExtension];
}

/* mbox files (and saved .eml messages) as mailboxes of the shown account, each named after its file */
- (void) importMailboxes: (id)sender
{
	MailSession *s = [self showingAllInboxes] || current == nil || [current isVirtual]
	    ? ([sessions count] ? [sessions objectAtIndex: 0] : nil) : [self currentSession];
	if (s == nil) {
		return;
	}
	NSOpenPanel *op = [NSOpenPanel openPanel];
	[op setTitle: NSLocalizedString(@"Import Mailboxes", nil)];
	[op setCanChooseFiles: YES];
	[op setCanChooseDirectories: YES];
	[op setAllowsMultipleSelection: YES];
	if ([op runModalForTypes: nil] != NSOKButton) {
		return;
	}
	NSArray *files = mbox_files([op filenames]);
	NSMutableArray *names = [NSMutableArray array], *batches = [NSMutableArray array];
	NSEnumerator *e = [files objectEnumerator];
	NSString *f;
	while ((f = [e nextObject]) != nil) {
		NSData *data = [NSData dataWithContentsOfFile: f];
		NSArray *msgs = data ? MailMboxMessages(data) : nil;
		if ([msgs count]) {
			[names addObject: mbox_name(f)];
			[batches addObject: msgs];
		}
	}
	if ([batches count] == 0) {
		NSRunAlertPanel(NSLocalizedString(@"Nothing to Import", nil), NSLocalizedString(@"The chosen files hold no messages. Choose mbox files, or folders of them.", nil), @"OK", nil, nil);
		return;
	}
	/* one summary when every mailbox is in */
	__block NSUInteger left = [batches count], total = 0;
	__block NSString *firstError = nil;
	NSUInteger i;
	for (i = 0; i < [batches count]; i++) {
		[s importMessages: [batches objectAtIndex: i] intoMailboxNamed: [names objectAtIndex: i]
		    completion: ^(NSUInteger imported, NSString *err) {
			total += imported;
			if (err != nil && firstError == nil) {
				firstError = [err retain];
			}
			if (--left > 0) {
				return;
			}
			if (firstError != nil) {
				NSRunAlertPanel(NSLocalizedString(@"Import Stopped", nil), NSLocalizedString(@"Imported %@ before this happened: %@", nil), @"OK", nil, nil,
				    MailCountOf(total, @"message"), firstError);
				[firstError release];
				firstError = nil;
			} else {
				NSRunAlertPanel(NSLocalizedString(@"Import Finished", nil), NSLocalizedString(@"Imported %@ into %@ of %@.", nil), @"OK", nil, nil,
				    MailCountOf(total, @"message"), MailCountOf([batches count], @"mailbox"), [[s account] email]);
			}
		}];
	}
}

/* the shown mailbox as an mbox file, as far as its messages are on this computer: a real mailbox all of them,
 * a smart or combined one what it lists */
- (void) rebuildMailbox: (id)sender
{
	if (current == nil || [current isVirtual] || [current mbid] < 0) {
		return;
	}
	[[self currentSession] rebuildMailbox: current];
}

- (void) exportMailbox: (id)sender
{
	if (current == nil) {
		return;
	}
	NSArray *msgs = [current isVirtual] || [current mbid] < 0 ? messages
	    : [[MailStore sharedStore] messagesInMailbox: [current mbid] limit: 1000000];
	NSMutableArray *raws = [NSMutableArray array], *senders = [NSMutableArray array], *dates = [NSMutableArray array];
	NSEnumerator *e = [[[msgs reverseObjectEnumerator] allObjects] objectEnumerator];	/* oldest first, as mbox files are */
	MailMessageInfo *m;
	while ((m = [e nextObject]) != nil) {
		NSData *raw = [self rawMessage: m];
		if (raw == nil) {
			continue;
		}
		[raws addObject: raw];
		[senders addObject: [m fromAddr] ? [m fromAddr] : @""];
		[dates addObject: [m date] ? [m date] : [NSDate date]];
	}
	if ([raws count] == 0) {
		NSRunAlertPanel(NSLocalizedString(@"Nothing to Export", nil), NSLocalizedString(@"There are no messages in “%@” on this computer.", nil), @"OK", nil, nil,
		    [current displayName]);
		return;
	}
	NSSavePanel *sp = [NSSavePanel savePanel];
	[sp setTitle: NSLocalizedString(@"Export Mailbox", nil)];
	NSString *name = [[current displayName] stringByReplacingOccurrencesOfString: @"/" withString: @"-"];
	if ([sp runModalForDirectory: nil file: [name stringByAppendingPathExtension: @"mbox"]] != NSOKButton) {
		return;
	}
	if (![MailMboxData(raws, senders, dates) writeToFile: [sp filename] atomically: YES]) {
		NSRunAlertPanel(NSLocalizedString(@"Export Failed", nil), NSLocalizedString(@"“%@” could not be written.", nil), @"OK", nil, nil, [sp filename]);
		return;
	}
	MailSession *s = [current isVirtual] ? nil : [self currentSession];
	if (s != nil && [s hasOlderMessagesIn: current]) {
		NSRunAlertPanel(NSLocalizedString(@"Mailbox Exported", nil), NSLocalizedString(@"Exported %@. Older messages on the server were not: use Get Older Messages to bring them here first.", nil), @"OK", nil, nil, MailCountOf([raws count], @"message"));
	}
}

/* the search in the field (with a saved search's own, if one is shown) as a smart mailbox */
- (void) saveSearch: (id)sender
{
	if (searchText == nil)
		return;
	NSString *q = [current mbid] <= MailSavedSearchBase ? [NSString stringWithFormat: @"%@ %@", [current name], [self effectiveSearch]]
	    : [self effectiveSearch];
	NSString *name = MailAskString(NSLocalizedString(@"Save Search", nil), NSLocalizedString(@"Name of the smart mailbox:", nil), searchText, NSLocalizedString(@"Save", nil));
	if (name == nil)
		return;
	NSMutableArray *saved = [NSMutableArray arrayWithArray: [[NSUserDefaults standardUserDefaults] arrayForKey: @"MailSavedSearches"]];
	[saved addObject: [NSDictionary dictionaryWithObjectsAndKeys: name, @"Name", q, @"Query", nil]];
	[[NSUserDefaults standardUserDefaults] setObject: saved forKey: @"MailSavedSearches"];
	[self reloadSidebar];
}

/* a mailbox of an account, not its Inbox: the ones a use can be chosen for */
- (BOOL) currentCanTakeUse
{
	return current != nil && ![current isVirtual] && [current mbid] > 0 && [current account] != nil &&
	    ![[current special] isEqualToString: @"inbox"] && [current selectable];
}

- (void) useMailboxFor: (id)sender
{
	NSString *use = [sender representedObject];
	if (![self currentCanTakeUse] || use == nil || [[current special] isEqualToString: use]) {
		return;
	}
	MailSetMailboxUse([current account], use, [current name]);
	[[self currentSession] refreshMailboxes];
}

- (void) newSmartMailbox: (id)sender
{
	NSString *name = nil, *query = nil;
	if (!MailEditSmartMailbox(NSLocalizedString(@"New Smart Mailbox", nil), &name, &query)) {
		return;
	}
	NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
	NSMutableArray *saved = [NSMutableArray arrayWithArray: [ud arrayForKey: @"MailSavedSearches"]];
	[saved addObject: [NSDictionary dictionaryWithObjectsAndKeys: name, @"Name", query, @"Query", nil]];
	[ud setObject: saved forKey: @"MailSavedSearches"];
	[self reloadSidebar];
	[self showSavedSearch: (NSInteger)[saved count] - 1];
}

- (void) editSmartMailbox: (id)sender
{
	NSInteger i = (NSInteger)(MailSavedSearchBase - [current mbid]);
	NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
	NSMutableArray *saved = [NSMutableArray arrayWithArray: [ud arrayForKey: @"MailSavedSearches"]];
	if ([current mbid] > MailSavedSearchBase || i < 0 || i >= (NSInteger)[saved count]) {
		return;
	}
	NSString *name = [[saved objectAtIndex: i] objectForKey: @"Name"], *query = [[saved objectAtIndex: i] objectForKey: @"Query"];
	if (!MailEditSmartMailbox(NSLocalizedString(@"Edit Smart Mailbox", nil), &name, &query)) {
		return;
	}
	[saved replaceObjectAtIndex: i withObject: [NSDictionary dictionaryWithObjectsAndKeys: name, @"Name", query, @"Query", nil]];
	[ud setObject: saved forKey: @"MailSavedSearches"];
	DESTROY(current);
	[self reloadSidebar];
	[self showSavedSearch: i];
}

/* the sidebar's row of the smart mailbox at this index of MailSavedSearches, selected and shown */
- (void) showSavedSearch: (NSInteger)i
{
	NSUInteger k;
	for (k = 0; k < [sidebarItems count]; k++) {
		id item = [sidebarItems objectAtIndex: k];
		if ([item isKindOfClass: [MailMailbox class]] && [item mbid] == MailSavedSearchBase - i) {
			[sidebar selectRowIndexes: [NSIndexSet indexSetWithIndex: k] byExtendingSelection: NO];
			[self selectMailbox: item];
			return;
		}
	}
}

- (void) deleteSavedSearch
{
	NSInteger i = (NSInteger)(MailSavedSearchBase - [current mbid]);
	NSMutableArray *saved = [NSMutableArray arrayWithArray: [[NSUserDefaults standardUserDefaults] arrayForKey: @"MailSavedSearches"]];
	if (i < 0 || i >= (NSInteger)[saved count])
		return;
	if (NSRunAlertPanel(NSLocalizedString(@"Delete Smart Mailbox?", nil), NSLocalizedString(@"Delete “%@”? The messages stay where they are.", nil), NSLocalizedString(@"Delete", nil), NSLocalizedString(@"Cancel", nil), nil,
	    [current displayName]) != NSAlertDefaultReturn) {
		return;
	}
	[saved removeObjectAtIndex: i];
	[[NSUserDefaults standardUserDefaults] setObject: saved forKey: @"MailSavedSearches"];
	DESTROY(current);
	[self reloadSidebar];
}

- (BOOL) currentIsOwnFolder
{
	return current != nil && ![self showingAllInboxes] && [current special] == nil;
}

- (void) renameMailbox: (id)sender
{
	if (![self currentIsOwnFolder])
		return;
	NSString *name = MailAskString(NSLocalizedString(@"Rename Mailbox", nil), [NSString stringWithFormat: NSLocalizedString(@"Rename “%@” to:", nil), [current displayName]],
	    [current displayName], NSLocalizedString(@"Rename", nil));
	if (name != nil && ![name isEqualToString: [current displayName]])
		[[self currentSession] renameMailbox: current to: name];
}

- (void) deleteMailbox: (id)sender
{
	if ([current mbid] <= MailSavedSearchBase) {
		[self deleteSavedSearch];
		return;
	}
	if (![self currentIsOwnFolder])
		return;
	if (NSRunAlertPanel(NSLocalizedString(@"Delete Mailbox?", nil), NSLocalizedString(@"Delete “%@” and every message in it, on the server too? This cannot be undone.", nil),
	    NSLocalizedString(@"Delete", nil), NSLocalizedString(@"Cancel", nil), nil, [current displayName]) != NSAlertDefaultReturn) {
		return;
	}
	[[self currentSession] deleteMailbox: current];
}

/* ---- drag messages onto a mailbox ---- */

#define MAILAPP_MESSAGES_TYPE @"MailMessageRows"

- (BOOL) tableView: (NSTableView *)t writeRowsWithIndexes: (NSIndexSet *)rows toPasteboard: (NSPasteboard *)pb
{
	if (t != list)
		return NO;
	NSMutableArray *ids = [NSMutableArray array];
	NSUInteger i;
	for (i = [rows firstIndex]; i != NSNotFound; i = [rows indexGreaterThanIndex: i])
		if (i < [messages count])
			[ids addObject: [NSNumber numberWithLongLong: [[messages objectAtIndex: i] rowid]]];
	if ([ids count] == 0)
		return NO;
	/* dragging part of the selection drags all of it (and a closed conversation all its messages) */
	if ([[list selectedRowIndexes] containsIndexes: rows]) {
		[ids removeAllObjects];
		NSEnumerator *e = [[self actionMessages] objectEnumerator];
		MailMessageInfo *m;
		while ((m = [e nextObject]) != nil)
			[ids addObject: [NSNumber numberWithLongLong: [m rowid]]];
	}
	/* and as .eml files, for the desktop, a folder or a message being written */
	NSArray *files = [self dragFilesForRows: ids];
	[pb declareTypes: [files count] ? [NSArray arrayWithObjects: MAILAPP_MESSAGES_TYPE, NSFilenamesPboardType, nil]
	                                : [NSArray arrayWithObject: MAILAPP_MESSAGES_TYPE] owner: nil];
	if ([files count]) {
		[pb setPropertyList: files forType: NSFilenamesPboardType];
	}
	return [pb setPropertyList: ids forType: MAILAPP_MESSAGES_TYPE];
}

/* the downloaded messages of the drag, each copied as it came to "<subject>.eml" in a folder of its own; the files of
 * the drag before go first */
- (NSArray *) dragFilesForRows: (NSArray *)ids
{
	NSFileManager *fm = [NSFileManager defaultManager];
	NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
	    [NSString stringWithFormat: @"Mail-Drag-%d", [[NSProcessInfo processInfo] processIdentifier]]];
	[fm removeItemAtPath: dir error: NULL];
	if (![fm createDirectoryAtPath: dir withIntermediateDirectories: YES attributes: nil error: NULL]) {
		return nil;
	}
	NSMutableArray *paths = [NSMutableArray array];
	NSEnumerator *e = [ids objectEnumerator];
	NSNumber *n;
	while ((n = [e nextObject]) != nil) {
		MailMessageInfo *m = [[MailStore sharedStore] messageWithRowID: [n longLongValue]];
		NSData *raw = [self rawMessage: m];
		if (raw == nil) {
			continue;
		}
		NSString *name = MailFileNameForSubject([m subject]);
		NSString *path = [dir stringByAppendingPathComponent: [name stringByAppendingPathExtension: @"eml"]];
		int k;
		for (k = 2; [fm fileExistsAtPath: path]; k++) {
			path = [dir stringByAppendingPathComponent:
			    [[NSString stringWithFormat: @"%@ %d", name, k] stringByAppendingPathExtension: @"eml"]];
		}
		if ([raw writeToFile: path atomically: NO]) {
			[paths addObject: path];
		}
	}
	return paths;
}

/* the older form of the same, which some versions of gnustep-gui call */
- (BOOL) tableView: (NSTableView *)t writeRows: (NSArray *)rows toPasteboard: (NSPasteboard *)pb
{
	NSMutableIndexSet *set = [NSMutableIndexSet indexSet];
	NSEnumerator *e = [rows objectEnumerator];
	NSNumber *n;
	while ((n = [e nextObject]) != nil)
		[set addIndex: [n unsignedIntegerValue]];
	return [self tableView: t writeRowsWithIndexes: set toPasteboard: pb];
}

- (NSArray *) draggedMessages: (id <NSDraggingInfo>)info
{
	NSArray *ids = [[info draggingPasteboard] propertyListForType: MAILAPP_MESSAGES_TYPE];
	NSMutableArray *r = [NSMutableArray array];
	NSEnumerator *e = [ids objectEnumerator];
	NSNumber *n;
	while ((n = [e nextObject]) != nil) {
		MailMessageInfo *m = [[MailStore sharedStore] messageWithRowID: [n longLongValue]];
		if (m != nil)
			[r addObject: m];
	}
	return r;
}

- (NSDragOperation) tableView: (NSTableView *)t validateDrop: (id <NSDraggingInfo>)info proposedRow: (NSInteger)row
       proposedDropOperation: (NSTableViewDropOperation)op
{
	if (t != sidebar || row < 0 || row >= (NSInteger)[sidebarItems count])
		return NSDragOperationNone;
	id it = [sidebarItems objectAtIndex: row];
	if (![it isKindOfClass: [MailMailbox class]] || ![it selectable] || [it isVirtual])
		return NSDragOperationNone;
	NSArray *msgs = [self draggedMessages: info];
	if ([msgs count] == 0)
		return NSDragOperationNone;
	/* within one account: IMAP moves inside a server */
	NSEnumerator *e = [msgs objectEnumerator];
	MailMessageInfo *m;
	while ((m = [e nextObject]) != nil)
		if (![[[[MailStore sharedStore] mailboxWithID: [m mbid]] account] isEqualToString: [it account]] || [m mbid] == [it mbid])
			return NSDragOperationNone;
	[t setDropRow: row dropOperation: NSTableViewDropOn];
	return NSDragOperationMove;
}

- (BOOL) tableView: (NSTableView *)t acceptDrop: (id <NSDraggingInfo>)info row: (NSInteger)row
     dropOperation: (NSTableViewDropOperation)op
{
	if ([self tableView: t validateDrop: info proposedRow: row proposedDropOperation: op] == NSDragOperationNone)
		return NO;
	MailMailbox *dest = [sidebarItems objectAtIndex: row];
	NSArray *msgs = [self draggedMessages: info];
	MailSession *s = [self sessionForAccount: [dest account]];
	[self move: msgs of: s to: dest action: NSLocalizedString(@"Move", nil)];
	[self reloadMessages];
	[self showSelection];
	return YES;
}

- (void) toggleFlag: (id)sender
{
	NSArray *sel = [self actionMessages];
	if ([sel count] == 0)
		return;
	BOOL on = ([[sel objectAtIndex: 0] flags] & MailFlagFlagged) == 0;
	[self eachSession: sel do: ^(MailSession *s, NSArray *mine) { [s setFlag: MailFlagFlagged on: on forMessages: mine]; }];
	[list setNeedsDisplay: YES];
}

/* ---- the bar under the mailboxes ---- */

static NSMenuItem *
bar_item(NSMenu *m, NSString *title, SEL action, id target)
{
	NSMenuItem *i = (NSMenuItem *)[m addItemWithTitle: title action: action keyEquivalent: @""];
	[i setTarget: target];
	return i;
}

- (void) popUpMenu: (NSMenu *)m under: (NSView *)b
{
	[m update];
	NSEvent *e = [NSApp currentEvent];
	NSPoint at = [b convertPoint: NSMakePoint(0, 0) toView: nil];
	NSEvent *down = [NSEvent mouseEventWithType: NSLeftMouseDown location: at modifierFlags: 0 timestamp: [e timestamp]
	    windowNumber: [window windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1];
	[NSMenu popUpContextMenu: m withEvent: down forView: b];
}

- (void) showAddMenu: (id)sender
{
	NSMenu *m = [[[NSMenu alloc] initWithTitle: NSLocalizedString(@"Add", nil)] autorelease];
	bar_item(m, NSLocalizedString(@"New Mailbox…", nil), @selector(newMailbox:), self);
	bar_item(m, NSLocalizedString(@"New Smart Mailbox…", nil), @selector(newSmartMailbox:), self);
	bar_item(m, NSLocalizedString(@"New Smart Mailbox from Search…", nil), @selector(saveSearch:), self);
	[m addItem: [NSMenuItem separatorItem]];
	bar_item(m, NSLocalizedString(@"Add Account…", nil), @selector(addAccount:), [NSApp delegate]);
	[self popUpMenu: m under: sender];
}

- (void) showActionMenu: (id)sender
{
	NSMenu *m = [[[NSMenu alloc] initWithTitle: NSLocalizedString(@"Actions", nil)] autorelease];
	bar_item(m, NSLocalizedString(@"Get New Mail", nil), @selector(getMail:), self);
	bar_item(m, NSLocalizedString(@"Mark All Messages as Read", nil), @selector(markAllRead:), self);
	[m addItem: [NSMenuItem separatorItem]];
	bar_item(m, NSLocalizedString(@"Rename Mailbox…", nil), @selector(renameMailbox:), self);
	bar_item(m, NSLocalizedString(@"Edit Smart Mailbox…", nil), @selector(editSmartMailbox:), self);
	bar_item(m, NSLocalizedString(@"Delete Mailbox…", nil), @selector(deleteMailbox:), self);
	[m addItem: [NSMenuItem separatorItem]];
	bar_item(m, NSLocalizedString(@"Accounts…", nil), @selector(showAccounts:), [NSApp delegate]);
	[self popUpMenu: m under: sender];
}

/* every unread message of the mailbox shown, read */
- (void) markAllRead: (id)sender
{
	NSArray *all = [current isVirtual] ? [self rowsForCurrent]
	                                   : [[MailStore sharedStore] messagesInMailbox: [current mbid] limit: 100000];
	NSMutableArray *unread = [NSMutableArray array];
	NSEnumerator *e = [all objectEnumerator];
	id m;
	while ((m = [e nextObject]) != nil) {
		if ([m isKindOfClass: [MailMessageInfo class]] && [m isUnread] && ![m outboxId]) {
			[unread addObject: m];
		}
	}
	if ([unread count] == 0) {
		return;
	}
	[self eachSession: unread do: ^(MailSession *s, NSArray *mine) { [s setFlag: MailFlagSeen on: YES forMessages: mine]; }];
	[list setNeedsDisplay: YES];
}

- (void) toggleRead: (id)sender
{
	NSArray *sel = [self actionMessages];
	if ([sel count] == 0)
		return;
	BOOL read = [[sel objectAtIndex: 0] isUnread];
	[self eachSession: sel do: ^(MailSession *s, NSArray *mine) { [s setFlag: MailFlagSeen on: read forMessages: mine]; }];
	[list setNeedsDisplay: YES];
}

- (BOOL) windowShouldClose: (id)w
{
	/* the viewer hides; the app keeps running for new mail and the badge */
	[window orderOut: nil];
	return NO;
}

@end
