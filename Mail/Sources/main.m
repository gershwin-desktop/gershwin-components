/*
 * Mail: a small IMAP mail application, on libetpan, SQLite and OpenSSL. See README.md.
 *
 *   Mail [mailto:address]
 *
 * Defaults: most are set in Mail > Preferences (MailPreferences.h). MailDebug (YES logs the IMAP and SMTP
 * conversation, passwords left out; also MAILAPP_DEBUG=1) is not.
 */
#import <AppKit/AppKit.h>
#include <signal.h>
#include <stdlib.h>
#include <unistd.h>
#import "MailAccount.h"
#import "MailAccountPanel.h"
#import "MailRulesWindow.h"
#import "MailPreferences.h"
#import "MailOutbox.h"
#import "MailSnooze.h"
#import "MailCompose.h"
#import "MailSession.h"
#import "MailStore.h"
#import "MailRules.h"
#import "MailWindow.h"
#import "MailMessageWindow.h"
#import "MailActivityWindow.h"
#import "MailAlert.h"
#import "MailConnectionDoctor.h"
#import "MailPreviousRecipients.h"
#import "MailAddressPanel.h"
#import "MailContacts.h"
#import <AddressBook/AddressBook.h>
#import "MailSubscriptions.h"
#import "MailSort.h"
#import "MailUtil.h"

/* Exceptions raised inside the event loop are reported through an NSAlert that this theme suppresses when the text
 * is empty. Log them instead. */
@interface MailApplication : NSApplication
@end

/* "NSTextView editing <field at y>" for a field editor, else the class */
static NSString *
responder_name(id r)
{
	if ([r isKindOfClass: [NSTextView class]] && [r isFieldEditor] && [r delegate] != nil)
		return [NSString stringWithFormat: @"field editor of %@ at y=%.0f", [[r delegate] class], NSMinY([[r delegate] frame])];
	return NSStringFromClass([r class]);
}

@implementation MailApplication
- (void) sendEvent: (NSEvent *)e
{
	if ([e type] == NSApplicationDefined && [e subtype] == MAILAPP_WAKE_SUBTYPE) {
		MailWakeEventHandled();
		return;
	}
	BOOL log = MailDebug() && ([e type] == NSLeftMouseDown || [e type] == NSLeftMouseUp || [e type] == NSKeyDown);
	if (log) {
		NSString *chars = [e type] == NSKeyDown ? [e charactersIgnoringModifiers] : @"";
		NSLog(@"Mail: event %d '%@' (0x%x) window %ld, first responder %@", (int)[e type],
		    [chars length] && [chars characterAtIndex: 0] >= 32 ? chars : @"", [chars length] ? [chars characterAtIndex: 0] : 0,
		    (long)[e windowNumber], responder_name([[self keyWindow] firstResponder]));
	}
	[super sendEvent: e];
	if (log)
		NSLog(@"Mail: handled; first responder %@", responder_name([[self keyWindow] firstResponder]));
}

- (void) reportException: (NSException *)e
{
	NSLog(@"Mail exception %@: %@ %@", [e name], [e reason], [e userInfo]);
}
@end

@interface MailApp : NSObject <MailAccountsOwner>
{
	NSMutableArray *accounts;
	NSMutableArray *sessions;
	MailWindow *viewer;
	MailAccountsWindow *accountsWindow;
	MailRulesWindow *rulesWindow;
	MailPreferences *preferences;
	MailActivityWindow *activity;
	MailErrorAlerts *errorAlerts;
	MailConnectionDoctor *doctor;
	MailPreviousRecipients *recipients;
	MailAddressPanel *addressPanel;
	MailSubscriptions *subscriptions;
}
@end

static NSMenuItem *
add_item(NSMenu *m, NSString *title, SEL action, NSString *key, id target)
{
	NSMenuItem *i = (NSMenuItem *)[m addItemWithTitle: title action: action keyEquivalent: key ? key : @""];
	[i setTarget: target];
	/* An uppercase letter is typed with Shift.  The menu matches it by the
	 * letter alone, but draws the Shift symbol only from the mask, so the
	 * mask says it too, or Reply All would read like Reply. */
	if ([key length] == 1 && [key characterAtIndex: 0] >= 'A' && [key characterAtIndex: 0] <= 'Z') {
		[i setKeyEquivalentModifierMask: NSCommandKeyMask | NSShiftKeyMask];
	}
	return i;
}

static NSString *
mailto_argument(void)
{
	NSArray *args = [[NSProcessInfo processInfo] arguments];
	NSUInteger i;
	for (i = 1; i < [args count]; i++) {
		NSString *a = [args objectAtIndex: i];
		if ([a hasPrefix: @"-"] && [a length] > 1) {
			i++;	/* a default and its value */
			continue;
		}
		if ([[a lowercaseString] hasPrefix: @"mailto:"])
			return a;
	}
	return nil;
}

/* MAILAPP_DEBUG=1: a heartbeat on the main thread's run loop and a watchdog thread that logs when it stops, with the
 * run-loop mode it was last seen in (a stuck main thread, or one inside a tracking loop) */
static volatile double heartbeat;
static NSString *volatile heartbeatMode;

@interface MailWatchdog : NSObject
@end
@implementation MailWatchdog
- (void) beat: (NSTimer *)t
{
	heartbeat = [NSDate timeIntervalSinceReferenceDate];
	heartbeatMode = [[NSRunLoop currentRunLoop] currentMode];
}
- (void) watch: (id)unused
{
	/* every stall of the window longer than 150 ms, with its length once it is over (a hang never ends: it is
	 * reported each 5 s while it lasts) */
	double stallStart = 0, lastHangReport = 0;
	for (;;) {
		NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
		double now, age;
		[NSThread sleepForTimeInterval: 0.02];
		now = [NSDate timeIntervalSinceReferenceDate];
		age = now - heartbeat;
		if (heartbeat > 0 && age > 0.15 && stallStart == 0) {
			stallStart = heartbeat;
		} else if (stallStart != 0 && age <= 0.15) {
			NSLog(@"Mail watchdog: the window did not answer for %.0f ms (in %@)", (heartbeat - stallStart) * 1000.0 - 50.0,
			    heartbeatMode);
			stallStart = 0;
		}
		if (stallStart != 0 && now - stallStart > 5 && now - lastHangReport > 5) {
			NSLog(@"Mail watchdog: main run loop silent for %.0f s, last in %@", now - stallStart, heartbeatMode);
			lastHangReport = now;
		}
		[pool release];
	}
}
+ (void) start
{
	MailWatchdog *w = [[MailWatchdog alloc] init];
	NSTimer *t = [NSTimer timerWithTimeInterval: 0.05 target: w selector: @selector(beat:) userInfo: nil repeats: YES];
	NSRunLoop *rl = [NSRunLoop currentRunLoop];
	[rl addTimer: t forMode: NSDefaultRunLoopMode];
	[rl addTimer: t forMode: NSEventTrackingRunLoopMode];
	[rl addTimer: t forMode: NSModalPanelRunLoopMode];
	[NSThread detachNewThreadSelector: @selector(watch:) toTarget: w withObject: nil];
}
@end

@implementation MailApp

