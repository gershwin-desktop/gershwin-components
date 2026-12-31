/* MailSession: one account's network work (see MailSession.h). */
#import "MailSession.h"
#import "MailPreferences.h"
#import "MailIMAP.h"
#import "MailSMTP.h"
#import "MailMessage.h"
#import "MailUtil.h"
#import "MailRules.h"
#import <AppKit/AppKit.h>
#include <dispatch/dispatch.h>
#include <fcntl.h>
#include <poll.h>
#include <unistd.h>

NSString *const MailMailboxesChanged = @"MailMailboxesChanged";
NSString *const MailMessagesChanged = @"MailMessagesChanged";
NSString *const MailStatusChanged = @"MailStatusChanged";

#define Q ((dispatch_queue_t)queue)
#define UQ ((dispatch_queue_t)userQueue)
/* the connection of the queue the code runs on (MailSession.h): code shared by both queues says imap */
#define imap ([self q_connection])
static char user_queue_key;
#define SYNC_DAYS_DEFAULT 30
#define FIRST_SYNC_MAX 500	/* at most this many messages on a mailbox's first sync */
#define PREFETCH_COUNT 25	/* bodies downloaded after a sync, newest first, for snippets and quick reading */
#define PREFETCH_MAX_SIZE (512 * 1024)
#define IDLE_TIMEOUT (25 * 60)

/* The dock's service for an application's own icon (Filer's Dock, by
 * Distributed Objects); it tells the applications apart by their connection,
 * so Mail only says the count.  Without a dock, nothing is shown and nothing
 * waits: the lookup fails at once and the next change tries again. */
@protocol MailDockService
- (oneway void) setBadgeCount: (int64_t)count;
- (oneway void) setCountVisible: (BOOL)visible;
@end

static void
set_dock_badge(int n)
{
	static NSConnection *conn;
	NS_DURING
		if (conn == nil || ![conn isValid]) {
			[conn release];
			conn = [[NSConnection connectionWithRegisteredName: @"DockIcon" host: nil] retain];
			[conn setRequestTimeout: 2];
			[conn setReplyTimeout: 2];
		}
		if (conn != nil) {
			id<MailDockService> dock = (id<MailDockService>)[conn rootProxy];
			[(NSDistantObject *)dock setProtocolForProxy: @protocol(MailDockService)];
			[dock setBadgeCount: n > 0 ? n : 0];
			[dock setCountVisible: n > 0];
		}
	NS_HANDLER
		[conn release];
		conn = nil;
	NS_ENDHANDLER
}

void
MailUpdateDockBadge(void)
{
	/* Preferences > General > Dock unread count: the Inboxes, or every mailbox but Trash, Junk, Sent and Drafts */
	BOOL all = [[[NSUserDefaults standardUserDefaults] stringForKey: @"MailDockCount"] isEqualToString: @"all"];
	set_dock_badge(all ? [[MailStore sharedStore] unreadCount] : [[MailStore sharedStore] unreadInInboxes]);
}

void
MailClearDockBadge(void)
{
	set_dock_badge(0);
}

@implementation MailSession

- (id) initWithAccount: (MailAccount *)a
{
	if ((self = [super init]) == nil)
		return nil;
	account = [a retain];
	NSString *qn = [NSString stringWithFormat: @"mail.%@", [a identifier]];
	queue = dispatch_queue_create([qn UTF8String], NULL);
	syncImap = [[MailIMAP alloc] initWithAccount: a];
	NSString *uqn = [NSString stringWithFormat: @"mail.%@.user", [a identifier]];
	userQueue = dispatch_queue_create([uqn UTF8String], NULL);
	dispatch_queue_set_specific(UQ, &user_queue_key, &user_queue_key, NULL);
	userImap = [[MailIMAP alloc] initWithAccount: a];
	fetching = [[NSMutableSet alloc] init];
	complete = [[NSMutableSet alloc] init];
	idleWake[0] = idleWake[1] = -1;
	return self;
}

- (void) dealloc
{
	[self stop];
	[account release];
	[syncImap release];
	[userImap release];
	[userFlagChanges release];
	[status release];
	[progressWhat release];
	[lastError release];
	[lastFinished release];
	[fetching release];
	[complete release];
	[serverMailboxes release];
	[subscribedMailboxes release];
	if (queue)
		dispatch_release(Q);
	if (userQueue)
		dispatch_release(UQ);
	[super dealloc];
}

- (MailAccount *) account { return account; }
- (NSString *) status { return status; }
- (NSString *) progressWhat { return progressWhat; }
- (NSUInteger) progressDone { return progressDone; }
- (NSUInteger) progressTotal { return progressTotal; }
- (NSString *) lastError { return lastError; }
- (BOOL) wasStopped { return stopped; }
- (NSArray *) serverMailboxes { return serverMailboxes; }
- (NSSet *) subscribedMailboxes { return subscribedMailboxes; }

- (void) setSubscribed: (BOOL)on toMailbox: (NSString *)name
{
	if (name == nil) {
		return;
	}
	/* shown so at once; the server's answer comes with the next listing */
	NSMutableSet *now = [NSMutableSet setWithSet: subscribedMailboxes ? subscribedMailboxes : [NSSet set]];
	if (on) {
		[now addObject: name];
	} else {
		[now removeObject: name];
	}
	ASSIGN(subscribedMailboxes, now);
	NSString *n = [[name copy] autorelease];
	[self runForUser: on ? NSLocalizedString(@"Subscribing...", nil) : NSLocalizedString(@"Unsubscribing...", nil) work: ^BOOL (NSString **err) {
		if (![imap setSubscribed: on mailbox: n error: err]) {
			return NO;
		}
		MailRunOnMain(^{ [self refreshMailboxes]; });
		return YES;
	}];
}

- (void) stopWork
{
	if (busy == 0) {
		return;
	}
	stopGeneration++;
	stopped = YES;
	ASSIGN(status, NSLocalizedString(@"Stopping...", nil));
	DESTROY(progressWhat);
	progressTotal = 0;
	[self postStatus];
}

/* on the syncing queue: whether Stop came after the running work was queued */
- (BOOL) q_stopped
{
	return dispatch_get_specific(&user_queue_key) == NULL && runGeneration != stopGeneration;
}
- (NSDate *) lastFinished { return lastFinished; }

/* ---- main-thread notifications ---- */

- (void) postStatus
{
	[[NSNotificationCenter defaultCenter] postNotificationName: MailStatusChanged object: self];
}

/* how far a counted piece of work got, from its queue; a nil what ends the count */
- (void) progress: (NSString *)what done: (NSUInteger)done of: (NSUInteger)total
{
	NSString *w = [what copy];
	MailRunOnMain(^{
		ASSIGN(progressWhat, w);
		[w release];
		progressDone = done;
		progressTotal = progressWhat != nil ? total : 0;
		[self postStatus];
	});
}

/* begin/end bracket a piece of queued work; the status shows while any is running */
- (void) begin: (NSString *)what
{
	NSString *w = [what copy];
	void (^b)(void) = ^{
		busy++;
		stopped = NO;
		if (w != nil)
			ASSIGN(status, w);
		[w release];
		[self postStatus];
	};
	/* counted at once when called on the main thread, so -isBusy is right straight after a call */
	if ([NSThread isMainThread])
		b();
	else
		MailRunOnMain(b);
}

- (BOOL) isBusy
{
	return busy > 0;
}

- (void) end: (NSString *)err
{
	NSString *e = [err copy];
	MailRunOnMain(^{
		if (busy > 0)
			busy--;
		if (e != nil) {
			ASSIGN(lastError, e);
			NSLog(@"mail: %@: %@", [account email], e);
		} else if (busy == 0) {
			DESTROY(lastError);
			if (!stopped) {
				ASSIGN(lastFinished, [NSDate date]);
			}
		}
		if (busy == 0) {
			DESTROY(status);
			DESTROY(progressWhat);
			progressTotal = 0;
		}
		[e release];
		[self postStatus];
	});
}

- (void) postMailboxesChanged
{
	MailRunOnMain(^{
		[[NSNotificationCenter defaultCenter] postNotificationName: MailMailboxesChanged object: self];
		MailUpdateDockBadge();
	});
}

- (void) postMessagesChanged: (long long)mbid
{
	MailRunOnMain(^{
		[[NSNotificationCenter defaultCenter] postNotificationName: MailMessagesChanged object: self
		    userInfo: [NSDictionary dictionaryWithObject: [NSNumber numberWithLongLong: mbid] forKey: @"Mailbox"]];
		MailUpdateDockBadge();
	});
}

