/* MailAccountPanel: the add/edit account panel (see MailAccountPanel.h). */
#import "MailAccountPanel.h"
#import "MailIMAP.h"
#import "MailUtil.h"
#import "MailViews.h"
#import "MailOAuth.h"
#import "MailAutoconfig.h"
#import "AppearanceMetrics.h"
#include <fcntl.h>
#include <unistd.h>
#include <dispatch/dispatch.h>

static NSTextField *
make_label(NSView *v, NSString *s, NSRect r, BOOL bold)
{
	NSTextField *l = [[[NSTextField alloc] initWithFrame: r] autorelease];
	[l setStringValue: s];
	[l setEditable: NO];
	[l setSelectable: NO];
	[l setBezeled: NO];
	[l setDrawsBackground: NO];
	[l setFont: bold ? METRICS_FONT_SYSTEM_BOLD_13 : METRICS_FONT_SYSTEM_REGULAR_13];
	[l setAlignment: bold ? NSLeftTextAlignment : NSRightTextAlignment];
	[v addSubview: l];
	return l;
}

static NSTextField *
make_field(NSView *v, NSRect r)
{
	NSTextField *f = [[[NSTextField alloc] initWithFrame: r] autorelease];
	[f setFont: METRICS_FONT_SYSTEM_REGULAR_13];
	[v addSubview: f];
	return f;
}

static NSPopUpButton *
make_security(NSView *v, NSRect r)
{
	NSPopUpButton *p = [[[NSPopUpButton alloc] initWithFrame: r pullsDown: NO] autorelease];
	[p addItemWithTitle: @"TLS"];
	[p addItemWithTitle: @"STARTTLS"];
	[p addItemWithTitle: NSLocalizedString(@"None", nil)];
	[v addSubview: p];
	return p;
}

/* Drawn once more a moment after it is shown: its first drawing can happen before the window is mapped, and GNUstep
 * repaints only after an event, so it sat there empty until one came (QEMU, 2026-11-08: the window held its contents,
 * the screen did not). */
@interface NSWindow (MailKick)
- (void) mailKick;
@end
@implementation NSWindow (MailKick)
/* a frame change and back, displayed: the window is configured (and exposed) again */
- (void) mailKick
{
	NSRect f = [self frame], g = f;
	g.size.height += 1;
	[self setFrame: g display: YES];
	[self setFrame: f display: YES];
	[self display];
	[self flushWindow];
}
@end

static void
redisplay_soon(NSWindow *w)
{
	NSArray *modes = [NSArray arrayWithObjects: NSDefaultRunLoopMode, NSModalPanelRunLoopMode, nil];
	[w performSelector: @selector(display) withObject: nil afterDelay: 0.3 inModes: modes];
	[w performSelector: @selector(mailKick) withObject: nil afterDelay: 1.5 inModes: modes];
	MailWakeEventLoop();
}

/* a content rect of this size in the middle of the screen. Windows are made where they will be: -center after
 * creation left these windows' contents unpainted on screen (QEMU, 2026-11-08), while the viewer and compose
 * windows, made in place, were fine. */
static NSRect
centered(CGFloat w, CGFloat h)
{
	NSRect v = [[NSScreen mainScreen] visibleFrame];
	if (NSWidth(v) <= 0)
		return NSMakeRect(100, 100, w, h);
	return NSMakeRect(floor(NSMidX(v) - w / 2), floor(NSMidY(v) - h / 2 + 60), w, h);
}

@implementation MailAccountPanel

