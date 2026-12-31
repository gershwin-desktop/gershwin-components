/*
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import "MailConnectionDoctor.h"
#import "MailSession.h"
#import "MailAccount.h"
#import "MailIMAP.h"
#import "MailSMTP.h"
#import "AppearanceMetrics.h"
#include <dispatch/dispatch.h>

#define DOCTOR_W 480.0
#define ROW_H 52.0
#define LIGHT 14.0
/* the window's margins and the space between its groups, as every window of the desktop has them */
#define SIDE METRICS_CONTENT_SIDE_MARGIN
#define LINE_H 18.0
#define HEAD_H (METRICS_CONTENT_TOP_MARGIN + LINE_H + METRICS_BUTTON_VERT_INTERSPACE)
#define FOOT_H (METRICS_BUTTON_VERT_INTERSPACE + METRICS_BUTTON_HEIGHT + METRICS_CONTENT_BOTTOM_MARGIN)

typedef enum { DoctorChecking = 0, DoctorOK = 1, DoctorFailed = 2 } DoctorState;

/* a round light, lit from above like the status lights of the time */
@interface MailDoctorLight : NSView
{
	DoctorState state;
}
- (void) setState: (DoctorState)s;
@end

@implementation MailDoctorLight
- (void) setState: (DoctorState)s
{
	state = s;
	[self setNeedsDisplay: YES];
}

- (void) drawRect: (NSRect)r
{
	NSColor *c = state == DoctorOK ? [NSColor colorWithCalibratedRed: 0.20 green: 0.72 blue: 0.25 alpha: 1]
	    : state == DoctorFailed ? [NSColor colorWithCalibratedRed: 0.86 green: 0.18 blue: 0.16 alpha: 1]
	    : [NSColor colorWithCalibratedRed: 0.96 green: 0.74 blue: 0.12 alpha: 1];
	NSRect b = NSInsetRect([self bounds], 1, 1);
	NSBezierPath *p = [NSBezierPath bezierPathWithOvalInRect: b];
	NSGradient *g = [[[NSGradient alloc] initWithStartingColor: [c blendedColorWithFraction: 0.45 ofColor: [NSColor whiteColor]]
	    endingColor: c] autorelease];
	[g drawInBezierPath: p angle: [self isFlipped] ? 90 : 270];
	[[c shadowWithLevel: 0.35] set];
	[p setLineWidth: 1];
	[p stroke];
}
@end

/* the rows from the top down, a hairline between them */
@interface MailDoctorView : NSView
@end

@implementation MailDoctorView
- (BOOL) isFlipped
{
	return YES;
}

- (void) drawRect: (NSRect)r
{
	NSRect b = [self bounds];
	[[NSColor windowBackgroundColor] set];
	NSRectFill(r);
	NSRect list = NSMakeRect(0, HEAD_H, NSWidth(b), NSHeight(b) - HEAD_H - FOOT_H);
	[[NSColor whiteColor] set];
	NSRectFill(NSIntersectionRect(r, list));
	[[NSColor colorWithCalibratedWhite: 0.70 alpha: 1] set];
	NSRectFill(NSMakeRect(0, NSMinY(list), NSWidth(b), 1));
	NSRectFill(NSMakeRect(0, NSMaxY(list) - 1, NSWidth(b), 1));
	[[NSColor colorWithCalibratedWhite: 0.88 alpha: 1] set];
	CGFloat y;
	for (y = NSMinY(list) + ROW_H; y < NSMaxY(list) - 2; y += ROW_H) {
		NSRectFill(NSMakeRect(SIDE + LIGHT + 10, y, NSWidth(b) - 2 * SIDE - LIGHT - 10, 1));
	}
}
@end

static NSTextField *
doctor_label(NSView *v, NSRect f, NSFont *font)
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

static NSString *
security_name(MailSecurity s)
{
	switch (s) {
	case MailSecurityTLS: return @"TLS";
	case MailSecuritySTARTTLS: return @"STARTTLS";
	default: return @"no encryption";
	}
}

@implementation MailConnectionDoctor

- (id) init
{
	if ((self = [super init]) == nil) {
		return nil;
	}
	rows = [[NSMutableArray alloc] init];
	panel = [[NSPanel alloc] initWithContentRect: NSMakeRect(0, 0, DOCTOR_W, HEAD_H + ROW_H + FOOT_H)
	    styleMask: NSTitledWindowMask | NSClosableWindowMask | NSResizableWindowMask
	    backing: NSBackingStoreBuffered defer: YES];
	[panel setTitle: NSLocalizedString(@"Connection Doctor", nil)];
	[panel setReleasedWhenClosed: NO];
	[panel setHidesOnDeactivate: NO];
	[panel setFloatingPanel: NO];
	[panel setDelegate: self];
	[panel setContentView: [[[MailDoctorView alloc] initWithFrame: NSMakeRect(0, 0, DOCTOR_W, HEAD_H + ROW_H + FOOT_H)] autorelease]];
	return self;
}