/* ---- on the queue ---- */

- (BOOL) q_refreshMailboxes: (NSString **)err
{
	NSArray *l = [imap listMailboxes: err];
	if (l == nil)
		return NO;
	l = MailApplyMailboxUses(l, MailMailboxUses([account identifier]));
	/* a server without LSUB shows everything; a dropped connection is an error like any */
	NSString *lsubErr = nil;
	NSSet *subs = [imap subscribedMailboxes: &lsubErr];
	if (subs == nil && ![imap isConnected]) {
		*err = lsubErr;
		return NO;
	}
	NSArray *all = l;
	MailRunOnMain(^{
		ASSIGN(serverMailboxes, all);
		ASSIGN(subscribedMailboxes, subs);
	});
	if (MailShowsSubscribedOnly([account identifier], subs)) {
		l = MailSubscribedMailboxes(l, subs);
	}
	[[MailStore sharedStore] setMailboxes: l forAccount: [account identifier]];
	[self postMailboxesChanged];
	return YES;
}

- (MailMailbox *) mailboxWithSpecial: (NSString *)special
{
	NSEnumerator *e = [[[MailStore sharedStore] mailboxesForAccount: [account identifier]] objectEnumerator];
	MailMailbox *m;
	while ((m = [e nextObject]) != nil)
		if ([[m special] isEqualToString: special])
			return m;
	return nil;
}

/* downloads one message's body into the Maildir with its snippet; on the queue, mailbox already selected */
- (NSString *) q_download: (MailMessageInfo *)m
{
	NSString *err = nil;
	NSData *raw = [imap fetchMessage: [m uid] error: &err];
	if (raw == nil)
		return err;
	MailParsedMessage *p = [MailParsedMessage parseData: raw preferPlainText: YES];
	/* the paperclip went by the message's outline (multipart/mixed) until now; its parts tell for sure, and a
	 * mixed message of text alone, or one whose files Remove Attachments took out, has none */
	if (![[MailStore sharedStore] storeMessageData: raw forMessage: m snippet: [p snippet]
	    attachment: [[p attachments] count] > 0 body: [p body]])
		return NSLocalizedString(@"The message could not be saved (is the disk full?).", nil);
	return nil;
}

- (BOOL) q_sync: (MailMailbox *)mb error: (NSString **)err
{
	MailStore *store = [MailStore sharedStore];
	unsigned validity = 0, next = 0, exists = 0;
	long long mbid = [mb mbid];
	NSArray *uids;

	if (![mb selectable])
		return YES;
	if ([self q_stopped]) {
		return NO;
	}
	unsigned long long modseq = 0;
	if (![imap select: [mb name] uidValidity: &validity uidNext: &next exists: &exists modseq: &modseq error: err])
		return NO;
	if (mb->uidValidity != 0 && validity != mb->uidValidity) {
		/* the server renumbered the mailbox: everything we have is stale */
		[store clearMailbox: mbid];
		[self postMessagesChanged: mbid];
	}
	mb->uidValidity = validity;
	unsigned maxKnown = [store maxUidInMailbox: mbid];

	/* new messages */
	if (exists == 0)
		uids = [NSArray array];
	else if (maxKnown == 0) {
		NSInteger days = [[NSUserDefaults standardUserDefaults] integerForKey: @"MailSyncDays"];
		NSDate *since = [NSDate dateWithTimeIntervalSinceNow: -86400.0 * (days > 0 ? days : SYNC_DAYS_DEFAULT)];
		uids = [imap uidsSince: since error: err];
		/* an old mailbox with nothing recent still shows its last messages */
		if (uids != nil && [uids count] == 0)
			uids = [imap uidsAbove: 0 error: err];
		if ([uids count] > FIRST_SYNC_MAX)
			uids = [uids subarrayWithRange: NSMakeRange([uids count] - FIRST_SYNC_MAX, FIRST_SYNC_MAX)];
	} else
		uids = next > maxKnown + 1 || next == 0 ? [imap uidsAbove: maxKnown error: err] : [NSArray array];
	if (uids == nil)
		return NO;
	NSMutableArray *arrived = [NSMutableArray array];	/* new unread mail in an Inbox */
	if ([uids count] > 0) {
		/* newest first, so the top of the list fills in first */
		NSArray *rev = [[uids reverseObjectEnumerator] allObjects];
		NSString *what = [NSString stringWithFormat: NSLocalizedString(@"Getting mail in %@", nil), [mb displayName]];
		NSUInteger i;
		for (i = 0; i < [rev count]; i += 100) {
			/* a first sync may end early: older messages are fetched on demand. Later ones must not, or the
			 * messages between the last known and the newest one fetched would never be */
			if (maxKnown == 0 && i > 0 && [self q_stopped]) {
				break;
			}
			NSArray *batch = [rev subarrayWithRange: NSMakeRange(i, MIN(100, [rev count] - i))];
			[self progress: what done: i of: [rev count]];
			NSArray *infos = [imap fetchHeaders: batch mailbox: mbid error: err];
			if (infos == nil) {
				[self progress: nil done: 0 of: 0];
				return NO;
			}
			[store addMessages: infos];
			/* new mail in an Inbox meets the rules (not the first sync's backlog) */
			if (maxKnown > 0 && [[mb special] isEqualToString: @"inbox"]) {
				if (![self q_applyRules: infos inMailbox: mb error: err])
					return NO;
				NSEnumerator *ie = [infos objectEnumerator];
				MailMessageInfo *info;
				while ((info = [ie nextObject]) != nil) {
					/* a muted conversation or a blocked sender is not announced */
					if ([info isUnread] && ![store isThreadMuted: [info thread]] &&
					    ![store isAddressBlocked: [info fromAddr]]) {
						[arrived addObject: info];
					}
				}
			}
			[self postMessagesChanged: mbid];
		}
		[self progress: nil done: 0 of: 0];
	}
	/* new unread mail in an Inbox is heard (Preferences > General); the first sync's backlog is not new */
	if ([arrived count]) {
		MailRunOnMain(^{
			MailPlayNewMailSound();
			MailNotifyNewMail(arrived);
		});
	}

	/* flags of what we already had, and what has gone */
	unsigned minKnown = [store minUidInMailbox: mbid];
	if (maxKnown > 0 && minKnown > 0 && modseq > 0 && mb->modseq > 0) {
		/* CONDSTORE: only what changed since the last sync; deletions from the UID list alone */
		if (modseq != mb->modseq) {
			NSDictionary *changedFlags = [imap fetchFlagsFrom: minKnown changedSince: mb->modseq error: err];
			if (changedFlags == nil)
				return NO;
			NSDictionary *local = [store flagsByUidInMailbox: mbid];
			NSEnumerator *ce = [changedFlags keyEnumerator];
			NSNumber *u;
			BOOL changed = NO;
			while ((u = [ce nextObject]) != nil)
				if ([local objectForKey: u] && ![[local objectForKey: u] isEqual: [changedFlags objectForKey: u]] &&
				    ![self userChangedFlagsOf: [u unsignedIntValue] inMailbox: mbid]) {
					[store setFlags: [[changedFlags objectForKey: u] intValue] forUid: [u unsignedIntValue] inMailbox: mbid];
					changed = YES;
				}
			if (changed)
				[self postMessagesChanged: mbid];
		}
		if (exists != mb->exists || modseq != mb->modseq) {
			NSArray *present = exists ? [imap uidsAbove: minKnown - 1 error: err] : [NSArray array];
			if (present == nil)
				return NO;
			NSSet *have = [NSSet setWithArray: present];
			NSMutableArray *gone = [NSMutableArray array];
			NSEnumerator *le = [[store flagsByUidInMailbox: mbid] keyEnumerator];
			NSNumber *u;
			while ((u = [le nextObject]) != nil)
				if ([u unsignedIntValue] <= maxKnown && ![have containsObject: u])
					[gone addObject: u];
			if ([gone count]) {
				[store removeUids: gone inMailbox: mbid];
				[self postMessagesChanged: mbid];
			}
		}
	} else if (maxKnown > 0 && minKnown > 0) {
		NSDictionary *server = exists ? [imap fetchFlagsFrom: minKnown error: err] : [NSDictionary dictionary];
		if (server == nil)
			return NO;
		NSDictionary *local = [store flagsByUidInMailbox: mbid];
		NSMutableArray *gone = [NSMutableArray array];
		NSEnumerator *e = [local keyEnumerator];
		NSNumber *u;
		BOOL changed = NO;
		while ((u = [e nextObject]) != nil) {
			NSNumber *sf = [server objectForKey: u];
			if (sf == nil) {
				if ([u unsignedIntValue] <= maxKnown)
					[gone addObject: u];
			} else if (![sf isEqual: [local objectForKey: u]] && ![self userChangedFlagsOf: [u unsignedIntValue] inMailbox: mbid]) {
				[store setFlags: [sf intValue] forUid: [u unsignedIntValue] inMailbox: mbid];
				changed = YES;
			}
		}
		if ([gone count] > 0)
			[store removeUids: gone inMailbox: mbid];
		if (changed || [gone count] > 0)
			[self postMessagesChanged: mbid];
	}
	[store setUidValidity: validity uidNext: next forMailbox: mbid];
	[store setExists: exists modseq: modseq forMailbox: mbid];
	mb->exists = exists;
	mb->modseq = modseq;

	/* bodies of the newest messages, for their snippets */
	NSEnumerator *pe = [[store messagesToPrefetchInMailbox: mbid limit: PREFETCH_COUNT maxSize: PREFETCH_MAX_SIZE] objectEnumerator];
	MailMessageInfo *m;
	int n = 0;
	while ((m = [pe nextObject]) != nil && ![self q_stopped]) {
		NSString *e2 = [self q_download: m];
		if (e2 != nil && ![imap isConnected]) {
			*err = e2;
			return NO;
		}
		if (++n % 5 == 0)
			[self postMessagesChanged: mbid];
	}
	if (n % 5)
		[self postMessagesChanged: mbid];
	return YES;
}