- (id) init
{
	if ((self = [super init]) == nil)
		return nil;
	cancelPipe[0] = cancelPipe[1] = -1;
	/* a panel, not a window: a window becoming key makes the Eau theme push the application's menu to the menu bar, and that
	 * distributed-objects call crashed GNUstep base here twice (QEMU, 2026-11-08); a panel makes no push */
	/* laid out from the top on the desktop's metrics: a row is a 22 px field and 8 px of space, labels right-aligned
	 * against the fields, the buttons at the bottom right */
	const CGFloat lw = 120, fw = 320, row = METRICS_TEXT_INPUT_FIELD_HEIGHT + METRICS_SPACE_8;
	/* (586 for the fields, the message and the buttons, and a line for the link to Google's app passwords) */
	const CGFloat linkH = 16, W = METRICS_CONTENT_SIDE_MARGIN * 2 + lw + METRICS_SPACE_8 + fw, H = 586 + linkH + METRICS_SPACE_8;
	const CGFloat lx = METRICS_CONTENT_SIDE_MARGIN, fx = lx + lw + METRICS_SPACE_8, hostW = 200, portW = 56;
	const CGFloat popH = METRICS_BUTTON_HEIGHT, popY = (METRICS_TEXT_INPUT_FIELD_HEIGHT - METRICS_BUTTON_HEIGHT) / 2;
	panel = [[MailKeyOrderPanel alloc] initWithContentRect: centered(W, H)
	    styleMask: NSTitledWindowMask | NSClosableWindowMask backing: NSBackingStoreBuffered defer: NO];
	[panel setHidesOnDeactivate: NO];
	[panel setDelegate: (id)self];
	[panel setTitle: NSLocalizedString(@"Mail Account", nil)];
	NSView *v = [panel contentView];
	CGFloat y = H - METRICS_CONTENT_TOP_MARGIN - 18;

	make_label(v, NSLocalizedString(@"Sign in to your mail account. iCloud and Yahoo need an app password.", nil),
	    NSMakeRect(lx, y, W - 2 * lx, 18), NO);
	[[[v subviews] lastObject] setAlignment: NSLeftTextAlignment];
	y -= METRICS_SPACE_16 + METRICS_TEXT_INPUT_FIELD_HEIGHT;
	make_label(v, NSLocalizedString(@"Full Name:", nil), NSMakeRect(lx, y + 2, lw, 18), NO);
	nameField = [make_field(v, NSMakeRect(fx, y, fw, METRICS_TEXT_INPUT_FIELD_HEIGHT)) retain];
	y -= row;
	make_label(v, NSLocalizedString(@"Email Address:", nil), NSMakeRect(lx, y + 2, lw, 18), NO);
	emailField = [make_field(v, NSMakeRect(fx, y, fw, METRICS_TEXT_INPUT_FIELD_HEIGHT)) retain];
	[emailField setDelegate: (id)self];
	y -= row;
	make_label(v, NSLocalizedString(@"Sign in with:", nil), NSMakeRect(lx, y + 2, lw, 18), NO);
	authPopup = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(fx, y + popY, hostW, popH) pullsDown: NO];
	[authPopup addItemWithTitle: NSLocalizedString(@"Password", nil)];
	[authPopup addItemWithTitle: NSLocalizedString(@"Google (OAuth)", nil)];
	[authPopup addItemWithTitle: NSLocalizedString(@"Microsoft (OAuth)", nil)];
	[authPopup setTarget: self];
	[authPopup setAction: @selector(authChanged:)];
	[authPopup setRefusesFirstResponder: YES];
	[v addSubview: authPopup];
	y -= row;
	make_label(v, NSLocalizedString(@"Password:", nil), NSMakeRect(lx, y + 2, lw, 18), NO);
	passField = [[NSSecureTextField alloc] initWithFrame: NSMakeRect(fx, y, fw, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
	[passField setFont: METRICS_FONT_SYSTEM_REGULAR_13];
	[v addSubview: passField];

	/* a server's host and port on one row, its user name and security on the next */
	CGFloat portX = fx + fw - portW, secW = fw - hostW - METRICS_SPACE_8;
	NSTextField **hosts[2] = { &imapHost, &smtpHost }, **ports[2] = { &imapPort, &smtpPort }, **users[2] = { &imapUser, &smtpUser };
	NSPopUpButton **secs[2] = { &imapSec, &smtpSec };
	NSString *heads[2] = { NSLocalizedString(@"Incoming Mail (IMAP)", nil), NSLocalizedString(@"Outgoing Mail (SMTP)", nil) };
	int k;
	for (k = 0; k < 2; k++) {
		y -= METRICS_SPACE_20 + 18;
		make_label(v, heads[k], NSMakeRect(lx, y, W - 2 * lx, 18), YES);
		y -= METRICS_SPACE_8 + METRICS_TEXT_INPUT_FIELD_HEIGHT;
		make_label(v, NSLocalizedString(@"Server:", nil), NSMakeRect(lx, y + 2, lw, 18), NO);
		*hosts[k] = [make_field(v, NSMakeRect(fx, y, hostW, METRICS_TEXT_INPUT_FIELD_HEIGHT)) retain];
		make_label(v, NSLocalizedString(@"Port:", nil), NSMakeRect(fx + hostW, y + 2, portX - fx - hostW - METRICS_SPACE_8, 18), NO);
		*ports[k] = [make_field(v, NSMakeRect(portX, y, portW, METRICS_TEXT_INPUT_FIELD_HEIGHT)) retain];
		y -= row;
		make_label(v, NSLocalizedString(@"User Name:", nil), NSMakeRect(lx, y + 2, lw, 18), NO);
		*users[k] = [make_field(v, NSMakeRect(fx, y, hostW, METRICS_TEXT_INPUT_FIELD_HEIGHT)) retain];
		*secs[k] = [make_security(v, NSMakeRect(fx + hostW + METRICS_SPACE_8, y + popY, secW, popH)) retain];
	}

	y -= METRICS_SPACE_20 + METRICS_TEXT_INPUT_FIELD_HEIGHT;
	make_label(v, NSLocalizedString(@"Other Addresses:", nil), NSMakeRect(lx, y + 2, lw, 18), NO);
	aliasField = [make_field(v, NSMakeRect(fx, y, fw, METRICS_TEXT_INPUT_FIELD_HEIGHT)) retain];
	[[aliasField cell] setPlaceholderString: NSLocalizedString(@"me@example.org, Me <work@example.com>", nil)];
	y -= METRICS_SPACE_8 + 70;
	make_label(v, NSLocalizedString(@"Signature:", nil), NSMakeRect(lx, y + 70 - 20, lw, 18), NO);
	NSScrollView *ss = [[[NSScrollView alloc] initWithFrame: NSMakeRect(fx, y, fw, 70)] autorelease];
	[ss setHasVerticalScroller: YES];
	[ss setBorderType: NSBezelBorder];
	sigView = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, [ss contentSize].width, [ss contentSize].height)];
	[sigView setRichText: NO];
	[sigView setFont: METRICS_FONT_SYSTEM_REGULAR_13];
	[sigView setVerticallyResizable: YES];
	[sigView setHorizontallyResizable: NO];
	[sigView setAutoresizingMask: NSViewWidthSizable];
	[[sigView textContainer] setWidthTracksTextView: YES];
	[ss setDocumentView: sigView];
	[v addSubview: ss];

	/* what the sign-in is doing, or why it failed, between the fields and the buttons */
	CGFloat by = METRICS_CONTENT_BOTTOM_MARGIN;
	CGFloat my = by + METRICS_BUTTON_HEIGHT + METRICS_SPACE_12;
	/* Gmail with a password: Google's page for app passwords, as a link under the message */
	appPasswordButton = [[MailLinkButton alloc] initWithFrame: NSMakeRect(lx, my, W - 2 * lx, linkH)];
	[(MailLinkButton *)appPasswordButton setLink: [MailAccount gmailAppPasswordURL]];
	[appPasswordButton setTarget: self];
	[appPasswordButton setAction: @selector(openAppPasswords:)];
	[appPasswordButton setToolTip: NSLocalizedString(@"Opens Google's page for app passwords in the browser", nil)];
	[appPasswordButton setHidden: YES];
	[v addSubview: appPasswordButton];
	my += linkH + METRICS_SPACE_8;
	message = [make_label(v, @"", NSMakeRect(lx, my, W - 2 * lx, y - METRICS_SPACE_12 - my), NO) retain];
	[message setAlignment: NSLeftTextAlignment];
	[message setFont: METRICS_FONT_SYSTEM_REGULAR_11];
	[message setTextColor: [NSColor colorWithCalibratedRed: 0.75 green: 0.1 blue: 0.1 alpha: 1]];

	CGFloat bw = METRICS_BUTTON_MIN_WIDTH;
	okButton = [[NSButton alloc] initWithFrame: NSMakeRect(W - lx - bw, by, bw, METRICS_BUTTON_HEIGHT)];
	[okButton setTitle: NSLocalizedString(@"Sign In", nil)];
	[okButton setBezelStyle: NSRoundedBezelStyle];
	[okButton setKeyEquivalent: @"\r"];
	[okButton setTarget: self];
	[okButton setAction: @selector(signIn:)];
	[v addSubview: okButton];
	cancelButton = [[NSButton alloc] initWithFrame: NSMakeRect(W - lx - 2 * bw - METRICS_BUTTON_HORIZ_INTERSPACE, by, bw,
	    METRICS_BUTTON_HEIGHT)];
	[cancelButton setTitle: NSLocalizedString(@"Cancel", nil)];
	[cancelButton setBezelStyle: NSRoundedBezelStyle];
	[cancelButton setKeyEquivalent: @"\e"];
	[cancelButton setTarget: self];
	[cancelButton setAction: @selector(cancel:)];
	[v addSubview: cancelButton];

	/* an explicit loop of the text fields (see MailCompose.m: GNUstep's recalculated one included buttons) */
	[okButton setRefusesFirstResponder: YES];
	[cancelButton setRefusesFirstResponder: YES];
	[imapSec setRefusesFirstResponder: YES];
	[smtpSec setRefusesFirstResponder: YES];
	[panel setAutorecalculatesKeyViewLoop: NO];
	[(MailKeyOrderPanel *)panel setKeyOrder: [self fieldOrder]];
	[nameField setNextKeyView: emailField];
	[emailField setNextKeyView: passField];
	[passField setNextKeyView: imapHost];
	[imapHost setNextKeyView: imapPort];
	[imapHost setDelegate: (id)self];
	[imapPort setNextKeyView: imapUser];
	[imapUser setNextKeyView: smtpHost];
	[smtpHost setNextKeyView: smtpPort];
	[smtpPort setNextKeyView: smtpUser];
	[smtpUser setNextKeyView: aliasField];
	[aliasField setNextKeyView: sigView];
	[sigView setNextKeyView: nameField];
	return self;
}

