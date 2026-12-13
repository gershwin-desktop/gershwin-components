/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "MailActivityWindow.h"
#import "MailSession.h"
#import "MailAccount.h"
#import "MailUtil.h"
#import "AppearanceMetrics.h"

/* the measures of the desktop's progress window, so the two look alike: a fixed width, rows of an icon, a title,
 * a bar and a status line, at most four rows before the list scrolls */
#define ACTIVITY_W 460.0
#define SIDE METRICS_CONTENT_SIDE_MARGIN
#define ICON 32.0
#define ICON_GAP 12.0
#define PAD 12.0
#define LINE_GAP 4.0
#define STOP_SIZE 14.0
#define STOP_GAP 8.0
#define MAX_VISIBLE_ROWS 4

static NSFont *
row_font(void)
{
	return METRICS_FONT_SYSTEM_REGULAR_11;
}

/* a line of text: the font's line and a pixel above and below */
static CGFloat
text_height(void)
{
	return ceil([row_font() defaultLineHeightForFont]) + 2;
}

static CGFloat
bar_height(void)
{
	return NSProgressIndicatorPreferredThickness;
}

static CGFloat
row_height(void)
{
	return PAD + text_height() + LINE_GAP + bar_height() + LINE_GAP + text_height() + PAD;
}

static NSString *
count_text(NSUInteger n)
{
	static NSNumberFormatter *f;
	if (f == nil) {
		f = [[NSNumberFormatter alloc] init];
		[f setNumberStyle: NSNumberFormatterDecimalStyle];
	}
	return [f stringFromNumber: [NSNumber numberWithUnsignedInteger: n]];
}

/* the rows from the top down, on the list's background, a hairline above every row but the first */
@interface MailActivityList : NSView
@end

@implementation MailActivityList
- (BOOL) isFlipped
{
	return YES;
}

- (void) drawRect: (NSRect)r
{
	[[NSColor controlBackgroundColor] set];
	NSRectFill(r);
	[[NSColor gridColor] set];
	CGFloat y;
	for (y = row_height(); y < NSHeight([self bounds]); y += row_height()) {
		NSRectFill(NSMakeRect(0, y, NSWidth([self bounds]), 1));
	}
}
@end

static NSTextField *
row_label(NSView *v, NSColor *color)
{
	NSTextField *t = [[[NSTextField alloc] initWithFrame: NSZeroRect] autorelease];
	[t setFont: row_font()];
	[t setTextColor: color];
	[t setEditable: NO];
	[t setSelectable: NO];
	[t setBezeled: NO];
	[t setBordered: NO];
	[t setDrawsBackground: NO];
	[t setAutoresizingMask: NSViewWidthSizable];
	[[t cell] setLineBreakMode: NSLineBreakByTruncatingMiddle];
	[v addSubview: t];
	return t;
}

/* the theme's stop image; drawn when a theme has none: a grey disc with a white cross */
static NSImage *
stop_image(void)
{
	NSImage *img = [NSImage imageNamed: @"GSStop"];
	if (img != nil) {
		return img;
	}
	img = [[[NSImage alloc] initWithSize: NSMakeSize(STOP_SIZE, STOP_SIZE)] autorelease];
	[img lockFocus];
	[[NSColor colorWithCalibratedWhite: 0.55 alpha: 1] set];
	[[NSBezierPath bezierPathWithOvalInRect: NSMakeRect(0.5, 0.5, STOP_SIZE - 1, STOP_SIZE - 1)] fill];
	NSBezierPath *x = [NSBezierPath bezierPath];
	CGFloat a = STOP_SIZE * 0.32, b = STOP_SIZE - a;
	[x moveToPoint: NSMakePoint(a, a)];
	[x lineToPoint: NSMakePoint(b, b)];
	[x moveToPoint: NSMakePoint(a, b)];
	[x lineToPoint: NSMakePoint(b, a)];
	[x setLineWidth: 1.6];
	[x setLineCapStyle: NSRoundLineCapStyle];
	[[NSColor whiteColor] set];
	[x stroke];
	[img unlockFocus];
	return img;
}

@implementation MailActivityWindow