/* Flags the user changed lately: a sync that read the server's flags before the change got there would show the old
 * ones again, so for two minutes the user's stand (the user's queue sends them within that, or reports an error) */
#define USER_FLAGS_KEEP 120.0
- (void) noteUserChangedFlagsOf: (unsigned)uid inMailbox: (long long)mbid
{
	@synchronized (self) {
		if (userFlagChanges == nil)
			userFlagChanges = [[NSMutableDictionary alloc] init];
		NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
		/* the old ones go as new ones come */
		NSEnumerator *e = [[userFlagChanges allKeys] objectEnumerator];
		NSString *k;
		while ((k = [e nextObject]) != nil)
			if (now - [[userFlagChanges objectForKey: k] doubleValue] > USER_FLAGS_KEEP)
				[userFlagChanges removeObjectForKey: k];
		[userFlagChanges setObject: [NSNumber numberWithDouble: now] forKey: [NSString stringWithFormat: @"%lld:%u", mbid, uid]];
	}
}

- (BOOL) userChangedFlagsOf: (unsigned)uid inMailbox: (long long)mbid
{
	@synchronized (self) {
		NSNumber *t = [userFlagChanges objectForKey: [NSString stringWithFormat: @"%lld:%u", mbid, uid]];
		return t != nil && [NSDate timeIntervalSinceReferenceDate] - [t doubleValue] < USER_FLAGS_KEEP;
	}
}

/* the connection for the queue this runs on: the user's on its queue, else the syncing one */
- (MailIMAP *) q_connection
{
	return dispatch_get_specific(&user_queue_key) != NULL ? userImap : syncImap;
}

/* runs what the user asked for on the user's queue and connection, retrying once on a dropped connection */
- (void) runForUser: (NSString *)what work: (BOOL (^)(NSString **err))work
{
	[self begin: what];
	dispatch_async(UQ, ^{
		NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
		NSString *err = nil;
		BOOL ok = [imap connect: &err] && work(&err);
		if (!ok && ![imap isConnected]) {
			if (MailDebug())
				NSLog(@"mail: %@ -- reconnecting and trying again", err);
			err = nil;
			ok = [imap connect: &err] && work(&err);
		}
		[self end: ok ? nil : err];
		[pool release];
	});
}

/* a mailbox that changed by what the user did is synced on the syncing queue, after the change */
- (void) syncLater: (long long)mbid
{
	MailRunOnMain(^{
		MailMailbox *d = [[MailStore sharedStore] mailboxWithID: mbid];
		if (d != nil)
			[self syncMailbox: d];
	});
}

/* runs a block on the queue, retrying once on a dropped connection (servers close idle connections) */
- (void) run: (NSString *)what work: (BOOL (^)(NSString **err))work
{
	[self begin: what];
	unsigned gen = stopGeneration;
	dispatch_async(Q, ^{
		NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
		NSString *err = nil;
		runGeneration = gen;
		BOOL ok = [imap connect: &err] && work(&err);
		if (!ok && ![imap isConnected] && ![self q_stopped]) {
			if (MailDebug())
				NSLog(@"mail: %@ -- reconnecting and trying again", err);
			err = nil;
			ok = [imap connect: &err] && work(&err);
		}
		[self end: ok ? nil : err];
		[pool release];
	});
}

/* ---- public ---- */

- (void) refreshMailboxes
{
	[self run: NSLocalizedString(@"Checking mailboxes...", nil) work: ^BOOL (NSString **err) {
		return [self q_refreshMailboxes: err];
	}];
}

- (void) syncMailbox: (MailMailbox *)mb
{
	if (mb == nil)
		return;
	[mb retain];
	[self run: [NSString stringWithFormat: NSLocalizedString(@"Checking %@...", nil), [mb displayName]] work: ^BOOL (NSString **err) {
		/* the row may be newer than the one we were handed */
		MailMailbox *cur = [[MailStore sharedStore] mailboxWithID: [mb mbid]];
		BOOL ok = cur == nil || [self q_sync: cur error: err];
		return ok;
	}];
	[mb release];
}

/* Mailbox > Rebuild: what this computer has of the mailbox goes, and it is read from the server again, as a
 * mailbox seen for the first time is; queued behind the work already waiting, so nothing half done is lost */
- (void) rebuildMailbox: (MailMailbox *)mb
{
	if (mb == nil || [mb isVirtual]) {
		return;
	}
	long long mbid = [mb mbid];
	[self run: [NSString stringWithFormat: NSLocalizedString(@"Rebuilding %@...", nil), [mb displayName]] work: ^BOOL (NSString **err) {
		MailStore *store = [MailStore sharedStore];
		MailMailbox *cur = [store mailboxWithID: mbid];
		if (cur == nil) {
			return YES;
		}
		/* the older messages read before (Get Older Messages) are read again too, not only the recent ones */
		unsigned lowest = [store minUidInMailbox: mbid];
		[store clearMailbox: mbid];
		[store setExists: 0 modseq: 0 forMailbox: mbid];
		[self postMessagesChanged: mbid];
		if (![self q_sync: [store mailboxWithID: mbid] error: err]) {
			return NO;
		}
		unsigned now = [store minUidInMailbox: mbid];
		if (lowest == 0 || (now != 0 && now <= lowest)) {
			return YES;
		}
		NSArray *below = now ? [imap uidsBelow: now error: err] : [imap uidsAbove: 0 error: err];
		if (below == nil) {
			return NO;
		}
		NSMutableArray *older = [NSMutableArray array];
		NSEnumerator *e = [below reverseObjectEnumerator];	/* newest first, as the list fills */
		NSNumber *u;
		while ((u = [e nextObject]) != nil) {
			if ([u unsignedIntValue] >= lowest) {
				[older addObject: u];
			}
		}
		NSUInteger i;
		for (i = 0; i < [older count]; i += 100) {
			NSArray *infos = [imap fetchHeaders: [older subarrayWithRange: NSMakeRange(i, MIN(100, [older count] - i))]
			    mailbox: mbid error: err];
			if (infos == nil) {
				return NO;
			}
			[store addMessages: infos];
			[self postMessagesChanged: mbid];
		}
		return YES;
	}];
}

- (void) checkInboxAnd: (MailMailbox *)mb
{
	MailMailbox *inbox = [self mailboxWithSpecial: @"inbox"];
	if (inbox != nil)
		[self syncMailbox: inbox];
	if (mb != nil && [mb mbid] != [inbox mbid] && [[mb account] isEqualToString: [account identifier]])
		[self syncMailbox: mb];
}

- (void) checkAll
{
	[self refreshMailboxes];
	[self checkInboxAnd: nil];
	[self watchFolders];
}