/* one session per account, in the accounts' order: a session whose account object is still in the list keeps running
 * (an edited account is a new object: its session is restarted), the others stop */
- (void) startSessions
{
	NSMutableArray *next = [NSMutableArray array];
	NSEnumerator *e = [accounts objectEnumerator];
	MailAccount *a;
	while ((a = [e nextObject]) != nil) {
		MailSession *found = nil, *s;
		NSEnumerator *se = [sessions objectEnumerator];
		while ((s = [se nextObject]) != nil)
			if ([s account] == a)
				found = s;
		if (found == nil) {
			found = [[[MailSession alloc] initWithAccount: a] autorelease];
			[found start];
		}
		[next addObject: found];
	}
	e = [sessions objectEnumerator];
	MailSession *old;
	while ((old = [e nextObject]) != nil)
		if (![next containsObject: old])
			[old stop];
	[sessions setArray: next];
	if (viewer == nil)
		viewer = [[MailWindow alloc] initWithSessions: sessions];
	else
		[viewer setSessions: [NSArray arrayWithArray: sessions]];
	[accountsWindow reload];
	[activity setSessions: [NSArray arrayWithArray: sessions]];
	if (errorAlerts == nil) {
		errorAlerts = [[MailErrorAlerts alloc] init];
	}
	[errorAlerts setSessions: [NSArray arrayWithArray: sessions]];
	[doctor setSessions: [NSArray arrayWithArray: sessions]];
	[recipients setSessions: [NSArray arrayWithArray: sessions]];
	[subscriptions setSessions: [NSArray arrayWithArray: sessions]];
	MailUpdateDockBadge();
}

- (NSArray *) accounts { return accounts; }

- (void) saveAccounts
{
	if (![MailAccount saveAccounts: accounts])
		NSRunAlertPanel(NSLocalizedString(@"Cannot Save the Accounts", nil), NSLocalizedString(@"The account settings could not be written to %@.", nil),
		    @"OK", nil, nil, MailSupportDirectory());
}

/* a refresh brought a new OAuth refresh token (MailOAuth) */
- (void) accountChanged: (NSNotification *)n
{
	[self saveAccounts];
}

- (void) addAccount: (id)sender
{
	[MailAccountPanel showForAccount: nil completion: ^(MailAccount *a) {
		if (a != nil)
			[self addOrReplaceAccount: a];
	}];
}

- (void) addOrReplaceAccount: (MailAccount *)a
{
	NSUInteger i;
	for (i = 0; i < [accounts count]; i++)
		if ([[[accounts objectAtIndex: i] identifier] isEqualToString: [a identifier]]) {
			[accounts replaceObjectAtIndex: i withObject: a];	/* the same address again: its settings are replaced */
			break;
		}
	if (i == [accounts count])
		[accounts addObject: a];
	[self saveAccounts];
	[self startSessions];
}

- (MailPreferences *) preferences
{
	if (preferences == nil) {
		preferences = [[MailPreferences alloc] initWithOwner: self];
		[[NSNotificationCenter defaultCenter] addObserver: self selector: @selector(preferencesChanged:)
		    name: MailPreferencesChanged object: preferences];
	}
	return preferences;
}

/* Format > Bigger or Smaller where no text takes it (the list, a message): the text of messages. The font manager
 * says which by the font it makes of one. */
- (void) changeFont: (id)sender
{
	CGFloat now = [MailMessageFont() pointSize];
	CGFloat want = [[sender convertFont: MailMessageFont()] pointSize];
	if (want != now) {
		[[self preferences] stepMessageTextSize: want > now ? 1 : -1];
	}
}

- (void) showPreferences: (id)sender
{
	[[self preferences] showLastPane];
}

- (void) showAccounts: (id)sender
{
	[[self preferences] showPane: MailPrefsAccounts];
}

- (void) showRules: (id)sender
{
	[[self preferences] showPane: MailPrefsRules];
}

- (NSView *) accountsPaneView
{
	if (accountsWindow == nil)
		accountsWindow = [[MailAccountsWindow alloc] initWithOwner: self];
	return [accountsWindow paneView];
}

- (NSView *) rulesPaneView
{
	if (rulesWindow == nil)
		rulesWindow = [[MailRulesWindow alloc] initWithAccounts: accounts];
	return [rulesWindow paneView];
}

- (void) preparePane: (NSString *)pane
{
	if ([pane isEqualToString: MailPrefsAccounts]) {
		[accountsWindow reload];
	} else if ([pane isEqualToString: MailPrefsRules]) {
		[rulesWindow setAccounts: accounts];
		[rulesWindow reload];
	}
}

/* a choice in Preferences that the open windows or the sessions show at once */
- (void) preferencesChanged: (NSNotification *)n
{
	NSString *key = [[n userInfo] objectForKey: @"Key"];
	if ([key isEqualToString: @"MailCheckInterval"]) {
		[sessions makeObjectsPerformSelector: @selector(restartCheckTimer)];
	} else {
		[viewer preferenceChanged: key];
	}
}

- (void) editAccountAtIndex: (NSUInteger)i
{
	if (i >= [accounts count])
		return;
	MailAccount *old = [accounts objectAtIndex: i];
	[MailAccountPanel showForAccount: old completion: ^(MailAccount *a) {
		NSUInteger at = [accounts indexOfObjectIdenticalTo: old];
		if (a == nil || at == NSNotFound)	/* cancelled, or removed meanwhile */
			return;
		[accounts replaceObjectAtIndex: at withObject: a];
		[self saveAccounts];
		[self startSessions];
	}];
}

- (void) removeAccountAtIndex: (NSUInteger)i
{
	if (i >= [accounts count])
		return;
	MailAccount *a = [accounts objectAtIndex: i];
	if (NSRunAlertPanel(NSLocalizedString(@"Remove Account?", nil), NSLocalizedString(@"Remove %@ from Mail? Its downloaded mail is deleted from this computer; nothing changes on the server.", nil), NSLocalizedString(@"Remove", nil), NSLocalizedString(@"Cancel", nil), nil, [a email]) != NSAlertDefaultReturn) {
		return;
	}
	[a retain];
	[accounts removeObjectAtIndex: i];
	[self startSessions];	/* its session stops before its files go */
	[[MailStore sharedStore] removeAccount: [a identifier]];
	[a release];
	[self saveAccounts];
	[viewer setSessions: [NSArray arrayWithArray: sessions]];
}

- (void) showActivity: (id)sender
{
	if (activity == nil) {
		activity = [[MailActivityWindow alloc] init];
	}
	[activity setSessions: [NSArray arrayWithArray: sessions]];
	[activity show];
}

- (void) showConnectionDoctor: (id)sender
{
	if (doctor == nil) {
		doctor = [[MailConnectionDoctor alloc] init];
	}
	[doctor setSessions: [NSArray arrayWithArray: sessions]];
	[doctor show];
}

- (void) showPreviousRecipients: (id)sender
{
	if (recipients == nil) {
		recipients = [[MailPreviousRecipients alloc] init];
	}
	[recipients setSessions: [NSArray arrayWithArray: sessions]];
	[recipients show];
}