- (id) init
{
	if ((self = [super init]) == nil) {
		return nil;
	}
	rows = [[NSMutableArray alloc] init];
	panel = [[NSPanel alloc] initWithContentRect: NSMakeRect(0, 0, ACTIVITY_W, row_height())
	    styleMask: NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask
	    backing: NSBackingStoreBuffered defer: YES];
	[panel setTitle: NSLocalizedString(@"Activity", nil)];
	[panel setReleasedWhenClosed: NO];
	[panel setHidesOnDeactivate: NO];
	[panel setFloatingPanel: NO];
	[panel setBecomesKeyOnlyIfNeeded: YES];
	[panel setDelegate: self];
	scroll = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, ACTIVITY_W, row_height())];
	[scroll setBorderType: NSNoBorder];
	[scroll setHasVerticalScroller: YES];
	[scroll setAutohidesScrollers: YES];
	[scroll setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
	list = [[MailActivityList alloc] initWithFrame: NSMakeRect(0, 0, ACTIVITY_W, row_height())];
	[list setAutoresizingMask: NSViewWidthSizable];
	[scroll setDocumentView: list];
	[panel setContentView: scroll];
	[[NSNotificationCenter defaultCenter] addObserver: self selector: @selector(statusChanged:)
	    name: MailStatusChanged object: nil];
	return self;
}

- (void) dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver: self];
	[panel setDelegate: nil];
	[panel release];
	[scroll release];
	[list release];
	[sessions release];
	[rows release];
	[super dealloc];
}

/* the panel as high as its rows, up to four; its top stays where it was */
- (void) fitPanel
{
	NSUInteger n = MAX((NSUInteger)1, [sessions count]);
	CGFloat h = MIN(n, (NSUInteger)MAX_VISIBLE_ROWS) * row_height();
	NSRect content = [panel contentRectForFrameRect: [panel frame]];
	content.origin.y = NSMaxY(content) - h;
	content.size.height = h;
	content.size.width = ACTIVITY_W;
	[panel setFrame: [panel frameRectForContentRect: content] display: NO];
	[list setFrame: NSMakeRect(0, 0, [scroll contentSize].width, n * row_height())];
}

/* a row of views per account: the icon, the title, the bar and its stop button, the status */
- (void) buildRows
{
	NSEnumerator *e = [[[[list subviews] copy] autorelease] objectEnumerator];
	NSView *sub;
	while ((sub = [e nextObject]) != nil) {
		[sub removeFromSuperview];
	}
	[rows removeAllObjects];
	[self fitPanel];
	CGFloat w = NSWidth([list frame]);
	if ([sessions count] == 0) {
		NSTextField *t = row_label(list, [NSColor disabledControlTextColor]);
		[t setFrame: NSMakeRect(SIDE, (row_height() - text_height()) / 2, w - 2 * SIDE, text_height())];
		[t setAlignment: NSCenterTextAlignment];
		[t setStringValue: NSLocalizedString(@"No accounts", nil)];
		return;
	}
	CGFloat x = SIDE + ICON + ICON_GAP, tw = w - x - SIDE;
	NSUInteger i;
	for (i = 0; i < [sessions count]; i++) {
		CGFloat top = i * row_height();
		NSImageView *icon = [[[NSImageView alloc] initWithFrame:
		    NSMakeRect(SIDE, top + (row_height() - ICON) / 2, ICON, ICON)] autorelease];
		[icon setImage: [NSApp applicationIconImage]];
		[icon setImageScaling: NSImageScaleProportionallyUpOrDown];
		[icon setEditable: NO];
		[list addSubview: icon];
		NSTextField *title = row_label(list, [NSColor controlTextColor]);
		NSProgressIndicator *bar = [[[NSProgressIndicator alloc] initWithFrame:
		    NSMakeRect(x, top + PAD + text_height() + LINE_GAP, tw - STOP_SIZE - STOP_GAP, bar_height())] autorelease];
		[bar setStyle: NSProgressIndicatorBarStyle];
		[bar setIndeterminate: YES];
		[bar setMinValue: 0];
		[bar setAutoresizingMask: NSViewWidthSizable];
		[list addSubview: bar];
		NSButton *stop = [[[NSButton alloc] initWithFrame: NSMakeRect(NSMaxX([bar frame]) + STOP_GAP,
		    NSMidY([bar frame]) - STOP_SIZE / 2, STOP_SIZE, STOP_SIZE)] autorelease];
		[stop setButtonType: NSMomentaryChangeButton];
		[stop setBordered: NO];
		[stop setImagePosition: NSImageOnly];
		[stop setImage: stop_image()];
		[stop setToolTip: NSLocalizedString(@"Stop", nil)];
		[stop setTag: i];
		[stop setTarget: self];
		[stop setAction: @selector(stop:)];
		[stop setAutoresizingMask: NSViewMinXMargin];
		[list addSubview: stop];
		NSTextField *status = row_label(list, [NSColor disabledControlTextColor]);
		[rows addObject: [NSDictionary dictionaryWithObjectsAndKeys: title, @"title", bar, @"bar", stop, @"stop",
		    status, @"status", nil]];
	}
	[self refresh];
}