- (void) dealloc
{
	[panel release]; [nameField release]; [emailField release]; [passField release];
	[imapHost release]; [imapPort release]; [imapUser release]; [imapSec release];
	[smtpHost release]; [smtpPort release]; [smtpUser release]; [smtpSec release];
	[message release]; [okButton release]; [cancelButton release]; [appPasswordButton release]; [autoDomain release]; [result release];
	[lookingUpDomain release]; [lookedUpDomain release];
	[authPopup release]; [existing release]; [completion release]; [sigView release]; [aliasField release];
	if (cancelPipe[0] >= 0) { close(cancelPipe[0]); close(cancelPipe[1]); }
	[super dealloc];
}

- (NSArray *) fieldOrder
{
	return [NSArray arrayWithObjects: nameField, emailField, passField, imapHost, imapPort, imapUser, smtpHost, smtpPort,
	    smtpUser, aliasField, sigView, nil];
}

- (void) fillFrom: (MailAccount *)a
{
	[imapHost setStringValue: [a imapHost] ? [a imapHost] : @""];
	[imapPort setIntValue: [a imapPort]];
	[imapUser setStringValue: [a imapUser] ? [a imapUser] : @""];
	[imapSec selectItemAtIndex: [a imapSecurity]];
	[smtpHost setStringValue: [a smtpHost] ? [a smtpHost] : @""];
	[smtpPort setIntValue: [a smtpPort]];
	[smtpUser setStringValue: [a smtpUser] ? [a smtpUser] : @""];
	[smtpSec selectItemAtIndex: [a smtpSecurity]];
}

