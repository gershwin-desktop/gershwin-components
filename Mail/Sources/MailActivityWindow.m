/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "MailActivityWindow.h"
#import "MailSession.h"
#import "MailAccount.h"
#import "MailUtil.h"
#import "AppearanceMetrics.h"

#define ACTIVITY_W 380.0
#define ROW_H 68.0
#define SIDE 16.0

/* the rows from the top down */
@interface MailActivityView : NSView
@end

@implementation MailActivityView
- (BOOL) isFlipped
{
	return YES;
}

/* a hairline between the accounts, as the lists of the time had */
- (void) drawRect: (NSRect)r
{
	[[NSColor whiteColor] set];
	NSRectFill(r);
	[[NSColor colorWithCalibratedWhite: 0.85 alpha: 1] set];
	CGFloat y;
	for (y = ROW_H; y < NSHeight([self bounds]) - 1; y += ROW_H) {
		NSRectFill(NSMakeRect(SIDE, y - 1, NSWidth([self bounds]) - 2 * SIDE, 1));
	}
}
@end

static NSTextField *
activity_label(NSView *v, NSRect f, NSFont *font)
{
	NSTextField *t = [[[NSTextField alloc] initWithFrame: f] autorelease];
	[t setFont: font];
	[t setEditable: NO];
	[t setSelectable: NO];
	[t setBezeled: NO];
	[t setBordered: NO];
	[t setDrawsBackground: NO];
	[t setAutoresizingMask: NSViewWidthSizable];
	[[t cell] setLineBreakMode: NSLineBreakByTruncatingTail];
	[v addSubview: t];
	return t;
}

@implementation MailActivityWindow

- (id) init
{
	if ((self = [super init]) == nil) {
		return nil;
	}
	rows = [[NSMutableArray alloc] init];
	panel = [[NSPanel alloc] initWithContentRect: NSMakeRect(0, 0, ACTIVITY_W, ROW_H)
	    styleMask: NSTitledWindowMask | NSClosableWindowMask | NSResizableWindowMask
	    backing: NSBackingStoreBuffered defer: YES];
	[panel setTitle: @"Activity"];
	[panel setReleasedWhenClosed: NO];
	[panel setHidesOnDeactivate: NO];
	[panel setFloatingPanel: NO];
	[panel setDelegate: self];
	[panel setContentView: [[[MailActivityView alloc] initWithFrame: NSMakeRect(0, 0, ACTIVITY_W, ROW_H)] autorelease]];
	[[NSNotificationCenter defaultCenter] addObserver: self selector: @selector(statusChanged:)
	    name: MailStatusChanged object: nil];
	return self;
}

- (void) dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver: self];
	[panel setDelegate: nil];
	[panel release];
	[sessions release];
	[rows release];
	[super dealloc];
}

/* a row of views per account: its address, the bar, the line under it */
- (void) buildRows
{
	NSView *cv = [panel contentView];
	NSEnumerator *e = [[[[cv subviews] copy] autorelease] objectEnumerator];
	NSView *sub;
	while ((sub = [e nextObject]) != nil) {
		[sub removeFromSuperview];
	}
	[rows removeAllObjects];

	NSUInteger n = MAX((NSUInteger)1, [sessions count]);
	NSRect f = [panel frame];
	NSRect content = [panel contentRectForFrameRect: f];
	CGFloat w = NSWidth(content), h = n * ROW_H;
	/* the top stays where it was; the height is the rows' */
	content.origin.y = NSMaxY(content) - h;
	content.size.height = h;
	[panel setFrame: [panel frameRectForContentRect: content] display: NO];
	[panel setMinSize: [panel frameRectForContentRect: NSMakeRect(0, 0, 260, h)].size];
	[panel setMaxSize: [panel frameRectForContentRect: NSMakeRect(0, 0, 2000, h)].size];

	if ([sessions count] == 0) {
		NSTextField *t = activity_label(cv, NSMakeRect(SIDE, (ROW_H - 18) / 2, w - 2 * SIDE, 18),
		    METRICS_FONT_SYSTEM_REGULAR_13);
		[t setStringValue: @"No accounts"];
		[t setAlignment: NSCenterTextAlignment];
		[t setTextColor: [NSColor grayColor]];
		return;
	}
	NSUInteger i;
	for (i = 0; i < [sessions count]; i++) {
		CGFloat top = i * ROW_H;
		NSTextField *name = activity_label(cv, NSMakeRect(SIDE, top + 10, w - 2 * SIDE, 18), METRICS_FONT_SYSTEM_BOLD_13);
		NSProgressIndicator *bar = [[[NSProgressIndicator alloc] initWithFrame:
		    NSMakeRect(SIDE, top + 31, w - 2 * SIDE, 12)] autorelease];
		[bar setIndeterminate: YES];
		[bar setStyle: NSProgressIndicatorBarStyle];
		[bar setAutoresizingMask: NSViewWidthSizable];
		[cv addSubview: bar];
		NSTextField *detail = activity_label(cv, NSMakeRect(SIDE, top + 46, w - 2 * SIDE, 16), METRICS_FONT_SYSTEM_REGULAR_11);
		[rows addObject: [NSDictionary dictionaryWithObjectsAndKeys: name, @"name", bar, @"bar", detail, @"detail", nil]];
	}
	[self refresh];
}

/* what each account is doing; the bar moves only while it works */
- (void) refresh
{
	NSUInteger i;
	for (i = 0; i < [rows count] && i < [sessions count]; i++) {
		MailSession *s = [sessions objectAtIndex: i];
		NSDictionary *r = [rows objectAtIndex: i];
		NSProgressIndicator *bar = [r objectForKey: @"bar"];
		NSTextField *detail = [r objectForKey: @"detail"];
		[[r objectForKey: @"name"] setStringValue: [[s account] email] ? [[s account] email] : @""];
		BOOL busy = [s isBusy];
		[bar setHidden: !busy];
		if (busy) {
			[bar startAnimation: nil];
		} else {
			[bar stopAnimation: nil];
		}
		NSString *text;
		NSColor *color = [NSColor colorWithCalibratedWhite: 0.40 alpha: 1];
		if (busy) {
			text = [s status] ? [s status] : @"Working…";
		} else if ([s lastError]) {
			text = [s lastError];
			color = [NSColor colorWithCalibratedRed: 0.75 green: 0.10 blue: 0.10 alpha: 1];
		} else if ([s lastFinished]) {
			text = [NSString stringWithFormat: @"Up to date, last checked %@", MailColumnDate([s lastFinished])];
		} else {
			text = @"Waiting to check for mail";
		}
		/* while the bar is hidden, the name and the line under it sit in the middle of the row */
		NSTextField *name = [r objectForKey: @"name"];
		NSRect nf = [name frame], df = [detail frame];
		nf.origin.y = i * ROW_H + (busy ? 10 : 15);
		df.origin.y = i * ROW_H + (busy ? 46 : 36);
		[name setFrame: nf];
		[detail setFrame: df];
		[detail setStringValue: text];
		[detail setTextColor: color];
	}
	[[panel contentView] setNeedsDisplay: YES];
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