/* what each account is doing. While it works: what happens above the bar, the account and how far it got under
 * it. Otherwise the account above and its state under, the two lines in the middle of the row. */
- (void) refresh
{
	CGFloat x = SIDE + ICON + ICON_GAP, tw = NSWidth([list frame]) - x - SIDE;
	NSUInteger i;
	for (i = 0; i < [rows count] && i < [sessions count]; i++) {
		MailSession *s = [sessions objectAtIndex: i];
		NSDictionary *r = [rows objectAtIndex: i];
		NSProgressIndicator *bar = [r objectForKey: @"bar"];
		NSButton *stop = [r objectForKey: @"stop"];
		NSTextField *title = [r objectForKey: @"title"], *status = [r objectForKey: @"status"];
		NSString *email = [[s account] email] ? [[s account] email] : @"";
		BOOL busy = [s isBusy];
		NSUInteger total = [s progressTotal];
		BOOL counted = busy && [s progressWhat] != nil && total > 0;
		[bar setHidden: !busy];
		[stop setHidden: !busy];
		/* once pressed, the work is ending: nothing more to stop */
		[stop setEnabled: busy && ![s wasStopped]];
		if (counted) {
			[bar stopAnimation: nil];
			[bar setIndeterminate: NO];
			[bar setMaxValue: total];
			[bar setDoubleValue: MIN([s progressDone], total)];
		} else if (busy) {
			[bar setIndeterminate: YES];
			[bar startAnimation: nil];
		} else {
			[bar stopAnimation: nil];
		}
		NSString *head, *line;
		NSColor *lineColor = [NSColor disabledControlTextColor];
		if (counted) {
			head = [s progressWhat];
			line = [NSString stringWithFormat: NSLocalizedString(@"%@ - %@ of %@ messages", nil), email,
			    count_text(MIN([s progressDone], total)), count_text(total)];
		} else if (busy) {
			head = [s status] ? [s status] : NSLocalizedString(@"Working…", nil);
			line = email;
		} else {
			head = email;
			if ([s lastError]) {
				line = [s lastError];
				lineColor = [NSColor colorWithCalibratedRed: 0.75 green: 0.10 blue: 0.10 alpha: 1];
			} else if ([s wasStopped]) {
				line = NSLocalizedString(@"Stopped", nil);
			} else if ([s lastFinished]) {
				line = [NSString stringWithFormat: NSLocalizedString(@"Up to date, last checked %@", nil), MailColumnDate([s lastFinished])];
			} else {
				line = NSLocalizedString(@"Waiting to check for mail", nil);
			}
		}
		[title setStringValue: head];
		[status setStringValue: line];
		[status setTextColor: lineColor];
		/* without the bar, the two lines sit in the middle of the row */
		CGFloat top = i * row_height() + PAD + (busy ? 0 : (bar_height() + LINE_GAP) / 2);
		[title setFrame: NSMakeRect(x, top, tw, text_height())];
		[status setFrame: NSMakeRect(x, top + text_height() + LINE_GAP + (busy ? bar_height() + LINE_GAP : 0),
		    tw, text_height())];
	}
	[list setNeedsDisplay: YES];
}

- (void) stop: (id)sender
{
	NSInteger i = [sender tag];
	if (i >= 0 && (NSUInteger)i < [sessions count]) {
		[[sessions objectAtIndex: i] stopWork];
	}
}

- (void) setSessions: (NSArray *)s
{
	ASSIGN(sessions, s);
	if ([panel isVisible]) {
		[self buildRows];
	}
}

- (void) statusChanged: (NSNotification *)n
{
	if ([panel isVisible]) {
		[self refresh];
	}
}

- (void) show
{
	BOOL first = ![panel isVisible] && [rows count] == 0;
	[self buildRows];
	if (first && ![panel setFrameUsingName: @"MailActivity"]) {
		[panel center];
	}
	[panel setFrameAutosaveName: @"MailActivity"];
	[self buildRows];	/* again: the saved frame may have another height */
	[panel makeKeyAndOrderFront: nil];
}

@end