- (void) dealloc
{
	[panel setDelegate: nil];
	[panel release];
	[sessions release];
	[rows release];
	[summary release];
	[again release];
	[super dealloc];
}

/* the views: a line saying what is checked, two rows per account, Check Again at the foot */
- (void) buildRows
{
	NSView *cv = [panel contentView];
	NSEnumerator *e = [[[[cv subviews] copy] autorelease] objectEnumerator];
	NSView *sub;
	while ((sub = [e nextObject]) != nil) {
		[sub removeFromSuperview];
	}
	[rows removeAllObjects];

	NSUInteger n = MAX((NSUInteger)1, 2 * [sessions count]);
	NSRect content = [panel contentRectForFrameRect: [panel frame]];
	CGFloat w = NSWidth(content), h = HEAD_H + n * ROW_H + FOOT_H;
	content.origin.y = NSMaxY(content) - h;
	content.size.height = h;
	[panel setFrame: [panel frameRectForContentRect: content] display: NO];
	[panel setMinSize: [panel frameRectForContentRect: NSMakeRect(0, 0, 360, h)].size];
	[panel setMaxSize: [panel frameRectForContentRect: NSMakeRect(0, 0, 2000, h)].size];

	ASSIGN(summary, doctor_label(cv, NSMakeRect(SIDE, METRICS_CONTENT_TOP_MARGIN, w - 2 * SIDE, LINE_H),
	    METRICS_FONT_SYSTEM_REGULAR_13));

	if ([sessions count] == 0) {
		NSTextField *t = doctor_label(cv, NSMakeRect(SIDE, HEAD_H + (ROW_H - 18) / 2, w - 2 * SIDE, 18),
		    METRICS_FONT_SYSTEM_REGULAR_13);
		[t setStringValue: NSLocalizedString(@"No accounts", nil)];
		[t setAlignment: NSCenterTextAlignment];
		[t setTextColor: [NSColor grayColor]];
	}
	NSUInteger i;
	for (i = 0; i < 2 * [sessions count]; i++) {
		CGFloat top = HEAD_H + i * ROW_H;
		MailDoctorLight *light = [[[MailDoctorLight alloc] initWithFrame:
		    NSMakeRect(SIDE, top + (ROW_H - LIGHT) / 2, LIGHT, LIGHT)] autorelease];
		[cv addSubview: light];
		CGFloat x = SIDE + LIGHT + 10;
		NSTextField *name = doctor_label(cv, NSMakeRect(x, top + 8, w - x - SIDE, 18), METRICS_FONT_SYSTEM_BOLD_13);
		NSTextField *detail = doctor_label(cv, NSMakeRect(x, top + 28, w - x - SIDE, 16), METRICS_FONT_SYSTEM_REGULAR_11);
		[detail setTextColor: [NSColor colorWithCalibratedWhite: 0.40 alpha: 1]];
		[rows addObject: [NSDictionary dictionaryWithObjectsAndKeys: light, @"light", name, @"name", detail, @"detail", nil]];
	}

	NSButton *b = [[[NSButton alloc] initWithFrame: NSZeroRect] autorelease];
	[b setTitle: NSLocalizedString(@"Check Again", nil)];
	[b setBezelStyle: NSRoundedBezelStyle];
	[b sizeToFit];
	CGFloat bw = MAX(METRICS_BUTTON_MIN_WIDTH, NSWidth([b frame]) + 2 * METRICS_BUTTON_TITLE_MIN_MARGIN);
	[b setFrame: NSMakeRect(w - SIDE - bw, h - METRICS_CONTENT_BOTTOM_MARGIN - METRICS_BUTTON_HEIGHT, bw, METRICS_BUTTON_HEIGHT)];
	[b setTarget: self];
	[b setAction: @selector(checkAgain:)];
	[b setAutoresizingMask: NSViewMinXMargin];
	[cv addSubview: b];
	ASSIGN(again, b);
	[cv setNeedsDisplay: YES];
}