/* Window > Address Panel: the desktop's address book, to write to its people */
- (void) showAddressPanel: (id)sender
{
	if (addressPanel == nil) {
		addressPanel = [[MailAddressPanel alloc] init];
	}
	[addressPanel setSessions: [NSArray arrayWithArray: sessions]];
	[addressPanel show];
}

/* Message > Add Sender to Address Book: a card for the chosen message's sender, unless there is one */
- (void) addSenderToAddressBook: (id)sender
{
	MailMessageInfo *m = [viewer selectedMessage];
	if (m == nil || MailContactAdd([ABAddressBook sharedAddressBook], [m fromName], [m fromAddr], NULL) == nil) {
		NSBeep();
	}
}

/* Mailbox > Subscriptions, for the account being looked at */
- (void) showSubscriptions: (id)sender
{
	if (subscriptions == nil) {
		subscriptions = [[MailSubscriptions alloc] init];
	}
	[subscriptions setSessions: [NSArray arrayWithArray: sessions]];
	NSUInteger i = [sessions indexOfObjectIdenticalTo: [viewer currentSession]];
	[subscriptions showAccount: i == NSNotFound ? 0 : i];
}

- (void) showViewer: (id)sender
{
	[[viewer window] makeKeyAndOrderFront: nil];
}

- (void) showAbout: (id)sender
{
	NSDictionary *opts = [NSDictionary dictionaryWithObjectsAndKeys:
	    NSLocalizedString(@"Mail", nil), @"ApplicationName",
	    NSLocalizedString(@"Reads and sends your mail.", nil), @"ApplicationDescription",
	    @"0.10", @"ApplicationRelease",
	    [NSArray arrayWithObjects: NSLocalizedString(@"Anurodh Pokharel", nil), NSLocalizedString(@"Simon Peter", nil), nil], NSLocalizedString(@"Authors", nil),
	    NSLocalizedString(@"Copyright (c) 2026 Anurodh Pokharel and Simon Peter. MIT license.", nil), NSLocalizedString(@"Copyright", nil),
	    NSLocalizedString(@"Adopted from Mail2. Uses libetpan (BSD), SQLite (public domain) and OpenSSL. Icons from Lucide (ISC).", nil),
	    @"CopyrightDescription", nil];
	[NSApp orderFrontStandardAboutPanelWithOptions: opts];
}

/* the viewer's actions, from the menus */
- (void) getMail: (id)s { [viewer getMail: s]; }
- (void) compose: (id)s { [viewer compose: s]; }
/* what is done to one message goes to the message window in front, when there is one, else to the viewer's selection */
- (id) messageTarget
{
	MailMessageWindow *w = [MailMessageWindow keyMessageWindow];
	return w ? (id)w : (id)viewer;
}

- (void) reply: (id)s { [[self messageTarget] reply: s]; }
- (void) replyAll: (id)s { [[self messageTarget] replyAll: s]; }
- (void) forward: (id)s { [[self messageTarget] forward: s]; }
- (void) forwardAsAttachment: (id)s { [[self messageTarget] forwardAsAttachment: s]; }
- (void) redirect: (id)s { [[self messageTarget] redirect: s]; }
- (void) archive: (id)s { [[self messageTarget] archive: s]; }
- (void) deleteMessages: (id)s { [[self messageTarget] deleteMessages: s]; }
- (void) toggleFlag: (id)s { [viewer toggleFlag: s]; }
- (void) toggleRead: (id)s { [viewer toggleRead: s]; }
- (void) getOlderMessages: (id)s { [viewer getOlderMessages: s]; }
- (void) focusSearch: (id)s { [viewer focusSearch: s]; }
- (void) toggleConversations: (id)s { [viewer toggleConversations: s]; }
- (void) editDraft: (id)s { [viewer editDraft: s]; }
- (void) sendAgain: (id)s { [viewer sendAgain: s]; }
- (void) moveTo: (id)s { [viewer moveTo: s]; }
- (void) moveAgain: (id)s { [viewer moveAgain: s]; }
- (void) applyRules: (id)s { [viewer applyRules: s]; }

/* Message > Make Rule from Sender: the Rules pane, and the editor for a rule on the chosen message's sender */
- (void) makeRuleFromSender: (id)sender
{
	MailMessageInfo *m = [viewer selectedMessage];
	MailRule *r = m ? [MailRule ruleFromSenderOf: m account: [[[viewer sessionForMessage: m] account] identifier]] : nil;
	if (r == nil) {
		NSBeep();
		return;
	}
	[self showRules: sender];
	[rulesWindow setAccounts: accounts];
	[rulesWindow addRuleLike: r];
}
- (void) showSource: (id)s { [viewer showSource: s]; }
- (void) sendNow: (id)s { [viewer sendNow: s]; }
- (void) saveSearch: (id)s { [viewer saveSearch: s]; }
- (void) newSmartMailbox: (id)s { [viewer newSmartMailbox: s]; }
- (void) useMailboxFor: (id)s { [viewer useMailboxFor: s]; }
- (void) editSmartMailbox: (id)s { [viewer editSmartMailbox: s]; }
- (void) toggleMute: (id)s { [viewer toggleMute: s]; }
- (void) setMessageColor: (id)s { [viewer setMessageColor: s]; }
- (void) removeAttachments: (id)s { [viewer removeAttachments: s]; }
/* the address menu of a message's header */
- (void) newMessageToAddress: (id)s { [viewer newMessageTo: [s representedObject]]; }
- (void) searchForAddress: (id)s { [viewer searchForAddress: s]; }
- (void) snooze: (id)s { [viewer snooze: s]; }
- (void) labelAs: (id)s { [viewer labelAs: s]; }
- (void) stopReminding: (id)s { [viewer stopReminding: s]; }
- (void) toggleBlock: (id)s { [viewer toggleBlock: s]; }
- (void) useClassicLayout: (id)s { [viewer useClassicLayout: s]; }
- (void) useWidescreenLayout: (id)s { [viewer useWidescreenLayout: s]; }
- (void) toggleMailboxes: (id)s { [viewer toggleMailboxes: s]; }
- (void) sortBy: (id)s { [viewer sortBy: s]; }
- (void) sortOrder: (id)s { [viewer sortOrder: s]; }
- (void) toggleColumn: (id)s { [viewer toggleColumn: s]; }

- (void) toggleAllHeaders: (id)s
{
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	[d setBool: ![d boolForKey: @"MailShowAllHeaders"] forKey: @"MailShowAllHeaders"];
	[viewer preferenceChanged: @"MailShowAllHeaders"];
}
- (void) goToMailbox: (id)s { [viewer goToMailbox: s]; }
- (void) openMessage: (id)s { [viewer openMessage: s]; }
- (void) printMessage: (id)s { [[self messageTarget] printMessage: s]; }
- (void) saveMessageAs: (id)s { [[self messageTarget] saveMessageAs: s]; }
- (void) saveAttachments: (id)s { [[self messageTarget] saveAttachments: s]; }