/* the servers follow the address until the user changes them */
- (void) controlTextDidChange: (NSNotification *)n
{
	/* Google's server for a domain of one's own: the app password advice and button */
	if ([n object] == imapHost && !testing && [authPopup indexOfSelectedItem] == MailAuthPassword) {
		[self updateAuth];
		return;
	}
	if ([n object] != emailField)
		return;
	NSString *e = [emailField stringValue];
	NSRange at = [e rangeOfString: @"@"];
	if (at.location == NSNotFound)
		return;
	NSString *domain = [e substringFromIndex: at.location + 1];
	BOOL untouched = [[imapHost stringValue] length] == 0 ||
	    (autoDomain != nil && [[imapHost stringValue] isEqualToString: [[MailAccount accountForEmail: [@"x@" stringByAppendingString: autoDomain]] imapHost]]);
	if (!untouched && ![[imapUser stringValue] isEqualToString: e])
		return;
	ASSIGN(autoDomain, domain);
	[self fillFrom: [MailAccount accountForEmail: e]];
	if (!authChosen) {
		/* Gmail: Google's page when this system can open it (a Google client ID), else an app password */
		MailAuth want = [MailAccount oauthProviderForEmail: e];
		if (want == MailAuthGoogle && [MailOAuth missingClientMessage: want] != nil) {
			want = MailAuthPassword;
		}
		[authPopup selectItemAtIndex: want];
	}
	[self updateAuth];
	/* a domain Mail does not know: its servers are looked up once the typing stops */
	[NSObject cancelPreviousPerformRequestsWithTarget: self selector: @selector(lookUpServers) object: nil];
	if ([MailAutoconfig isGuessedAccount: [MailAccount accountForEmail: e]])
		[self performSelector: @selector(lookUpServers) withObject: nil afterDelay: 0.8];
}

/* the servers still show Mail's guess for the address (imap.<domain>), so a lookup may replace them */
- (BOOL) showsGuessedServers
{
	MailAccount *guess = [MailAccount accountForEmail: [emailField stringValue]];
	return [MailAutoconfig isGuessedAccount: guess] && [[imapHost stringValue] isEqualToString: [guess imapHost]];
}