/* every folder but the Inbox (IDLE watches that): STATUS each one synced before, and sync the ones whose UIDNEXT,
 * message count or UIDVALIDITY moved. With LIST-STATUS (Dovecot, Cyrus/Fastmail) that is one command for all of them
 * instead of one per folder. */
- (BOOL) q_watchFolders: (NSString **)err
{
	NSEnumerator *e = [[[MailStore sharedStore] mailboxesForAccount: [account identifier]] objectEnumerator];
	MailMailbox *mb;
	NSDictionary *all = [imap statusOfAll: err];
	if (all == nil && *err != nil) {
		if (![imap isConnected])
			return NO;
		*err = nil;	/* refused: one STATUS each, as without it */
	}
	while ((mb = [e nextObject]) != nil) {
		if ([self q_stopped]) {
			return NO;
		}
		if (![mb selectable] || [[mb special] isEqualToString: @"inbox"] || mb->uidValidity == 0)
			continue;
		NSDictionary *st = all ? [all objectForKey: [mb name]] : [imap statusOf: [mb name] error: err];
		if (all != nil && st == nil)
			continue;	/* not listed: gone, and the next mailbox list drops it */
		if (st == nil) {
			if (![imap isConnected])
				return NO;
			*err = nil;	/* a mailbox gone meanwhile: the next mailbox list drops it */
			continue;
		}
		if ([[st objectForKey: @"UIDNEXT"] unsignedIntValue] != mb->uidNext ||
		    [[st objectForKey: @"MESSAGES"] unsignedIntValue] != mb->exists ||
		    [[st objectForKey: @"UIDVALIDITY"] unsignedIntValue] != mb->uidValidity) {
			if (MailDebug())
				NSLog(@"Mail: %@ changed on the server: syncing it", [mb displayName]);
			if (![self q_sync: mb error: err])
				return NO;
		}
	}
	return YES;
}

- (void) watchFolders
{
	[self run: nil work: ^BOOL (NSString **err) { return [self q_watchFolders: err]; }];
}

/* While IDLE is live the server says when the Inbox changes (new mail, flags set elsewhere, expunges), so the timer
 * leaves it alone: without CONDSTORE a resync fetches the flags of every message known, every 2 minutes. */
- (void) timerFired: (NSTimer *)t
{
	if (!idleLive)
		[self checkInboxAnd: nil];
	[self watchFolders];
}

/* The Inbox again, and every other folder by STATUS, as often as Preferences says (MailCheckInterval).  On a grid
 * shared by every account (multiples of the interval), so their checks share one wakeup. */
- (void) restartCheckTimer
{
	NSTimeInterval every = MailCheckInterval();
	NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
	NSDate *first = [NSDate dateWithTimeIntervalSinceReferenceDate: (floor(now / every) + 1) * every];
	[timer invalidate];
	[timer release];
	timer = [[NSTimer alloc] initWithFireDate: first interval: every target: self selector: @selector(timerFired:)
	    userInfo: nil repeats: YES];
	[[NSRunLoop currentRunLoop] addTimer: timer forMode: NSDefaultRunLoopMode];
}

- (void) start
{
	[self run: NSLocalizedString(@"Checking mail...", nil) work: ^BOOL (NSString **err) {
		if (![self q_refreshMailboxes: err])
			return NO;
		MailMailbox *inbox = [self mailboxWithSpecial: @"inbox"];
		return inbox == nil || [self q_sync: inbox error: err];
	}];
	if (timer == nil) {
		[self restartCheckTimer];
	}
	if (idleThread == nil && pipe(idleWake) == 0) {
		fcntl(idleWake[0], F_SETFL, O_NONBLOCK);
		fcntl(idleWake[1], F_SETFL, O_NONBLOCK);
		stopping = NO;
		idleThread = [[NSThread alloc] initWithTarget: self selector: @selector(idleLoop:) object: nil];
		[idleThread start];
	}
}

- (void) stop
{
	stopping = YES;
	if (idleWake[1] >= 0)
		(void)write(idleWake[1], "q", 1);
	[timer invalidate];
	DESTROY(timer);
	DESTROY(idleThread);	/* it exits on its own; its fds are closed there */
}

/* The IDLE thread: its own connection, on the Inbox. Each time the server says something changed, the Inbox is synced
 * on the main connection. Reconnects after errors, backing off up to 5 minutes. */
- (void) idleLoop: (id)unused
{
	NSAutoreleasePool *outer = [[NSAutoreleasePool alloc] init];
	MailIMAP *conn = [[MailIMAP alloc] initWithAccount: account];
	int backoff = 15;
	int wfd = idleWake[0], wfd1 = idleWake[1];
	BOOL idled = NO;
	[self retain];
	while (!stopping) {
		NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
		NSString *err = nil;
		MailMailbox *inbox = [self mailboxWithSpecial: @"inbox"];
		BOOL ok = inbox != nil && [conn connect: &err] &&
		    [conn select: [inbox name] uidValidity: NULL uidNext: NULL exists: NULL error: &err];
		if (ok && ![conn hasCapability: @"IDLE"]) {
			/* the 5-minute timer covers servers without IDLE */
			[pool release];
			break;
		}
		if (ok) {
			if (idled)	/* back after a gap: what happened in it */
				MailRunOnMain(^{ [self checkInboxAnd: nil]; });
			idled = YES;
			idleLive = YES;
		}
		while (ok && !stopping) {
			int r = [conn idleWithWakeFd: wfd timeout: IDLE_TIMEOUT error: &err];
			char buf[16];
			while (read(wfd, buf, sizeof(buf)) > 0)
				;
			ok = r >= 0;
			if (r > 0 && !stopping) {	/* only when the server said something; the timer covers the rest */
				backoff = 15;
				MailRunOnMain(^{ [self checkInboxAnd: nil]; });
			}
		}
		idleLive = NO;
		[conn disconnect];
		[pool release];
		if (stopping)
			break;
		/* no Inbox yet (first start), or an error: wait, then try again */
		struct pollfd p = { wfd, POLLIN, 0 };
		poll(&p, 1, (inbox == nil ? 5 : backoff) * 1000);
		if (backoff < 300)
			backoff *= 2;
	}
	[conn release];
	close(wfd);
	close(wfd1);
	[self release];
	[outer release];
}

- (void) fetchMessage: (MailMessageInfo *)m completion: (void (^)(NSString *err))done
{
	NSNumber *key = [NSNumber numberWithLongLong: [m rowid]];
	void (^cb)(NSString *) = [done copy];
	[m retain];
	[fetching addObject: key];
	[self begin: NSLocalizedString(@"Downloading message...", nil)];
	dispatch_async(UQ, ^{
		NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
		NSString *err = nil;
		MailMailbox *mb = [[MailStore sharedStore] mailboxWithID: [m mbid]];
		int attempt;
		for (attempt = 0; attempt < 2; attempt++) {
			err = nil;
			if (mb == nil) {
				err = NSLocalizedString(@"The mailbox is gone.", nil);
				break;
			}
			if ([imap connect: &err] && [imap open: [mb name] error: &err])
				err = [self q_download: m];
			if (err == nil || [imap isConnected])
				break;
		}
		[err retain];
		[self end: nil];	/* a failed download is reported by the completion, not as a sync error */
		MailRunOnMain(^{
			[fetching removeObject: key];
			cb(err);
			[cb release];
			[err release];
			[m release];
		});
		[pool release];
	});
}

- (void) setFlag: (int)flag on: (BOOL)on forMessages: (NSArray *)msgs
{
	MailStore *store = [MailStore sharedStore];
	NSMutableDictionary *byMailbox = [NSMutableDictionary dictionary];
	NSEnumerator *e = [msgs objectEnumerator];
	MailMessageInfo *m;
	while ((m = [e nextObject]) != nil) {
		int nf = on ? (m->flags | flag) : (m->flags & ~flag);
		if (nf == m->flags)
			continue;
		m->flags = nf;
		[store setFlags: nf forMessage: [m rowid]];
		[self noteUserChangedFlagsOf: [m uid] inMailbox: [m mbid]];
		NSNumber *k = [NSNumber numberWithLongLong: [m mbid]];
		NSMutableArray *a = [byMailbox objectForKey: k];
		if (a == nil)
			[byMailbox setObject: (a = [NSMutableArray array]) forKey: k];
		[a addObject: [NSNumber numberWithUnsignedInt: [m uid]]];
	}
	NSEnumerator *ke = [byMailbox keyEnumerator];
	NSNumber *k;
	while ((k = [ke nextObject]) != nil) {
		long long mbid = [k longLongValue];
		NSArray *uids = [byMailbox objectForKey: k];
		[[NSNotificationCenter defaultCenter] postNotificationName: MailMessagesChanged object: self
		    userInfo: [NSDictionary dictionaryWithObject: k forKey: @"Mailbox"]];
		[self runForUser: nil work: ^BOOL (NSString **err) {
			MailMailbox *mb = [[MailStore sharedStore] mailboxWithID: mbid];
			return mb == nil || ([imap open: [mb name] error: err] &&
			    [imap setFlags: flag add: on uids: uids error: err]);
		}];
	}
	MailUpdateDockBadge();
}