- (void) markJunk: (id)s { [[self messageTarget] markJunk: s]; }
- (void) markAllRead: (id)s { [viewer markAllRead: s]; }
- (void) eraseDeletedItems: (id)s { [viewer eraseDeletedItems: s]; }
- (void) eraseJunkMail: (id)s { [viewer eraseJunkMail: s]; }
- (void) exportMailbox: (id)s { [viewer exportMailbox: s]; }
- (void) rebuildMailbox: (id)s { [viewer rebuildMailbox: s]; }
- (void) newMailbox: (id)s { [viewer newMailbox: s]; }
- (void) importMailboxes: (id)s { [viewer importMailboxes: s]; }
- (void) renameMailbox: (id)s { [viewer renameMailbox: s]; }
- (void) deleteMailbox: (id)s { [viewer deleteMailbox: s]; }

- (void) toggleIncludeAttachments: (id)sender
{
	NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
	[ud setBool: ![ud boolForKey: @"MailIncludeAttachmentsInReply"] forKey: @"MailIncludeAttachmentsInReply"];
}

- (BOOL) validateMenuItem: (NSMenuItem *)i
{
	SEL a = [i action];
	if (a == @selector(toggleIncludeAttachments:)) {
		[i setState: [[NSUserDefaults standardUserDefaults] boolForKey: @"MailIncludeAttachmentsInReply"] ? NSOnState : NSOffState];
		return YES;
	}
	/* in a message being written these would act on the message chosen in the viewer behind it */
	if ([[[NSApp keyWindow] delegate] isKindOfClass: [MailCompose class]] && (a == @selector(reply:) ||
	    a == @selector(replyAll:) || a == @selector(forward:) || a == @selector(forwardAsAttachment:) ||
	    a == @selector(redirect:) || a == @selector(archive:) || a == @selector(deleteMessages:) ||
	    a == @selector(markJunk:) || a == @selector(openMessage:) || a == @selector(saveMessageAs:) ||
	    a == @selector(saveAttachments:) || a == @selector(toggleRead:) || a == @selector(toggleFlag:) ||
	    a == @selector(setMessageColor:) || a == @selector(moveTo:) || a == @selector(moveAgain:) ||
	    a == @selector(labelAs:) || a == @selector(applyRules:) || a == @selector(removeAttachments:) ||
	    a == @selector(snooze:) || a == @selector(stopReminding:) || a == @selector(toggleMute:) ||
	    a == @selector(toggleBlock:) || a == @selector(makeRuleFromSender:) ||
	    a == @selector(addSenderToAddressBook:))) {
		return NO;
	}
	if (a == @selector(addSenderToAddressBook:)) {
		return [[[viewer selectedMessage] fromAddr] length] > 0;
	}
	MailMessageWindow *mw = [MailMessageWindow keyMessageWindow];

	if (mw != nil && (a == @selector(reply:) || a == @selector(replyAll:) || a == @selector(forward:) ||
	    a == @selector(forwardAsAttachment:) || a == @selector(redirect:) || a == @selector(archive:) || a == @selector(deleteMessages:) || a == @selector(markJunk:) ||
	    a == @selector(printMessage:) || a == @selector(saveMessageAs:) || a == @selector(saveAttachments:))) {
		if (a == @selector(markJunk:))
			[i setTitle: [[mw mailboxSpecial] isEqualToString: @"junk"] ? NSLocalizedString(@"Not Junk", nil) : NSLocalizedString(@"Mark as Junk", nil)];
		return [mw validateAction: a];
	}

	if ((a == @selector(toggleRead:) || a == @selector(toggleFlag:) || a == @selector(toggleMute:) || a == @selector(setMessageColor:) || a == @selector(removeAttachments:) || a == @selector(toggleBlock:) || a == @selector(snooze:) || a == @selector(labelAs:) ||
	    a == @selector(makeRuleFromSender:) || a == @selector(moveAgain:) || a == @selector(markJunk:) || a == @selector(useMailboxFor:)) && viewer != nil)
		return [viewer validateMenuItem: i];
	if (a == @selector(toggleConversations:)) {
		[i setState: [MailWindow organizesByConversation] ? NSOnState : NSOffState];
		return YES;
	}
	if (a == @selector(useClassicLayout:) || a == @selector(useWidescreenLayout:)) {
		[i setState: ([viewer usesClassicLayout] == (a == @selector(useClassicLayout:))) ? NSOnState : NSOffState];
		return viewer != nil;
	}
	if (a == @selector(toggleMailboxes:)) {
		[i setTitle: [viewer mailboxesHidden] ? NSLocalizedString(@"Show Mailboxes", nil) : NSLocalizedString(@"Hide Mailboxes", nil)];
		return viewer != nil;
	}
	if (a == @selector(toggleAllHeaders:)) {
		[i setState: [[NSUserDefaults standardUserDefaults] boolForKey: @"MailShowAllHeaders"] ? NSOnState : NSOffState];
		return viewer != nil;
	}
	if (a == @selector(toggleColumn:)) {
		[i setState: [MailWindow showsColumn: [i representedObject]] ? NSOnState : NSOffState];
		return viewer != nil && [viewer usesClassicLayout];
	}
	if (a == @selector(sortOrder:)) {
		[i setState: viewer != nil && ([i tag] == 1) == [viewer sortAscending] ? NSOnState : NSOffState];
		return viewer != nil;
	}
	if (a == @selector(sortBy:)) {
		[i setState: [[i representedObject] isEqual: [viewer sortKey]] ? NSOnState : NSOffState];
		return viewer != nil;
	}
	if (a == @selector(focusSearch:))
		return viewer != nil;
	if ([viewer respondsToSelector: a] && a != @selector(window))
		return [viewer validateAction: a];
	return YES;
}

/* a menu item with Command and other modifiers */
static NSMenuItem *
add_item_mods(NSMenu *m, NSString *title, SEL action, NSString *key, unsigned int mods, id target)
{
	NSMenuItem *i = add_item(m, title, action, key, target);
	[i setKeyEquivalentModifierMask: mods];
	return i;
}

static NSMenu *
add_submenu(NSMenu *parent, NSString *title)
{
	NSMenu *m = [[[NSMenu alloc] initWithTitle: title] autorelease];
	[parent setSubmenu: m forItem: add_item(parent, title, NULL, nil, nil)];
	return m;
}

static void
add_separator(NSMenu *m)
{
	[m addItem: [NSMenuItem separatorItem]];
}

/* the menus of a mail reader of the time, in its order; the items of the compose window in front go to the first
 * responder (no target) */