- (void) lookUpServers
{
	NSString *e = [[[emailField stringValue] copy] autorelease];
	NSString *domain = [MailAutoconfig domainOfEmail: e];
	if (domain == nil || [domain isEqualToString: lookingUpDomain] || [domain isEqualToString: lookedUpDomain] ||
	    ![self showsGuessedServers])
		return;
	ASSIGN(lookingUpDomain, domain);
	[message setTextColor: [NSColor colorWithCalibratedWhite: 0.35 alpha: 1]];
	[message setStringValue: [NSString stringWithFormat: NSLocalizedString(@"Looking up the mail servers of %@…", nil), domain]];
	[self retain];
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
		NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
		NSString *source = nil;
		MailAccount *found = [[MailAutoconfig discoverAccountForEmail: e source: &source] retain];
		[source retain];
		MailRunOnMain(^{
			[self foundServers: found source: source forEmail: e];
			[found release];
			[source release];
			[self release];
		});
		[pool release];
	});
}

- (void) foundServers: (MailAccount *)found source: (NSString *)source forEmail: (NSString *)e
{
	NSString *domain = [MailAutoconfig domainOfEmail: e];
	BOOL current = [[emailField stringValue] isEqualToString: e] && [self showsGuessedServers];
	BOOL signIn = signInAfterLookup;
	DESTROY(lookingUpDomain);
	ASSIGN(lookedUpDomain, domain);
	signInAfterLookup = NO;
	if (current && found != nil) {
		[self fillFrom: found];
		if (!authChosen) {
			MailAuth want = [found auth];
			/* Google's page when this system can open it, else an app password */
			if ([MailAccount isGoogleHosted: e imapHost: [found imapHost]])
				want = [MailOAuth missingClientMessage: MailAuthGoogle] == nil ? MailAuthGoogle : MailAuthPassword;
			[authPopup selectItemAtIndex: want];
		}
	}
	if (signIn) {
		[self setBusy: NO];
		[self signIn: nil];
		return;
	}
	[self updateAuth];
	if (current && [[message stringValue] length] == 0) {
		[message setStringValue: found != nil
		    ? [NSString stringWithFormat: NSLocalizedString(@"Found the mail servers of %@ (from %@).", nil), domain, source]
		    : [NSString stringWithFormat: NSLocalizedString(@"Mail could not find the servers of %@. Enter the ones your mail provider names.", nil), domain]];
	}
}

/* Gmail or a domain of one's own at Google: an app password, 16 letters */
- (BOOL) isGoogle
{
	return [MailAccount isGoogleHosted: [emailField stringValue] imapHost: [imapHost stringValue]];
}

/* OAuth: no password; what Sign In will do */
- (void) updateAuth
{
	MailAuth a = (MailAuth)[authPopup indexOfSelectedItem];
	BOOL gmail = [self isGoogle];
	[passField setEnabled: a == MailAuthPassword];
	[passField setEditable: a == MailAuthPassword];
	[appPasswordButton setHidden: !(gmail && a == MailAuthPassword)];
	if (a == MailAuthPassword) {
		[message setTextColor: [NSColor colorWithCalibratedWhite: 0.35 alpha: 1]];
		[message setStringValue: gmail ? NSLocalizedString(@"Gmail needs an app password: turn on 2-Step Verification for your Google account, create an app password on Google's page below, and enter the 16 letters Google shows as the password.", nil) : @""];
		return;
	}
	NSString *missing = [MailOAuth missingClientMessage: a];
	[message setTextColor: missing ? [NSColor colorWithCalibratedRed: 0.75 green: 0.1 blue: 0.1 alpha: 1]
	                               : [NSColor colorWithCalibratedWhite: 0.35 alpha: 1]];
	[message setStringValue: missing ? missing : (a == MailAuthGoogle
	    ? NSLocalizedString(@"Sign In opens Google's sign-in page in the browser. No app password is needed, with or without 2-Step Verification.", nil)
	    : NSLocalizedString(@"Sign In shows a code to enter on Microsoft's sign-in page.", nil))];
}

- (void) openAppPasswords: (id)sender
{
	[[NSWorkspace sharedWorkspace] openURL: [NSURL URLWithString: [MailAccount gmailAppPasswordURL]]];
}

- (void) authChanged: (id)sender
{
	authChosen = YES;
	[self updateAuth];
}