- (void) setRow: (NSUInteger)i state: (DoctorState)st detail: (NSString *)text
{
	if (i >= [rows count]) {
		return;
	}
	NSDictionary *r = [rows objectAtIndex: i];
	[(MailDoctorLight *)[r objectForKey: @"light"] setState: st];
	NSTextField *d = [r objectForKey: @"detail"];
	[d setStringValue: text ? text : @""];
	/* the light tells a failure; its reason is in the color of text, darker than what went well */
	[d setTextColor: st == DoctorFailed ? [NSColor controlTextColor] : [NSColor colorWithCalibratedWhite: 0.40 alpha: 1]];
	[d setToolTip: text];
}

/* one server's answer, on the main thread */
- (void) finishRow: (NSUInteger)i generation: (unsigned)gen ok: (BOOL)ok error: (NSString *)err server: (NSString *)server
{
	if (gen != generation) {
		return;
	}
	if (ok) {
		[self setRow: i state: DoctorOK detail: [NSString stringWithFormat: NSLocalizedString(@"%@: connected and signed in", nil), server]];
	} else {
		/* the reason names the server itself where it is about reaching it */
		[self setRow: i state: DoctorFailed detail: err ? err : [NSString stringWithFormat: NSLocalizedString(@"%@: the server could not be reached", nil), server]];
	}
	if (pending > 0) {
		pending--;
	}
	if (pending == 0) {
		[summary setStringValue: NSLocalizedString(@"Done. Each server's light shows how it answered.", nil)];
		[again setEnabled: YES];
	}
}

/* every server at once, each on its own connection so that a slow one holds up no other */
- (void) checkAgain: (id)sender
{
	generation++;
	unsigned gen = generation;
	pending = 2 * [sessions count];
	[again setEnabled: pending == 0];
	[summary setStringValue: pending ? NSLocalizedString(@"Checking that Mail can reach and sign in to each server…", nil) : @""];
	NSUInteger i;
	for (i = 0; i < [sessions count]; i++) {
		MailAccount *a = [(MailSession *)[sessions objectAtIndex: i] account];
		NSString *email = [a email] ? [a email] : @"";
		NSDictionary *in = [rows objectAtIndex: 2 * i], *out = [rows objectAtIndex: 2 * i + 1];
		[[in objectForKey: @"name"] setStringValue: [NSString stringWithFormat: NSLocalizedString(@"%@ - Incoming (IMAP)", nil), email]];
		[[out objectForKey: @"name"] setStringValue: [NSString stringWithFormat: NSLocalizedString(@"%@ - Outgoing (SMTP)", nil), email]];
		NSString *inServer = [NSString stringWithFormat: @"%@:%d, %@", [a imapHost] ? [a imapHost] : @"",
		    [a imapPort], security_name([a imapSecurity])];
		NSString *outServer = [NSString stringWithFormat: @"%@:%d, %@", [a smtpHost] ? [a smtpHost] : @"",
		    [a smtpPort], security_name([a smtpSecurity])];
		[self setRow: 2 * i state: DoctorChecking detail: [NSString stringWithFormat: NSLocalizedString(@"%@: checking…", nil), inServer]];
		[self setRow: 2 * i + 1 state: DoctorChecking detail: [NSString stringWithFormat: NSLocalizedString(@"%@: checking…", nil), outServer]];

		/* the blocks retain what they capture when dispatch copies them, before the pools below drain */
		NSUInteger row = 2 * i;
		dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
			NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
			NSString *err = nil;
			MailIMAP *imap = [[MailIMAP alloc] initWithAccount: a];
			BOOL ok = [imap connect: &err];
			[imap disconnect];
			[imap release];
			dispatch_async(dispatch_get_main_queue(), ^{
				[self finishRow: row generation: gen ok: ok error: err server: inServer];
			});
			[pool release];
		});
		dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
			NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
			NSString *err = nil;
			BOOL ok = MailCheckOutgoingServer(a, &err);
			dispatch_async(dispatch_get_main_queue(), ^{
				[self finishRow: row + 1 generation: gen ok: ok error: err server: outServer];
			});
			[pool release];
		});
	}
}

- (void) setSessions: (NSArray *)s
{
	if (sessions != nil && [s isEqualToArray: sessions]) {
		return;
	}
	ASSIGN(sessions, s);
	if ([panel isVisible]) {
		[self buildRows];
		[self checkAgain: nil];
	}
}

- (void) show
{
	BOOL first = ![panel isVisible] && [rows count] == 0;
	[self buildRows];
	if (first && ![panel setFrameUsingName: @"MailConnectionDoctor"]) {
		[panel center];
	}
	[panel setFrameAutosaveName: @"MailConnectionDoctor"];
	[self buildRows];	/* again: the saved frame may have another height */
	[panel makeKeyAndOrderFront: nil];
	[self checkAgain: nil];
}

@end