- (void) buildMenus
{
	NSMenu *main = [[[NSMenu alloc] initWithTitle: NSLocalizedString(@"Mail", nil)] autorelease], *m, *sub;
	NSFontManager *fm = [NSFontManager sharedFontManager];
	NSMenuItem *it;
	unsigned k;

	m = add_submenu(main, NSLocalizedString(@"Mail", nil));
	add_item(m, NSLocalizedString(@"About Mail", nil), @selector(showAbout:), nil, self);
	add_separator(m);
	add_item(m, NSLocalizedString(@"Preferences…", nil), @selector(showPreferences:), @",", self);
	add_separator(m);
	add_item(m, NSLocalizedString(@"Accounts…", nil), @selector(showAccounts:), nil, self);
	add_item(m, NSLocalizedString(@"Add Account…", nil), @selector(addAccount:), nil, self);
	add_item(m, NSLocalizedString(@"Rules…", nil), @selector(showRules:), nil, self);
	add_separator(m);
	sub = add_submenu(m, NSLocalizedString(@"Services", nil));
	[NSApp setServicesMenu: sub];
	add_separator(m);
	add_item(m, NSLocalizedString(@"Hide Mail", nil), @selector(hide:), @"h", NSApp);
	add_item_mods(m, NSLocalizedString(@"Hide Others", nil), @selector(hideOtherApplications:), @"h", NSCommandKeyMask | NSAlternateKeyMask, NSApp);
	add_item(m, NSLocalizedString(@"Show All", nil), @selector(unhideAllApplications:), nil, NSApp);
	add_separator(m);
	add_item(m, NSLocalizedString(@"Quit Mail", nil), @selector(terminate:), @"q", NSApp);

	m = add_submenu(main, NSLocalizedString(@"File", nil));
	add_item(m, NSLocalizedString(@"New Message", nil), @selector(compose:), @"n", self);
	add_item(m, NSLocalizedString(@"Open Message", nil), @selector(openMessage:), @"o", self);
	add_item(m, NSLocalizedString(@"Close Window", nil), @selector(performClose:), @"w", nil);
	add_separator(m);
	add_item(m, NSLocalizedString(@"Save", nil), @selector(saveDraft:), @"s", nil);
	add_item(m, NSLocalizedString(@"Save As…", nil), @selector(saveMessageAs:), @"S", self);
	add_item(m, NSLocalizedString(@"Save Attachments…", nil), @selector(saveAttachments:), nil, self);
	add_separator(m);
	add_item(m, NSLocalizedString(@"Attach File…", nil), @selector(attachFile:), @"A", nil);
	add_item(m, NSLocalizedString(@"Send Later…", nil), @selector(sendLater:), nil, nil);
	add_item(m, NSLocalizedString(@"Remind Me If No Reply…", nil), @selector(remindIfNoReply:), nil, nil);
	add_separator(m);
	add_item(m, NSLocalizedString(@"Import Mailboxes…", nil), @selector(importMailboxes:), nil, self);
	add_separator(m);
	/* NSApplication's own: the paper and margins Print uses */
	add_item(m, NSLocalizedString(@"Page Setup…", nil), @selector(runPageLayout:), @"P", nil);
	add_item(m, NSLocalizedString(@"Print…", nil), @selector(printMessage:), @"p", nil);	/* a message being written prints itself */

	m = add_submenu(main, NSLocalizedString(@"Edit", nil));
	add_item(m, NSLocalizedString(@"Undo", nil), @selector(undo:), @"z", nil);
	add_item(m, NSLocalizedString(@"Redo", nil), @selector(redo:), @"Z", nil);
	add_separator(m);
	add_item(m, NSLocalizedString(@"Cut", nil), @selector(cut:), @"x", nil);
	add_item(m, NSLocalizedString(@"Copy", nil), @selector(copy:), @"c", nil);
	add_item(m, NSLocalizedString(@"Paste", nil), @selector(paste:), @"v", nil);
	/* letters match by their case (Shift itself is not compared): v and V keep the two apart */
	add_item_mods(m, NSLocalizedString(@"Paste As Quotation", nil), @selector(pasteAsQuotation:), @"v", NSCommandKeyMask | NSAlternateKeyMask, nil);
	/* the text alone, in the style where it goes: what a rich text body needs from a web page or another document */
	add_item_mods(m, NSLocalizedString(@"Paste and Match Style", nil), @selector(pasteAsPlainText:), @"V",
	    NSCommandKeyMask | NSAlternateKeyMask | NSShiftKeyMask, nil);
	add_item(m, NSLocalizedString(@"Select All", nil), @selector(selectAll:), @"a", nil);
	add_separator(m);
	/* the reply window's, or the application's when none is in front: the choice for the next reply */
	sub = add_submenu(m, NSLocalizedString(@"Attachments", nil));
	add_item(sub, NSLocalizedString(@"Include Original Attachments in Reply", nil), @selector(toggleIncludeAttachments:), nil, nil);
	sub = add_submenu(m, NSLocalizedString(@"Find", nil));
	add_item_mods(sub, NSLocalizedString(@"Mailbox Search", nil), @selector(focusSearch:), @"f", NSCommandKeyMask | NSAlternateKeyMask, self);
	/* in the message's text: the find panel's tags (1 the panel, 2 next, 3 previous, 7 the selection) */
	[add_item(sub, NSLocalizedString(@"Find…", nil), @selector(performFindPanelAction:), @"f", nil) setTag: 1];
	[add_item(sub, NSLocalizedString(@"Find Next", nil), @selector(performFindPanelAction:), @"g", nil) setTag: 2];
	[add_item(sub, NSLocalizedString(@"Find Previous", nil), @selector(performFindPanelAction:), @"G", nil) setTag: 3];
	[add_item(sub, NSLocalizedString(@"Use Selection for Find", nil), @selector(performFindPanelAction:), nil, nil) setTag: 7];
	sub = add_submenu(m, NSLocalizedString(@"Spelling", nil));
	add_item(sub, NSLocalizedString(@"Spelling…", nil), @selector(showGuessPanel:), @":", nil);
	add_item(sub, NSLocalizedString(@"Check Spelling", nil), @selector(checkSpelling:), @";", nil);
	add_item(sub, NSLocalizedString(@"Check Spelling as You Type", nil), @selector(toggleContinuousSpellChecking:), nil, nil);

	m = add_submenu(main, NSLocalizedString(@"View", nil));
	add_item(m, NSLocalizedString(@"Classic Layout", nil), @selector(useClassicLayout:), nil, self);
	add_item(m, NSLocalizedString(@"Widescreen Layout", nil), @selector(useWidescreenLayout:), nil, self);
	add_item(m, NSLocalizedString(@"Hide Mailboxes", nil), @selector(toggleMailboxes:), nil, self);
	add_separator(m);
	{
		/* the list's columns, as a click on a header sorts */
		static const struct { NSString *title; NSString *const *key; } sorts[] = {
			{ GSLocalizedStaticString(@"Date Received", @""), &MailSortDate }, { GSLocalizedStaticString(@"From", @""), &MailSortFrom }, { GSLocalizedStaticString(@"To", @""), &MailSortTo },
			{ GSLocalizedStaticString(@"Subject", @""), &MailSortSubject }, { GSLocalizedStaticString(@"Mailbox", @""), &MailSortMailbox }, { GSLocalizedStaticString(@"Size", @""), &MailSortSize },
			{ GSLocalizedStaticString(@"Flags", @""), &MailSortFlag }, { GSLocalizedStaticString(@"Priority", @""), &MailSortPriority }, { GSLocalizedStaticString(@"Attachments", @""), &MailSortAttachment },
			{ GSLocalizedStaticString(@"Unread", @""), &MailSortStatus },
		};
		/* the classic layout's columns, in their order; the subject is always there */
		static const struct { NSString *title; NSString *const *key; } columns[] = {
			{ GSLocalizedStaticString(@"Unread", @""), &MailSortStatus }, { GSLocalizedStaticString(@"Flags", @""), &MailSortFlag }, { GSLocalizedStaticString(@"Priority", @""), &MailSortPriority },
			{ GSLocalizedStaticString(@"Attachments", @""), &MailSortAttachment },
			{ GSLocalizedStaticString(@"From", @""), &MailSortFrom }, { GSLocalizedStaticString(@"To", @""), &MailSortTo }, { GSLocalizedStaticString(@"Mailbox", @""), &MailSortMailbox },
			{ GSLocalizedStaticString(@"Date Received", @""), &MailSortDate }, { GSLocalizedStaticString(@"Size", @""), &MailSortSize },
		};
		sub = add_submenu(m, NSLocalizedString(@"Columns", nil));
		for (k = 0; k < sizeof(columns) / sizeof(columns[0]); k++) {
			[add_item(sub, NSLocalizedString(columns[k].title, nil), @selector(toggleColumn:), nil, self) setRepresentedObject: *columns[k].key];
		}
		sub = add_submenu(m, NSLocalizedString(@"Sort By", nil));
		for (k = 0; k < sizeof(sorts) / sizeof(sorts[0]); k++) {
			[add_item(sub, NSLocalizedString(sorts[k].title, nil), @selector(sortBy:), nil, self) setRepresentedObject: *sorts[k].key];
		}
		add_separator(sub);
		[add_item(sub, NSLocalizedString(@"Ascending", nil), @selector(sortOrder:), nil, self) setTag: 1];
		[add_item(sub, NSLocalizedString(@"Descending", nil), @selector(sortOrder:), nil, self) setTag: 0];
	}
	add_item(m, NSLocalizedString(@"Organize by Conversation", nil), @selector(toggleConversations:), nil, self);
	add_separator(m);
	add_item(m, NSLocalizedString(@"All Headers", nil), @selector(toggleAllHeaders:), @"H", self);
	add_item_mods(m, NSLocalizedString(@"Raw Source", nil), @selector(showSource:), @"u", NSCommandKeyMask | NSAlternateKeyMask, self);
	/* the viewer's (no target): the charset names go to the converter as they are */
	sub = add_submenu(m, NSLocalizedString(@"Text Encoding", nil));
	{
		static NSString *const encodings[][2] = {
			{ GSLocalizedStaticString(@"Automatic", @""), @"" }, { nil, nil },
			{ GSLocalizedStaticString(@"Unicode (UTF-8)", @""), @"utf-8" }, { nil, nil },
			{ GSLocalizedStaticString(@"Western (ISO Latin 1)", @""), @"iso-8859-1" }, { GSLocalizedStaticString(@"Western (Windows Latin 1)", @""), @"windows-1252" },
			{ GSLocalizedStaticString(@"Western (ISO Latin 9)", @""), @"iso-8859-15" }, { GSLocalizedStaticString(@"Central European (ISO Latin 2)", @""), @"iso-8859-2" },
			{ GSLocalizedStaticString(@"Central European (Windows Latin 2)", @""), @"windows-1250" }, { GSLocalizedStaticString(@"Cyrillic (ISO 8859-5)", @""), @"iso-8859-5" },
			{ GSLocalizedStaticString(@"Cyrillic (KOI8-R)", @""), @"koi8-r" }, { GSLocalizedStaticString(@"Cyrillic (Windows)", @""), @"windows-1251" },
			{ GSLocalizedStaticString(@"Greek (ISO 8859-7)", @""), @"iso-8859-7" }, { GSLocalizedStaticString(@"Turkish (ISO Latin 5)", @""), @"iso-8859-9" }, { nil, nil },
			{ GSLocalizedStaticString(@"Japanese (ISO 2022-JP)", @""), @"iso-2022-jp" }, { GSLocalizedStaticString(@"Japanese (Shift JIS)", @""), @"shift_jis" },
			{ GSLocalizedStaticString(@"Japanese (EUC)", @""), @"euc-jp" }, { GSLocalizedStaticString(@"Simplified Chinese (GB 18030)", @""), @"gb18030" },
			{ GSLocalizedStaticString(@"Traditional Chinese (Big 5)", @""), @"big5" }, { GSLocalizedStaticString(@"Korean (EUC)", @""), @"euc-kr" },
		};
		for (k = 0; k < sizeof(encodings) / sizeof(encodings[0]); k++) {
			if (encodings[k][0] == nil) {
				add_separator(sub);
				continue;
			}
			[add_item(sub, NSLocalizedString(encodings[k][0], nil), @selector(setTextEncoding:), nil, nil) setRepresentedObject: encodings[k][1]];
		}
	}
	add_separator(m);
	/* the compose window's: enabled while one is in front */
	add_item(m, NSLocalizedString(@"Bcc Address Field", nil), @selector(toggleBccField:), nil, nil);
	add_item(m, NSLocalizedString(@"Reply-To Address Field", nil), @selector(toggleReplyToField:), nil, nil);
	add_item(m, NSLocalizedString(@"Priority Field", nil), @selector(togglePriorityField:), nil, nil);
	add_separator(m);
	add_item(m, NSLocalizedString(@"Hide Toolbar", nil), @selector(toggleToolbarShown:), nil, nil);

	m = add_submenu(main, NSLocalizedString(@"Mailbox", nil));
	add_item(m, NSLocalizedString(@"Get All New Mail", nil), @selector(getMail:), @"N", self);
	add_item(m, NSLocalizedString(@"Get Older Messages", nil), @selector(getOlderMessages:), nil, self);
	add_item(m, NSLocalizedString(@"Mark All Messages as Read", nil), @selector(markAllRead:), nil, self);
	add_separator(m);
	add_item(m, NSLocalizedString(@"New Mailbox…", nil), @selector(newMailbox:), nil, self);
	add_item(m, NSLocalizedString(@"New Smart Mailbox…", nil), @selector(newSmartMailbox:), nil, self);
	add_item(m, NSLocalizedString(@"Edit Smart Mailbox…", nil), @selector(editSmartMailbox:), nil, self);
	add_item(m, NSLocalizedString(@"Rename Mailbox…", nil), @selector(renameMailbox:), nil, self);
	add_item(m, NSLocalizedString(@"Delete Mailbox…", nil), @selector(deleteMailbox:), nil, self);
	add_item(m, NSLocalizedString(@"Subscriptions…", nil), @selector(showSubscriptions:), nil, self);
	add_separator(m);
	add_item(m, NSLocalizedString(@"Erase Deleted Items…", nil), @selector(eraseDeletedItems:), nil, self);
	add_item(m, NSLocalizedString(@"Erase Junk Mail…", nil), @selector(eraseJunkMail:), nil, self);
	add_separator(m);
	add_item(m, NSLocalizedString(@"Export Mailbox…", nil), @selector(exportMailbox:), nil, self);
	add_item(m, NSLocalizedString(@"Rebuild", nil), @selector(rebuildMailbox:), nil, self);
	add_separator(m);
	sub = add_submenu(m, NSLocalizedString(@"Use This Mailbox For", nil));
	{
		static NSString *const uses[][2] = { { GSLocalizedStaticString(@"Drafts", @""), @"drafts" }, { GSLocalizedStaticString(@"Sent", @""), @"sent" }, { GSLocalizedStaticString(@"Junk", @""), @"junk" },
		    { GSLocalizedStaticString(@"Trash", @""), @"trash" }, { GSLocalizedStaticString(@"Archive", @""), @"archive" } };
		for (k = 0; k < sizeof(uses) / sizeof(uses[0]); k++) {
			[add_item(sub, NSLocalizedString(uses[k][0], nil), @selector(useMailboxFor:), nil, self) setRepresentedObject: uses[k][1]];
		}
	}
	add_separator(m);
	add_item(m, NSLocalizedString(@"Save Search as Smart Mailbox…", nil), @selector(saveSearch:), nil, self);
	add_separator(m);
	{
		static const struct { NSString *title, *special, *key; } go[] = {
			{ GSLocalizedStaticString(@"Inbox", @""), @"inbox", @"1" }, { GSLocalizedStaticString(@"Drafts", @""), @"drafts", @"2" }, { GSLocalizedStaticString(@"Sent", @""), @"sent", @"3" },
			{ GSLocalizedStaticString(@"Junk", @""), @"junk", @"4" }, { GSLocalizedStaticString(@"Trash", @""), @"trash", @"5" },
		};
		sub = add_submenu(m, NSLocalizedString(@"Go To", nil));
		for (k = 0; k < sizeof(go) / sizeof(go[0]); k++) {
			[add_item(sub, NSLocalizedString(go[k].title, nil), @selector(goToMailbox:), go[k].key, self) setRepresentedObject: go[k].special];
		}
	}

	m = add_submenu(main, NSLocalizedString(@"Message", nil));
	/* the compose window answers Send (its delegate is on the responder chain); elsewhere it is dimmed */
	add_item(m, NSLocalizedString(@"Send", nil), @selector(send:), @"D", nil);
	add_separator(m);
	add_item(m, NSLocalizedString(@"Reply", nil), @selector(reply:), @"r", self);
	add_item(m, NSLocalizedString(@"Reply All", nil), @selector(replyAll:), @"R", self);
	add_item(m, NSLocalizedString(@"Forward", nil), @selector(forward:), @"F", self);
	add_item(m, NSLocalizedString(@"Forward as Attachment", nil), @selector(forwardAsAttachment:), nil, self);
	add_item(m, NSLocalizedString(@"Redirect", nil), @selector(redirect:), @"E", self);
	add_item(m, NSLocalizedString(@"Edit Draft", nil), @selector(editDraft:), @"e", self);
	add_item(m, NSLocalizedString(@"Send Again", nil), @selector(sendAgain:), nil, self);
	add_item(m, NSLocalizedString(@"Send Now", nil), @selector(sendNow:), nil, self);
	add_separator(m);
	add_item(m, NSLocalizedString(@"Mark as Read", nil), @selector(toggleRead:), @"U", self);
	add_item(m, NSLocalizedString(@"Flag", nil), @selector(toggleFlag:), @"L", self);
	add_item(m, NSLocalizedString(@"Mark as Junk", nil), @selector(markJunk:), @"J", self);
	{
		/* a tint in the list, kept on this computer; rules can set it too */
		NSMenu *cm = add_submenu(m, NSLocalizedString(@"Color", nil));
		NSArray *names = MailMessageColorNames();
		NSUInteger c;
		it = add_item(cm, NSLocalizedString(@"None", nil), @selector(setMessageColor:), nil, self);
		[it setTag: 0];
		add_separator(cm);
		for (c = 0; c < [names count]; c++) {
			it = add_item(cm, [names objectAtIndex: c], @selector(setMessageColor:), nil, self);
			[it setTag: (NSInteger)c + 1];
		}
	}
	add_separator(m);
	add_item_mods(m, NSLocalizedString(@"Archive", nil), @selector(archive:), @"a", NSCommandKeyMask | NSAlternateKeyMask, self);
	add_item(m, NSLocalizedString(@"Move to Trash", nil), @selector(deleteMessages:), nil, self);
	add_item(m, NSLocalizedString(@"Move To…", nil), @selector(moveTo:), @"M", self);
	add_item_mods(m, NSLocalizedString(@"Move Again", nil), @selector(moveAgain:), @"t", NSCommandKeyMask | NSAlternateKeyMask, self);
	add_item(m, NSLocalizedString(@"Copy To…", nil), @selector(labelAs:), nil, self);
	add_item_mods(m, NSLocalizedString(@"Apply Rules", nil), @selector(applyRules:), @"l", NSCommandKeyMask | NSAlternateKeyMask, self);
	add_item(m, NSLocalizedString(@"Add Sender to Address Book", nil), @selector(addSenderToAddressBook:), @"y", self);
	add_item(m, NSLocalizedString(@"Make Rule from Sender…", nil), @selector(makeRuleFromSender:), nil, self);
	add_item(m, NSLocalizedString(@"Remove Attachments", nil), @selector(removeAttachments:), nil, self);
	add_separator(m);
	add_item(m, NSLocalizedString(@"Snooze…", nil), @selector(snooze:), nil, self);
	add_item(m, NSLocalizedString(@"Stop Reminding", nil), @selector(stopReminding:), nil, self);
	add_item(m, NSLocalizedString(@"Mute Conversation", nil), @selector(toggleMute:), nil, self);
	add_item(m, NSLocalizedString(@"Block Sender", nil), @selector(toggleBlock:), nil, self);

	/* Format: for the compose window in front (its text view and the font manager) */
	m = add_submenu(main, NSLocalizedString(@"Format", nil));
	add_item(m, NSLocalizedString(@"Show Fonts", nil), @selector(orderFrontFontPanel:), @"t", fm);
	add_item(m, NSLocalizedString(@"Show Colors", nil), @selector(orderFrontColorPanel:), @"C", NSApp);
	add_separator(m);
	it = add_item(m, NSLocalizedString(@"Bold", nil), @selector(addFontTrait:), @"b", nil);
	[it setTag: NSBoldFontMask];
	it = add_item(m, NSLocalizedString(@"Italic", nil), @selector(addFontTrait:), @"i", nil);
	[it setTag: NSItalicFontMask];
	add_item(m, NSLocalizedString(@"Underline", nil), @selector(underline:), @"u", nil);
	it = add_item(m, NSLocalizedString(@"Bigger", nil), @selector(modifyFont:), @"+", nil);
	[it setTag: NSSizeUpFontAction];
	it = add_item(m, NSLocalizedString(@"Smaller", nil), @selector(modifyFont:), @"-", nil);
	[it setTag: NSSizeDownFontAction];
	add_separator(m);
	{
		NSMenu *al = add_submenu(m, NSLocalizedString(@"Alignment", nil));
		add_item(al, NSLocalizedString(@"Align Left", nil), @selector(alignLeft:), @"{", nil);
		add_item(al, NSLocalizedString(@"Center", nil), @selector(alignCenter:), @"|", nil);
		add_item(al, NSLocalizedString(@"Justify", nil), @selector(alignJustified:), nil, nil);
		add_item(al, NSLocalizedString(@"Align Right", nil), @selector(alignRight:), @"}", nil);
	}
	add_item(m, NSLocalizedString(@"Add Link…", nil), @selector(addLink:), @"k", nil);
	add_item(m, NSLocalizedString(@"Bulleted List", nil), @selector(toggleBulletList:), @"7", nil);
	add_item(m, NSLocalizedString(@"Numbered List", nil), @selector(toggleNumberedList:), @"8", nil);
	add_separator(m);
	add_item(m, NSLocalizedString(@"Increase Quote Level", nil), @selector(increaseQuoteLevel:), @"'", nil);
	add_item(m, NSLocalizedString(@"Decrease Quote Level", nil), @selector(decreaseQuoteLevel:), @"\"", nil);
	add_separator(m);
	add_item(m, NSLocalizedString(@"Make Plain Text", nil), @selector(togglePlainText:), @"T", nil);

	m = add_submenu(main, NSLocalizedString(@"Window", nil));
	add_item(m, NSLocalizedString(@"Minimize", nil), @selector(performMiniaturize:), @"m", nil);
	add_item(m, NSLocalizedString(@"Zoom", nil), @selector(performZoom:), nil, nil);
	add_separator(m);
	add_item(m, NSLocalizedString(@"Message Viewer", nil), @selector(showViewer:), @"0", self);
	add_item_mods(m, NSLocalizedString(@"Activity", nil), @selector(showActivity:), @"0", NSCommandKeyMask | NSAlternateKeyMask, self);
	add_item(m, NSLocalizedString(@"Connection Doctor", nil), @selector(showConnectionDoctor:), nil, self);
	add_item(m, NSLocalizedString(@"Address Panel", nil), @selector(showAddressPanel:), nil, self);
	add_item(m, NSLocalizedString(@"Previous Recipients", nil), @selector(showPreviousRecipients:), nil, self);
	add_separator(m);
	add_item(m, NSLocalizedString(@"Bring All to Front", nil), @selector(arrangeInFront:), nil, NSApp);
	[NSApp setWindowsMenu: m];

	[NSApp setMainMenu: main];
}