- (MailAccount *) accountFromFields
{
	MailAccount *a = [MailAccount accountForEmail: [emailField stringValue]];
	[a setFullName: [nameField stringValue]];
	[a setPassword: [MailAccount password: [passField stringValue] forEmail: [emailField stringValue]
	    imapHost: [imapHost stringValue]]];
	[a setImapHost: [imapHost stringValue]];
	[a setImapPort: [imapPort intValue]];
	[a setImapUser: [imapUser stringValue]];
	[a setImapSecurity: (MailSecurity)[imapSec indexOfSelectedItem]];
	[a setSmtpHost: [smtpHost stringValue]];
	[a setSmtpPort: [smtpPort intValue]];
	[a setSmtpUser: [smtpUser stringValue]];
	[a setSmtpSecurity: (MailSecurity)[smtpSec indexOfSelectedItem]];
	[a setAuth: (MailAuth)[authPopup indexOfSelectedItem]];
	[a setSignature: [[sigView string] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]]];
	[a setAliases: MailSplitAddresses([aliasField stringValue])];
	/* editing an OAuth account keeps its sign-in */
	if (existing != nil && [existing auth] == [a auth] && [a usesOAuth])
		[a setRefreshToken: [existing refreshToken]];
	if ([a usesOAuth])
		[a setPassword: nil];
	return a;
}

- (void) setBusy: (BOOL)b
{
	testing = b;
	[okButton setEnabled: !b];
	[okButton setTitle: b ? NSLocalizedString(@"Signing In…", nil) : NSLocalizedString(@"Sign In", nil)];
}

- (void) signIn: (id)sender
{
	if (testing)
		return;
	if ([[emailField stringValue] rangeOfString: @"@"].location == NSNotFound) {
		[message setStringValue: NSLocalizedString(@"Enter your email address.", nil)];
		return;
	}
	/* servers still guessed: look them up first, then sign in */
	NSString *domain = [MailAutoconfig domainOfEmail: [emailField stringValue]];
	if ([self showsGuessedServers] && ![domain isEqualToString: lookedUpDomain]) {
		signInAfterLookup = YES;
		[self setBusy: YES];
		[NSObject cancelPreviousPerformRequestsWithTarget: self selector: @selector(lookUpServers) object: nil];
		[self lookUpServers];
		[message setTextColor: [NSColor colorWithCalibratedWhite: 0.35 alpha: 1]];
		[message setStringValue: [NSString stringWithFormat: NSLocalizedString(@"Looking up the mail servers of %@…", nil), domain]];
		return;
	}
	MailAuth auth = (MailAuth)[authPopup indexOfSelectedItem];
	if (auth == MailAuthPassword && [[passField stringValue] length] == 0) {
		[message setStringValue: NSLocalizedString(@"Enter your password.", nil)];
		return;
	}
	if ([MailOAuth missingClientMessage: auth]) {
		[self updateAuth];
		return;
	}
	if (auth == MailAuthPassword && [self isGoogle]) {
		NSString *problem = [MailAccount gmailAppPasswordProblem:
		    [MailAccount password: [passField stringValue] forEmail: [emailField stringValue] imapHost: [imapHost stringValue]]];
		if (problem != nil) {
			[message setTextColor: [NSColor colorWithCalibratedRed: 0.75 green: 0.1 blue: 0.1 alpha: 1]];
			[message setStringValue: problem];
			return;
		}
	}
	MailAccount *a = [[self accountFromFields] retain];
	BOOL needSignIn = [a usesOAuth] && [[a refreshToken] length] == 0;
	[message setTextColor: [NSColor colorWithCalibratedWhite: 0.35 alpha: 1]];
	[message setStringValue: needSignIn ? [NSString stringWithFormat: NSLocalizedString(@"Starting the %@ sign-in…", nil), [MailOAuth providerName: auth]]
	                                    : [NSString stringWithFormat: NSLocalizedString(@"Connecting to %@…", nil), [a imapHost]]];
	[self setBusy: YES];
	if (cancelPipe[0] < 0 && pipe(cancelPipe) == 0) {
		fcntl(cancelPipe[0], F_SETFL, O_NONBLOCK);
		fcntl(cancelPipe[1], F_SETFL, O_NONBLOCK);
	}
	char junk[16];
	while (cancelPipe[0] >= 0 && read(cancelPipe[0], junk, sizeof(junk)) > 0)	/* an earlier Cancel */
		;
	int cfd = cancelPipe[0];
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
		NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
		MailIMAP *imap = [[MailIMAP alloc] initWithAccount: a];
		NSString *err = nil;
		BOOL ok = YES;
		if (needSignIn)
			ok = [MailOAuth signIn: a prompt: ^(NSString *msg, NSString *url, NSString *code) {
				[message setStringValue: msg];
				/* Google's page, or Microsoft's code page, in the browser */
				if (url != nil)
					[[NSWorkspace sharedWorkspace] openURL: [NSURL URLWithString: url]];
			} cancelFd: cfd error: &err];
		if (ok)
			MailRunOnMain(^{ [message setStringValue: [NSString stringWithFormat: NSLocalizedString(@"Connecting to %@…", nil), [a imapHost]]]; });
		ok = ok && [imap connect: &err];
		[imap disconnect];
		[imap release];
		[err retain];
		MailRunOnMain(^{
			[self setBusy: NO];
			if (ok) {
				ASSIGN(result, a);
				[self finish];
			} else {
				[message setTextColor: [NSColor colorWithCalibratedRed: 0.75 green: 0.1 blue: 0.1 alpha: 1]];
				NSString *advice = [a auth] == MailAuthPassword && [MailAccount isGoogleHosted: [a email] imapHost: [a imapHost]]
				    ? [MailAccount gmailAdviceForError: err] : nil;
				[message setStringValue: advice ? advice : (err ? err : NSLocalizedString(@"Cannot sign in.", nil))];
			}
			[err release];
			[a release];
		});
		[pool release];
	});
}