- (void) moveMessages: (NSArray *)msgs toSpecial: (NSString *)special
{
	MailMailbox *dest = [self mailboxWithSpecial: special];
	if (dest == nil && [special isEqualToString: @"archive"])
		dest = [self mailboxWithSpecial: @"all"];	/* Gmail: archiving is leaving the Inbox for All Mail */
	[self moveMessages: msgs toMailbox: dest special: special];
}

- (void) moveMessages: (NSArray *)msgs toMailbox: (MailMailbox *)dest
{
	if (dest != nil)
		[self moveMessages: msgs toMailbox: dest special: nil];
}

- (BOOL) eraseMailboxWithSpecial: (NSString *)special
{
	MailMailbox *mb = [self mailboxWithSpecial: special];
	if (mb == nil) {
		return NO;
	}
	long long mbid = [mb mbid];
	[[MailStore sharedStore] clearMailbox: mbid];
	[[NSNotificationCenter defaultCenter] postNotificationName: MailMessagesChanged object: self
	    userInfo: [NSDictionary dictionaryWithObject: [NSNumber numberWithLongLong: mbid] forKey: @"Mailbox"]];
	[self run: NSLocalizedString(@"Erasing...", nil) work: ^BOOL (NSString **err) {
		MailMailbox *m = [[MailStore sharedStore] mailboxWithID: mbid];
		unsigned exists = 0;
		if (m == nil || ![imap select: [m name] uidValidity: NULL uidNext: NULL exists: &exists error: err]) {
			return m == nil;
		}
		return exists == 0 || [imap eraseSelectedMailbox: err];	/* (1:* of an empty mailbox is an error) */
	}];
	MailUpdateDockBadge();
	return YES;
}

/* special says what a missing destination means: "trash" deletes for good, "archive" and "junk" are errors */
- (void) moveMessages: (NSArray *)msgs toMailbox: (MailMailbox *)dest special: (NSString *)special
{
	MailStore *store = [MailStore sharedStore];
	if (dest == nil && ![special isEqualToString: @"trash"]) {
		/* nowhere to put them: say so, and touch nothing (a row removed here would not come back with the next sync) */
		NSString *e = ([special isEqualToString: @"junk"] ? NSLocalizedString(@"This account has no Junk mailbox.", nil)
		    : NSLocalizedString(@"This account has no Archive mailbox.", nil));
		[self begin: nil];
		[self end: e];
		return;
	}
	NSMutableDictionary *byMailbox = [NSMutableDictionary dictionary];
	NSEnumerator *e = [msgs objectEnumerator];
	MailMessageInfo *m;
	while ((m = [e nextObject]) != nil) {
		if (dest != nil && [m mbid] == [dest mbid] && ![special isEqualToString: @"trash"])
			continue;	/* already there */
		NSNumber *k = [NSNumber numberWithLongLong: [m mbid]];
		NSMutableArray *a = [byMailbox objectForKey: k];
		if (a == nil)
			[byMailbox setObject: (a = [NSMutableArray array]) forKey: k];
		[a addObject: [NSNumber numberWithUnsignedInt: [m uid]]];
		[store removeMessage: [m rowid]];
	}
	NSEnumerator *ke = [byMailbox keyEnumerator];
	NSNumber *k;
	NSString *destName = [[dest name] copy];
	long long destId = dest ? [dest mbid] : 0;
	NSString *what = [special isEqualToString: @"trash"] ? NSLocalizedString(@"Deleting...", nil) : [special isEqualToString: @"archive"] ? NSLocalizedString(@"Archiving...", nil)
	    : NSLocalizedString(@"Moving...", nil);
	while ((k = [ke nextObject]) != nil) {
		long long mbid = [k longLongValue];
		NSArray *uids = [byMailbox objectForKey: k];
		[[NSNotificationCenter defaultCenter] postNotificationName: MailMessagesChanged object: self
		    userInfo: [NSDictionary dictionaryWithObject: k forKey: @"Mailbox"]];
		[self runForUser: what work: ^BOOL (NSString **err) {
			MailMailbox *mb = [[MailStore sharedStore] mailboxWithID: mbid];
			if (mb == nil || ![imap open: [mb name] error: err])
				return mb == nil;
			if (destName == nil || mbid == destId) {
				/* no Trash (or deleting in the Trash): delete for good */
				if (destName == nil && ![special isEqualToString: @"trash"]) {
					*err = [special isEqualToString: @"junk"] ? NSLocalizedString(@"This account has no Junk mailbox.", nil)
					    : NSLocalizedString(@"This account has no Archive mailbox.", nil);
					return NO;
				}
				return [imap expungeUids: uids error: err];
			}
			if (![imap moveUids: uids to: destName error: err])
				return NO;
			/* the destination shows them once it is synced */
			[self syncLater: destId];
			return YES;
		}];
	}
	[destName autorelease];
	MailUpdateDockBadge();
}

/* ---- rules ---- */

/* On the queue, with mb selected: each message meets the rules in order (MailRules.h); the server first, then the
 * store. Returns NO only on a connection error. */
- (BOOL) q_applyRules: (NSArray *)infos inMailbox: (MailMailbox *)mb error: (NSString **)err
{
	NSArray *rules = MailRulesForAccount([account identifier]);
	MailStore *store = [MailStore sharedStore];
	NSMutableArray *seen = [NSMutableArray array], *flagged = [NSMutableArray array];
	NSMutableDictionary *moves = [NSMutableDictionary dictionary];	/* destination IMAP name -> uids */
	NSMutableDictionary *copies = [NSMutableDictionary dictionary];	/* the same, for copies, made before any move */
	NSMutableSet *sounds = [NSMutableSet set];	/* each sound once, however many messages call for it */
	NSEnumerator *e = [infos objectEnumerator];
	MailMessageInfo *m;
	NSString *trashName = [[self mailboxWithSpecial: @"trash"] name];
	while ((m = [e nextObject]) != nil) {
		NSEnumerator *re = [rules objectEnumerator];
		MailRule *r;
		NSNumber *u = [NSNumber numberWithUnsignedInt: [m uid]];
		/* before any rule: a blocked sender's mail goes to the Trash, a muted conversation's is marked read */
		if ([store isAddressBlocked: [m fromAddr]] && trashName != nil && ![trashName isEqualToString: [mb name]]) {
			NSMutableArray *a = [moves objectForKey: trashName];
			if (a == nil)
				[moves setObject: (a = [NSMutableArray array]) forKey: trashName];
			[a addObject: u];
			continue;
		}
		if ([store isThreadMuted: [m thread]] && [m isUnread])
			[seen addObject: u];
		while ((r = [re nextObject]) != nil) {
			if (![r matches: m account: [account identifier]])
				continue;
			NSString *dest = nil;
			if (r->action == MailRuleMarkRead)
				[seen addObject: u];
			else if (r->action == MailRuleFlag)
				[flagged addObject: u];
			else if (r->action == MailRuleColor)
				[store setColor: r->color forMessage: m];
			else if (r->action == MailRuleSound) {
				if (r->sound != nil) {
					[sounds addObject: r->sound];
				}
			}
			else if (r->action == MailRuleCopy) {
				if (r->mailbox != nil && ![r->mailbox isEqualToString: [mb name]]) {
					NSMutableArray *a = [copies objectForKey: r->mailbox];
					if (a == nil)
						[copies setObject: (a = [NSMutableArray array]) forKey: r->mailbox];
					if (![a containsObject: u])
						[a addObject: u];
				}
			} else if (r->action == MailRuleTrash)
				dest = [[self mailboxWithSpecial: @"trash"] name];
			else
				dest = r->mailbox;
			if (dest != nil && ![dest isEqualToString: [mb name]]) {
				NSMutableArray *a = [moves objectForKey: dest];
				if (a == nil)
					[moves setObject: (a = [NSMutableArray array]) forKey: dest];
				[a addObject: u];
			}
			if ([r endsRun])
				break;
		}
	}
	if ([sounds count]) {
		NSArray *play = [sounds allObjects];
		MailRunOnMain(^{
			NSEnumerator *se = [play objectEnumerator];
			NSString *snd;
			while ((snd = [se nextObject]) != nil) {
				MailPlaySoundNamed(snd);
			}
		});
	}
	if ([seen count]) {
		if (![imap setFlags: MailFlagSeen add: YES uids: seen error: err])
			return ![imap isConnected] ? NO : YES;
		NSDictionary *flags = [store flagsByUidInMailbox: [mb mbid]];
		e = [seen objectEnumerator];
		NSNumber *u;
		while ((u = [e nextObject]) != nil)
			[store setFlags: [[flags objectForKey: u] intValue] | MailFlagSeen forUid: [u unsignedIntValue] inMailbox: [mb mbid]];
	}
	if ([flagged count]) {
		if (![imap setFlags: MailFlagFlagged add: YES uids: flagged error: err])
			return ![imap isConnected] ? NO : YES;
		NSDictionary *flags = [store flagsByUidInMailbox: [mb mbid]];
		e = [flagged objectEnumerator];
		NSNumber *u;
		while ((u = [e nextObject]) != nil)
			[store setFlags: [[flags objectForKey: u] intValue] | MailFlagFlagged forUid: [u unsignedIntValue] inMailbox: [mb mbid]];
	}
	NSEnumerator *de = [copies keyEnumerator];
	NSString *dest;
	while ((dest = [de nextObject]) != nil) {
		if (![imap copyUids: [copies objectForKey: dest] to: dest error: err]) {
			if (![imap isConnected])
				return NO;
			NSLog(@"mail: a rule could not copy to %@: %@", dest, *err);
			*err = nil;
		}
	}
	de = [moves keyEnumerator];
	while ((dest = [de nextObject]) != nil) {
		NSArray *uids = [moves objectForKey: dest];
		if (![imap moveUids: uids to: dest error: err]) {
			if (![imap isConnected])
				return NO;
			NSLog(@"mail: a rule could not move to %@: %@", dest, *err);
			*err = nil;
			continue;
		}
		[store removeUids: uids inMailbox: [mb mbid]];
	}
	if (MailDebug() && ([seen count] || [flagged count] || [copies count] || [moves count]))
		NSLog(@"Mail: rules: %lu read, %lu flagged, copied to %@, moved to %@", (unsigned long)[seen count],
		    (unsigned long)[flagged count], [copies allKeys], [moves allKeys]);
	return YES;
}