- (void) applicationDidFinishLaunching: (NSNotification *)n
{
	/* Services > Mail > Send Selection and Send File, from any application.
	   Not earlier: the application registers itself as the provider
	   right after it announces that it will finish launching. */
	[NSApp setServicesProvider: self];
	[self buildMenus];
	if (MailDebug()) {
		[MailWatchdog start];
	}
	accounts = [[NSMutableArray alloc] initWithArray: [MailAccount loadAccounts]];
	[[NSNotificationCenter defaultCenter] addObserver: self selector: @selector(accountChanged:) name: MailAccountChanged object: nil];
	NSLog(@"Mail: %lu account(s) in %@", (unsigned long)[accounts count], MailSupportDirectory());
	sessions = [[NSMutableArray alloc] init];
	if ([MailStore sharedStore] == nil) {
		NSRunAlertPanel(NSLocalizedString(@"Mail Cannot Start", nil), NSLocalizedString(@"The mail index in %@ could not be opened.", nil), NSLocalizedString(@"Quit", nil), nil, nil, MailSupportDirectory());
		[NSApp terminate: nil];
		return;
	}
	[self startSessions];
	/* the Outbox sends through the sessions; what an earlier run left goes now */
	[[MailOutbox shared] setSessionLookup: ^id (NSString *ident) {
		NSEnumerator *e = [sessions objectEnumerator];
		MailSession *s;
		while ((s = [e nextObject]) != nil)
			if ([[[s account] identifier] isEqualToString: ident])
				return s;
		return nil;
	}];
	[viewer outboxChanged: nil];
	[[MailLater shared] setSessionLookup: ^id (NSString *ident) {
		NSEnumerator *e = [sessions objectEnumerator];
		MailSession *s;
		while ((s = [e nextObject]) != nil)
			if ([[[s account] identifier] isEqualToString: ident])
				return s;
		return nil;
	}];
	[[MailLater shared] performSelector: @selector(check) withObject: nil afterDelay: 20];	/* after the first sync */
	if ([accounts count] == 0)
		[self addAccount: nil];
	NSString *to = mailto_argument();
	if (to != nil && [sessions count] > 0)
		[MailCompose newMessageWithSessions: sessions mailto: to];
}