/* the close button is Cancel */
- (BOOL) windowShouldClose: (id)w
{
	[self cancel: w];
	return NO;
}

- (void) cancel: (id)sender
{
	if (signInAfterLookup) {	/* the lookup goes on, but nothing signs in after it */
		signInAfterLookup = NO;
		[self setBusy: NO];
		[message setStringValue: @""];
		return;
	}
	if (testing) {	/* stops a sign-in waiting for the browser or the code */
		if (cancelPipe[1] >= 0)
			(void)write(cancelPipe[1], "c", 1);
		return;
	}
	DESTROY(result);
	[self finish];
}

static MailAccountPanel *open_panel;	/* one at a time; it keeps itself alive while open */

/* the panel goes and the caller hears the result (nil: cancelled) */
- (void) finish
{
	void (^done)(MailAccount *) = [completion autorelease];
	completion = nil;
	[panel orderOut: nil];
	if (done)
		done(result);
	if (open_panel == self) {
		open_panel = nil;
		[self autorelease];
	}
}

/* Not modal: on this desktop a panel run with -runModalForWindow: was never painted (QEMU, 2026-11-08), while the
 * same panel shown normally is. */
+ (void) showForAccount: (MailAccount *)existing completion: (void (^)(MailAccount *a))done
{
	if (open_panel != nil) {
		[open_panel->panel makeKeyAndOrderFront: nil];
		return;
	}
	MailAccountPanel *p = [[MailAccountPanel alloc] init];
	open_panel = p;
	p->completion = [done copy];
	ASSIGN(p->existing, existing);
	if (existing != nil) {
		[p->authPopup selectItemAtIndex: [existing auth]];
		p->authChosen = YES;
		[p->nameField setStringValue: [existing fullName] ? [existing fullName] : @""];
		[p->emailField setStringValue: [existing email]];
		[p->passField setStringValue: [existing password] ? [existing password] : @""];
		[p fillFrom: existing];
		[p->sigView setString: [existing signature] ? [existing signature] : @""];
		[p->aliasField setStringValue: [[existing aliases] componentsJoinedByString: @", "]];
		[p->emailField setEditable: NO];	/* the address names the account's files */
		[p updateAuth];
	} else {
		[p->nameField setStringValue: NSFullUserName() ? NSFullUserName() : @""];
		[p->imapSec selectItemAtIndex: 0];
		[p->smtpSec selectItemAtIndex: 0];
	}
	[NSApp activateIgnoringOtherApps: YES];
	[p->panel makeKeyAndOrderFront: nil];
	redisplay_soon(p->panel);
	[p->panel makeFirstResponder: existing ? (NSView *)p->passField : (NSView *)p->emailField];
}

@end

/* ---- Mail > Accounts… ---- */

@implementation MailAccountsWindow