- (void) applyRulesTo: (NSArray *)msgs
{
	NSMutableDictionary *byMailbox = [NSMutableDictionary dictionary];
	NSEnumerator *e = [msgs objectEnumerator];
	MailMessageInfo *m;
	while ((m = [e nextObject]) != nil) {
		NSNumber *k = [NSNumber numberWithLongLong: [m mbid]];
		NSMutableArray *a = [byMailbox objectForKey: k];
		if (a == nil)
			[byMailbox setObject: (a = [NSMutableArray array]) forKey: k];
		[a addObject: m];
	}
	NSEnumerator *ke = [byMailbox keyEnumerator];
	NSNumber *k;
	while ((k = [ke nextObject]) != nil) {
		NSArray *mine = [[byMailbox objectForKey: k] retain];
		long long mbid = [k longLongValue];
		[self run: NSLocalizedString(@"Applying rules...", nil) work: ^BOOL (NSString **err) {
			MailMailbox *mb = [[MailStore sharedStore] mailboxWithID: mbid];
			BOOL ok = mb == nil || ([imap open: [mb name] error: err] &&
			    [self q_applyRules: mine inMailbox: mb error: err]);
			[self postMessagesChanged: mbid];
			return ok;
		}];
		[mine autorelease];
	}
}

/* Undo of a move: the messages found again in dest by Message-ID (their UIDs there are new) and moved back */
- (void) moveBackMessageIDs: (NSArray *)ids from: (MailMailbox *)dest to: (MailMailbox *)src
{
	if ([ids count] == 0 || dest == nil || src == nil)
		return;
	NSArray *mids = [ids copy];
	NSString *dn = [[dest name] copy], *sn = [[src name] copy];
	long long did = [dest mbid], sid = [src mbid];
	[self runForUser: NSLocalizedString(@"Undoing...", nil) work: ^BOOL (NSString **err) {
		if (![imap select: dn uidValidity: NULL uidNext: NULL exists: NULL error: err])
			return NO;
		NSMutableArray *uids = [NSMutableArray array];
		NSEnumerator *e = [mids objectEnumerator];
		NSString *mid;
		while ((mid = [e nextObject]) != nil) {
			NSArray *u = [imap uidsWithMessageID: mid error: err];
			if (u == nil)
				return NO;
			[uids addObjectsFromArray: u];
		}
		if ([uids count] && ![imap moveUids: uids to: sn error: err])
			return NO;
		[[MailStore sharedStore] removeUids: uids inMailbox: did];
		[self postMessagesChanged: did];
		[self syncLater: sid];
		return YES;
	}];
	[mids autorelease];
	[dn autorelease];
	[sn autorelease];
}

- (BOOL) isGmail
{
	NSString *h = [[account imapHost] lowercaseString];
	return [h hasSuffix: @"gmail.com"] || [h hasSuffix: @"googlemail.com"];
}

- (void) copyMessages: (NSArray *)msgs toMailbox: (MailMailbox *)dest
{
	NSMutableDictionary *byMailbox = [NSMutableDictionary dictionary];
	NSEnumerator *e = [msgs objectEnumerator];
	MailMessageInfo *m;
	while ((m = [e nextObject]) != nil) {
		if ([m mbid] == [dest mbid])
			continue;
		NSNumber *k = [NSNumber numberWithLongLong: [m mbid]];
		NSMutableArray *a = [byMailbox objectForKey: k];
		if (a == nil)
			[byMailbox setObject: (a = [NSMutableArray array]) forKey: k];
		[a addObject: [NSNumber numberWithUnsignedInt: [m uid]]];
	}
	NSString *dn = [[dest name] copy];
	long long did = [dest mbid];
	NSEnumerator *ke = [byMailbox keyEnumerator];
	NSNumber *k;
	while ((k = [ke nextObject]) != nil) {
		long long mbid = [k longLongValue];
		NSArray *uids = [byMailbox objectForKey: k];
		[self runForUser: [self isGmail] ? NSLocalizedString(@"Labelling...", nil) : NSLocalizedString(@"Copying...", nil) work: ^BOOL (NSString **err) {
			MailMailbox *mb = [[MailStore sharedStore] mailboxWithID: mbid];
			if (mb == nil || ![imap open: [mb name] error: err] ||
			    ![imap copyUids: uids to: dn error: err])
				return mb == nil;
			[self syncLater: did];
			return YES;
		}];
	}
	[dn autorelease];
}

- (void) labelsOf: (MailMessageInfo *)m completion: (void (^)(NSArray *labels))done
{
	if (![self isGmail]) {
		done(nil);
		return;
	}
	void (^cb)(NSArray *) = [done copy];
	long long mbid = [m mbid];
	unsigned uid = [m uid];
	dispatch_async(UQ, ^{
		NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
		NSString *err = nil;
		MailMailbox *mb = [[MailStore sharedStore] mailboxWithID: mbid];
		NSArray *labels = nil;
		if (mb && [imap connect: &err] && [imap open: [mb name] error: &err])
			labels = [imap gmailLabelsOf: uid error: &err];
		[labels retain];
		MailRunOnMain(^{ cb(labels); [cb release]; [labels release]; });
		[pool release];
	});
}

- (MailMailbox *) mailboxNamed: (NSString *)display
{
	NSEnumerator *e = [[[MailStore sharedStore] mailboxesForAccount: [account identifier]] objectEnumerator];
	MailMailbox *m;
	while ((m = [e nextObject]) != nil)
		if ([m depth] == 0 && [[m displayName] isEqualToString: display])
			return m;
	return nil;
}