/* a service's message, once there is an account to send it from */
- (BOOL) composeFromService: (NSString *)text files: (NSArray *)files error: (NSString **)err
{
	if ([sessions count] == 0) {
		if (err != NULL) {
			*err = NSLocalizedString(@"Mail has no account to send from yet.", nil);
		}
		[NSApp activateIgnoringOtherApps: YES];
		[self addAccount: nil];
		return NO;
	}
	[NSApp activateIgnoringOtherApps: YES];
	[MailCompose newMessageWithSessions: sessions text: text files: files];
	return YES;
}

- (void) mailSelection: (NSPasteboard *)pb userData: (NSString *)data error: (NSString **)err
{
	NSString *text = [pb stringForType: NSStringPboardType];
	if ([text length] == 0) {
		if (err != NULL) {
			*err = NSLocalizedString(@"There is no text to send.", nil);
		}
		return;
	}
	[self composeFromService: text files: nil error: err];
}

- (void) mailFiles: (NSPasteboard *)pb userData: (NSString *)data error: (NSString **)err
{
	NSArray *files = [pb propertyListForType: NSFilenamesPboardType];
	if (![files isKindOfClass: [NSArray class]] || [files count] == 0) {
		if (err != NULL) {
			*err = NSLocalizedString(@"There is no file to send.", nil);
		}
		return;
	}
	[self composeFromService: nil files: files error: err];
}