- (id) initWithOwner: (id)o
{
	if ((self = [super init]) == nil)
		return nil;
	owner = o;
	panel = [[NSPanel alloc] initWithContentRect: centered(460, 300)	/* a panel: see the account panel */
	    styleMask: NSTitledWindowMask | NSClosableWindowMask | NSResizableWindowMask backing: NSBackingStoreBuffered defer: NO];
	[panel setHidesOnDeactivate: NO];
	[panel setTitle: NSLocalizedString(@"Accounts", nil)];
	[panel setReleasedWhenClosed: NO];
	[panel setMinSize: NSMakeSize(360, 200)];
	/* the accounts above, Add, Edit and Remove under them, as the rules list has them */
	const CGFloat W = 560, H = 300, side = METRICS_CONTENT_SIDE_MARGIN, by = METRICS_CONTENT_BOTTOM_MARGIN;
	const CGFloat listY = by + METRICS_BUTTON_HEIGHT + METRICS_SPACE_12;
	[panel setContentSize: NSMakeSize(W, H)];
	NSView *v = [panel contentView];
	NSScrollView *sv = [[[NSScrollView alloc] initWithFrame: NSMakeRect(side, listY, W - 2 * side,
	    H - METRICS_CONTENT_TOP_MARGIN - listY)] autorelease];
	[sv setHasVerticalScroller: YES];
	[sv setBorderType: NSBezelBorder];
	[sv setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
	table = [[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, [sv contentSize].width, [sv contentSize].height)];
	NSTableColumn *c1 = [[[NSTableColumn alloc] initWithIdentifier: @"email"] autorelease];
	[[c1 headerCell] setStringValue: NSLocalizedString(@"Account", nil)];
	[c1 setWidth: [sv contentSize].width - 160];
	[c1 setEditable: NO];
	NSTableColumn *c2 = [[[NSTableColumn alloc] initWithIdentifier: @"auth"] autorelease];
	[[c2 headerCell] setStringValue: NSLocalizedString(@"Signs in with", nil)];
	[c2 setWidth: 150];
	[c2 setEditable: NO];
	[table addTableColumn: c1];
	[table addTableColumn: c2];
	[table setRowHeight: 22];
	[table setDataSource: (id)self];
	[table setDelegate: (id)self];
	[table setTarget: self];
	[table setDoubleAction: @selector(edit:)];
	[sv setDocumentView: table];
	[v addSubview: sv];
	NSButton *add = MailPushButton(NSLocalizedString(@"Add…", nil), self, @selector(add:));
	NSButton *edit = MailPushButton(NSLocalizedString(@"Edit…", nil), self, @selector(edit:));
	NSButton *remove = MailPushButton(NSLocalizedString(@"Remove…", nil), self, @selector(remove:));
	NSButton *btns[3] = { add, edit, remove };
	CGFloat x = side;
	unsigned i;
	for (i = 0; i < 3; i++) {
		[btns[i] setFrameOrigin: NSMakePoint(x, by)];
		[v addSubview: btns[i]];
		x += NSWidth([btns[i] frame]) + METRICS_BUTTON_HORIZ_INTERSPACE;
	}
	editButton = [edit retain];
	removeButton = [remove retain];
	[self reload];
	return self;
}

- (void) dealloc
{
	[panel release]; [table release]; [editButton release]; [removeButton release]; [paneView release];
	[super dealloc];
}

- (void) show
{
	[self reload];
	[NSApp activateIgnoringOtherApps: YES];
	[panel makeKeyAndOrderFront: nil];
	redisplay_soon(panel);
}

/* The list moves into Preferences: the panel gives up its content, once. */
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
	[table reloadData];
	if ([table selectedRow] < 0 && [[owner accounts] count] > 0)
		[table selectRowIndexes: [NSIndexSet indexSetWithIndex: 0] byExtendingSelection: NO];
	[self tableViewSelectionDidChange: nil];
}

- (NSInteger) numberOfRowsInTableView: (NSTableView *)t
{
	return (NSInteger)[[owner accounts] count];
}

- (id) tableView: (NSTableView *)t objectValueForTableColumn: (NSTableColumn *)c row: (NSInteger)r
{
	NSArray *a = [owner accounts];
	if (r < 0 || r >= (NSInteger)[a count])
		return nil;
	MailAccount *acc = [a objectAtIndex: r];
	if ([[c identifier] isEqual: @"email"])
		return [acc email];
	if (![acc usesOAuth])
		return NSLocalizedString(@"Password", nil);
	return [NSString stringWithFormat: @"%@%@", [MailOAuth providerName: [acc auth]],
	    [[acc refreshToken] length] ? @"" : NSLocalizedString(@" (sign in again)", nil)];
}

- (void) tableViewSelectionDidChange: (NSNotification *)n
{
	BOOL any = [table selectedRow] >= 0;
	[editButton setEnabled: any];
	[removeButton setEnabled: any];
}

- (void) add: (id)sender { [owner addAccount: sender]; [self reload]; }

- (void) edit: (id)sender
{
	NSInteger r = [table selectedRow];
	if (r >= 0)
		[owner editAccountAtIndex: (NSUInteger)r];
	[self reload];
}

- (void) remove: (id)sender
{
	NSInteger r = [table selectedRow];
	if (r >= 0)
		[owner removeAccountAtIndex: (NSUInteger)r];
	[table deselectAll: nil];
	[self reload];
}

@end