- (void) moveMessages: (NSArray *)msgs toNamedMailbox: (NSString *)name
{
	MailMailbox *dest = [self mailboxNamed: name];
	if (dest != nil) {
		[self moveMessages: msgs toMailbox: dest];
		return;
	}
	/* made first, then the move */
	NSArray *keep = [msgs retain];
	NSString *n = [name copy];
	[self run: [NSString stringWithFormat: NSLocalizedString(@"Making %@...", nil), name] work: ^BOOL (NSString **err) {
		char d;
		NSString *full = [[self q_newMailboxPrefix: &d] stringByAppendingString: MailEncodeMailboxName(n)];
		BOOL ok = [imap createMailbox: full error: err] && [self q_refreshMailboxes: err];
		MailRunOnMain(^{
			MailMailbox *made = [self mailboxNamed: n];
			if (made != nil)
				[self moveMessages: keep toMailbox: made];
			[keep release];
			[n release];
		});
		return ok;
	}];
}

- (void) moveBackFromNamed: (NSString *)fromDisplayName messageIDs: (NSArray *)ids toNamed: (NSString *)imapName markUnread: (BOOL)unread
{
	MailMailbox *from = [self mailboxNamed: fromDisplayName];
	if (from == nil || [ids count] == 0)
		return;
	NSArray *mids = [ids copy];
	NSString *fn = [[from name] copy], *tn = [imapName copy];
	long long fid = [from mbid];
	[self run: NSLocalizedString(@"Bringing back...", nil) work: ^BOOL (NSString **err) {
		if (![imap select: fn uidValidity: NULL uidNext: NULL exists: NULL error: err])
			return NO;
		NSMutableArray *uids = [NSMutableArray array];
		NSEnumerator *e = [mids objectEnumerator];
		NSString *mid;
		while ((mid = [e nextObject]) != nil) {
			NSArray *u = [imap uidsWithMessageID: mid error: err];
			if (u == nil)
				return NO;
			[uids addObjectsFromArray: u];
		}
		if ([uids count] && ![imap moveUids: uids to: tn error: err])
			return NO;
		[[MailStore sharedStore] removeUids: uids inMailbox: fid];
		[self postMessagesChanged: fid];
		if (![imap select: tn uidValidity: NULL uidNext: NULL exists: NULL error: err])
			return NO;
		if (unread) {
			NSMutableArray *back = [NSMutableArray array];
			e = [mids objectEnumerator];
			while ((mid = [e nextObject]) != nil)
				[back addObjectsFromArray: [imap uidsWithMessageID: mid error: err]];
			if ([back count])
				[imap setFlags: MailFlagSeen add: NO uids: back error: err];
		}
		NSEnumerator *me = [[[MailStore sharedStore] mailboxesForAccount: [account identifier]] objectEnumerator];
		MailMailbox *m;
		while ((m = [me nextObject]) != nil)
			if ([[m name] isEqualToString: tn])
				return [self q_sync: m error: err];
		return YES;
	}];
	[mids autorelease];
	[fn autorelease];
	[tn autorelease];
}

/* ---- mailboxes ---- */

/* the prefix new top-level mailboxes need: "INBOX." on servers whose folders all live under the Inbox */
- (NSString *) q_newMailboxPrefix: (char *)delim
{
	NSArray *all = [[MailStore sharedStore] mailboxesForAccount: [account identifier]];
	NSEnumerator *e = [all objectEnumerator];
	MailMailbox *m;
	char d = '/';
	BOOL allUnderInbox = YES, any = NO;
	while ((m = [e nextObject]) != nil) {
		if (m->delimiter)
			d = m->delimiter;
		if ([[m special] isEqualToString: @"inbox"])
			continue;
		any = YES;
		if (![[[m name] uppercaseString] hasPrefix: [NSString stringWithFormat: @"INBOX%c", m->delimiter ? m->delimiter : '/']])
			allUnderInbox = NO;
	}
	*delim = d;
	return any && allUnderInbox ? [NSString stringWithFormat: @"INBOX%c", d] : @"";
}

- (void) createMailboxNamed: (NSString *)display
{
	NSString *n = [display copy];
	[self run: NSLocalizedString(@"Creating the mailbox...", nil) work: ^BOOL (NSString **err) {
		char d;
		NSString *full = [[self q_newMailboxPrefix: &d] stringByAppendingString: MailEncodeMailboxName(n)];
		return [imap createMailbox: full error: err] && [self q_refreshMailboxes: err];
	}];
	[n autorelease];
}

- (void) renameMailbox: (MailMailbox *)mb to: (NSString *)display
{
	if (mb == nil || [mb special] != nil)
		return;
	NSString *old = [[mb name] copy];
	char delim = mb->delimiter;
	NSString *n = [display copy];
	[self run: NSLocalizedString(@"Renaming the mailbox...", nil) work: ^BOOL (NSString **err) {
		/* the same parent, a new last component */
		NSRange r = delim ? [old rangeOfString: [NSString stringWithFormat: @"%c", delim] options: NSBackwardsSearch]
		                  : NSMakeRange(NSNotFound, 0);
		NSString *parent = r.location != NSNotFound ? [old substringToIndex: r.location + 1] : @"";
		return [imap renameMailbox: old to: [parent stringByAppendingString: MailEncodeMailboxName(n)] error: err] &&
		    [self q_refreshMailboxes: err];
	}];
	[old autorelease];
	[n autorelease];
}

- (void) deleteMailbox: (MailMailbox *)mb
{
	if (mb == nil || [mb special] != nil)
		return;
	NSString *old = [[mb name] copy];
	[self run: NSLocalizedString(@"Deleting the mailbox...", nil) work: ^BOOL (NSString **err) {
		return [imap deleteMailbox: old error: err] && [self q_refreshMailboxes: err];
	}];
	[old autorelease];
}

/* ---- older mail, search, drafts ---- */

- (BOOL) hasOlderMessagesIn: (MailMailbox *)mb
{
	return mb != nil && [mb selectable] && ![complete containsObject: [NSNumber numberWithLongLong: [mb mbid]]];
}

- (void) loadOlderMessagesIn: (MailMailbox *)mb count: (int)count completion: (void (^)(int added))done
{
	void (^cb)(int) = [done copy];
	long long mbid = [mb mbid];
	NSString *name = [[mb name] copy];
	__block int added = 0;
	[self run: NSLocalizedString(@"Getting older messages...", nil) work: ^BOOL (NSString **err) {
		MailStore *store = [MailStore sharedStore];
		added = 0;
		if (![imap select: name uidValidity: NULL uidNext: NULL exists: NULL error: err])
			return NO;
		unsigned lowest = [store minUidInMailbox: mbid];
		NSArray *older = lowest ? [imap uidsBelow: lowest error: err] : [imap uidsAbove: 0 error: err];
		if (older == nil)
			return NO;
		if ([older count] > (NSUInteger)count)
			older = [older subarrayWithRange: NSMakeRange([older count] - count, count)];
		if ([older count] == 0) {
			MailRunOnMain(^{ [complete addObject: [NSNumber numberWithLongLong: mbid]]; });
		} else {
			NSArray *infos = [imap fetchHeaders: [[older reverseObjectEnumerator] allObjects] mailbox: mbid error: err];
			if (infos == nil)
				return NO;
			[store addMessages: infos];
			added = (int)[infos count];
			[self postMessagesChanged: mbid];
		}
		return YES;
	}];
	/* the completion after the work: queued behind it on the same queue */
	dispatch_async(Q, ^{
		int n = added;
		MailRunOnMain(^{ if (cb) cb(n); [cb release]; [name release]; });
	});
}

- (void) searchServer: (NSString *)text inMailbox: (MailMailbox *)mb completion: (void (^)(NSArray *uids, NSString *err))done
{
	void (^cb)(NSArray *, NSString *) = [done copy];
	long long mbid = [mb mbid];
	NSString *name = [[mb name] copy], *q = [text copy];
	dispatch_async(UQ, ^{
		NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
		NSString *err = nil;
		NSArray *uids = nil;
		int attempt;
		for (attempt = 0; attempt < 2 && uids == nil; attempt++) {
			err = nil;
			if ([imap connect: &err] && [imap select: name uidValidity: NULL uidNext: NULL exists: NULL error: &err])
				uids = [imap uidsMatchingText: q error: &err];
			if (uids == nil && [imap isConnected])
				break;
		}
		if (uids != nil) {
			/* matches we have no row for (older than what was synced): their headers, the newest 200 */
			NSDictionary *known = [[MailStore sharedStore] flagsByUidInMailbox: mbid];
			NSMutableArray *missing = [NSMutableArray array];
			NSEnumerator *e = [uids reverseObjectEnumerator];
			NSNumber *u;
			while ((u = [e nextObject]) != nil && [missing count] < 200)
				if ([known objectForKey: u] == nil)
					[missing addObject: u];
			if ([missing count]) {
				NSArray *infos = [imap fetchHeaders: missing mailbox: mbid error: &err];
				if (infos != nil)
					[[MailStore sharedStore] addMessages: infos];
			}
		}
		[uids retain];
		[err retain];
		MailRunOnMain(^{
			cb(uids, uids ? nil : err);
			[cb release];
			[uids release];
			[err release];
			[name release];
			[q release];
		});
		[pool release];
	});
}