/* mailto: from the file manager or the browser (NSWorkspace openURL / openFile) */
- (BOOL) application: (NSApplication *)app openFile: (NSString *)file
{
	if ([[file lowercaseString] hasPrefix: @"mailto:"] && [sessions count] > 0) {
		[MailCompose newMessageWithSessions: sessions mailto: file];
		return YES;
	}
	return NO;
}

- (BOOL) applicationShouldTerminateAfterLastWindowClosed: (NSApplication *)a
{
	return NO;	/* keeps checking mail and the dock badge; quit with Cmd-Q */
}

- (BOOL) applicationShouldHandleReopen: (NSApplication *)a hasVisibleWindows: (BOOL)visible
{
	[self showViewer: nil];
	return NO;
}

- (void) applicationWillTerminate: (NSNotification *)n
{
	NSEnumerator *e = [sessions objectEnumerator];
	MailSession *s;
	while ((s = [e nextObject]) != nil)
		[s stop];
	MailClearDockBadge();
}

@end

/* with MAILAPP_DEBUG=1, SIGUSR1 exits at once through exit(), so atexit reports (of a profiler, say) are written
 * even when the main thread is stuck */
static void
debug_exit(int sig)
{
	exit(3);
}

int
main(int argc, const char *argv[])
{
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
	/* a server that closes the connection while we write must not end the application; write() reports EPIPE */
	signal(SIGPIPE, SIG_IGN);
	if (getenv("MAILAPP_DEBUG") && *getenv("MAILAPP_DEBUG") == '1') {
		signal(SIGUSR1, debug_exit);
	}
	MailApp *delegate;
	[MailApplication sharedApplication];
	delegate = [[MailApp alloc] init];
	[NSApp setDelegate: delegate];
	[NSApp run];
	[pool release];
	return 0;
}