/* the Drafts mailbox, created on the server when the account has none */
- (MailMailbox *) q_draftsMailbox: (NSString **)err
{
	MailMailbox *d = [self mailboxWithSpecial: @"drafts"];
	if (d != nil)
		return d;
	if (![imap createMailbox: @"Drafts" error: err] || ![self q_refreshMailboxes: err])
		return nil;
	d = [self mailboxWithSpecial: @"drafts"];
	if (d == nil)
		*err = NSLocalizedString(@"The Drafts mailbox could not be made.", nil);
	return d;
}

/* removes the copies of a draft (by its Message-ID) from Drafts, here and on the server */
- (BOOL) q_removeDraft: (NSString *)mid from: (MailMailbox *)d error: (NSString **)err
{
	if (mid == nil)
		return YES;
	if (![imap select: [d name] uidValidity: NULL uidNext: NULL exists: NULL error: err])
		return NO;
	NSArray *uids = [imap uidsWithMessageID: mid error: err];
	if (uids == nil)
		return NO;
	if ([uids count] == 0)
		return YES;
	if (![imap expungeUids: uids error: err])
		return NO;
	[[MailStore sharedStore] removeUids: uids inMailbox: [d mbid]];
	[self postMessagesChanged: [d mbid]];
	return YES;
}

- (void) saveDraft: (NSData *)raw replacing: (NSString *)oldId completion: (void (^)(NSString *err))done
{
	void (^cb)(NSString *) = [done copy];
	NSString *old = [oldId copy];
	[raw retain];
	__block NSString *failure = nil;
	[self run: NSLocalizedString(@"Saving draft...", nil) work: ^BOOL (NSString **err) {
		MailMailbox *d = [self q_draftsMailbox: err];
		failure = nil;
		if (d == nil || ![imap appendMessage: raw to: [d name] flags: MailFlagDraft | MailFlagSeen error: err]) {
			failure = [*err retain];
			return NO;
		}
		/* the new copy is there: the old one can go */
		[self q_removeDraft: old from: d error: err];
		return [self q_sync: d error: err];
	}];
	dispatch_async(Q, ^{
		NSString *f = failure;
		MailRunOnMain(^{
			if (cb) cb(f);
			[cb release];
			[f release];
			[old release];
			[raw release];
		});
	});
}

- (void) importMessages: (NSArray *)raws intoMailboxNamed: (NSString *)display
    completion: (void (^)(NSUInteger imported, NSString *err))done
{
	void (^cb)(NSUInteger, NSString *) = [done copy];
	NSArray *msgs = [raws copy];
	NSString *n = [display copy];
	/* where it got to: a retry after a lost connection goes on from there, appending nothing twice */
	__block NSUInteger next = 0;
	__block NSString *failure = nil;
	__block NSString *full = nil;
	[self run: [NSString stringWithFormat: NSLocalizedString(@"Importing %lu messages...", nil), (unsigned long)[msgs count]] work: ^BOOL (NSString **err) {
		if (full == nil) {
			char d;
			full = [[[self q_newMailboxPrefix: &d] stringByAppendingString: MailEncodeMailboxName(n)] retain];
			/* it may be there from an earlier import: the messages then go in with the others */
			NSString *ignored = nil;
			[imap createMailbox: full error: &ignored];
		}
		for (; next < [msgs count]; next++) {
			if (![imap appendMessage: [msgs objectAtIndex: next] to: full flags: MailFlagSeen keepingDate: YES error: err]) {
				[failure release];
				failure = [*err retain];
				return NO;
			}
		}
		[failure release];
		failure = nil;
		return [self q_refreshMailboxes: err];
	}];
	dispatch_async(Q, ^{
		NSString *f = failure;
		NSUInteger count = next;
		MailRunOnMain(^{
			if (cb) cb(count, f);
			[cb release];
			[f release];
			[full release];
			[msgs release];
			[n release];
		});
	});
}

- (void) deleteDraft: (NSString *)mid
{
	if (mid == nil)
		return;
	NSString *m = [mid copy];
	[self run: nil work: ^BOOL (NSString **err) {
		MailMailbox *d = [self mailboxWithSpecial: @"drafts"];
		return d == nil || [self q_removeDraft: m from: d error: err];
	}];
	[m autorelease];
}

- (void) replaceMessages: (NSArray *)msgs withData: (NSArray *)raws completion: (void (^)(NSString *err))done
{
	void (^cb)(NSString *) = [done copy];
	NSArray *ms = [msgs copy], *rs = [raws copy];
	/* where it got to: a retry after a lost connection adds no copy twice */
	__block NSUInteger next = 0;
	__block NSString *failure = nil;
	long long mbid = [[ms lastObject] mbid];
	[self run: NSLocalizedString(@"Removing attachments...", nil) work: ^BOOL (NSString **err) {
		MailStore *store = [MailStore sharedStore];
		MailMailbox *mb = [store mailboxWithID: mbid];
		[failure release];
		failure = nil;
		if (mb == nil) {
			return YES;
		}
		for (; next < [ms count]; next++) {
			MailMessageInfo *m = [ms objectAtIndex: next];
			if (![imap appendMessage: [rs objectAtIndex: next] to: [mb name] flags: [m flags] & ~MailFlagDeleted
			    keepingDate: YES error: err]) {
				failure = [*err retain];
				return NO;
			}
		}
		/* every new copy is there: the old ones can go */
		NSArray *uids = [ms valueForKey: @"uid"];
		if (![imap select: [mb name] uidValidity: NULL uidNext: NULL exists: NULL error: err] ||
		    ![imap expungeUids: uids error: err]) {
			failure = [*err retain];
			return NO;
		}
		[store removeUids: uids inMailbox: mbid];
		[self postMessagesChanged: mbid];
		return [self q_sync: mb error: err];
	}];
	dispatch_async(Q, ^{
		NSString *f = failure;
		MailRunOnMain(^{
			if (cb) cb(f);
			[cb release];
			[f release];
			[ms release];
			[rs release];
		});
	});
}

- (void) sendMessage: (NSData *)raw recipients: (NSArray *)rcpts replyingTo: (MailMessageInfo *)orig
          forwarding: (NSArray *)forwarded completion: (void (^)(NSString *err))done
{
	void (^cb)(NSString *) = [done copy];
	[raw retain];
	[rcpts retain];
	[orig retain];
	[forwarded retain];
	[self begin: NSLocalizedString(@"Sending...", nil)];
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
		NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
		NSString *err = nil;
		/* the recipients get it without the Bcc; the Sent copy keeps it, so one sees whom one copied */
		BOOL ok = MailSendMessage(account, MailMessageWithoutBcc(raw), rcpts, &err);
		[err retain];
		[self end: nil];
		MailRunOnMain(^{
			cb(ok ? nil : err);
			[cb release];
			[err release];
		});
		if (ok) {
			/* the Sent copy (Gmail files sent mail itself) and \Answered on the original */
			BOOL gmail = [[[account imapHost] lowercaseString] hasSuffix: @"gmail.com"];
			MailMailbox *sent = [self mailboxWithSpecial: @"sent"];
			if (sent != nil && !gmail) {
				NSString *sentName = [sent name];
				[self run: nil work: ^BOOL (NSString **e2) {
					return [imap appendMessage: raw to: sentName flags: MailFlagSeen error: e2];
				}];
			}
			if (orig != nil)
				MailRunOnMain(^{ [self setFlag: MailFlagAnswered on: YES forMessages: [NSArray arrayWithObject: orig]]; });
			if ([forwarded count] > 0)
				MailRunOnMain(^{ [self setFlag: MailFlagForwarded on: YES forMessages: forwarded]; });
		}
		[raw release];
		[rcpts release];
		[orig release];
		[forwarded release];
		[pool release];
	});
}

@end
