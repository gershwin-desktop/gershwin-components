/* MailIMAP: one IMAP connection over libetpan (see MailIMAP.h). */
#import "MailIMAP.h"
#import "MailStore.h"
#import "MailUtil.h"
#import "MailOAuth.h"
#import "MailMessage.h"
#include "MailTLS.h"
#include <libetpan/libetpan-config.h>
#include <libetpan/mailimap.h>
#include <libetpan/idle.h>
#include <libetpan/uidplus.h>
#include <libetpan/mailimap_oauth2.h>
#include <libetpan/xgmlabels.h>
#include <libetpan/condstore.h>
#include <libetpan/mailimf.h>
#include <errno.h>
#include <poll.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define IMAP ((mailimap *)imap)
#define TIMEOUT 60
#define FETCH_BATCH 100

static NSString *
imap_error(mailimap *s, int r, NSString *what)
{
	const char *resp = s ? s->imap_response : NULL;
	if (resp != NULL && *resp)
		return [NSString stringWithFormat: @"%@: %s", what, resp];
	switch (r) {
	case MAILIMAP_ERROR_STREAM: return [NSString stringWithFormat: NSLocalizedString(@"%@: the connection was lost.", nil), what];
	case MAILIMAP_ERROR_PARSE: return [NSString stringWithFormat: NSLocalizedString(@"%@: the server's answer could not be read.", nil), what];
	case MAILIMAP_ERROR_LOGIN: return @"The server refused the user name or password.";
	case MAILIMAP_ERROR_MEMORY: return NSLocalizedString(@"Out of memory.", nil);
	default: return [NSString stringWithFormat: NSLocalizedString(@"%@ failed (libetpan error %d).", nil), what, r];
	}
}

/* SEARCH DELETED (libetpan has no helper for it) */
static struct mailimap_search_key *
search_key_deleted(void)
{
	return mailimap_search_key_new(MAILIMAP_SEARCH_KEY_DELETED, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL,
	    NULL, NULL, NULL, NULL, NULL, NULL, 0, NULL, NULL, NULL, NULL, NULL, NULL, 0, NULL, NULL, NULL);
}

static void
logger(mailimap *s, int type, const char *str, size_t size, void *ctx)
{
	const char *dir;
	switch (type) {
	case MAILSTREAM_LOG_TYPE_DATA_RECEIVED: dir = "S:"; break;
	case MAILSTREAM_LOG_TYPE_DATA_SENT: dir = "C:"; break;
	case MAILSTREAM_LOG_TYPE_DATA_SENT_PRIVATE: fprintf(stderr, "imap C: <private data>\n"); return;
	default: return;
	}
	/* long literals (message bodies) are cut */
	fprintf(stderr, "imap %s %.*s%s", dir, (int)(size > 400 ? 400 : size), str, size > 400 ? "...\n" : "");
}

/* seconds since 1970 for a civil date and time at a UTC offset given as +hhmm */
static NSDate *
make_date(int y, int mo, int d, int h, int mi, int s, int zone)
{
	if (y < 1970 || mo < 1 || mo > 12 || d < 1)
		return nil;
	/* days from civil (Howard Hinnant's algorithm) */
	int yy = y - (mo <= 2);
	int era = (yy >= 0 ? yy : yy - 399) / 400;
	unsigned yoe = (unsigned)(yy - era * 400);
	unsigned doy = (153 * (mo + (mo > 2 ? -3 : 9)) + 2) / 5 + d - 1;
	unsigned doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
	long long days = (long long)era * 146097 + doe - 719468;
	int sign = zone < 0 ? -1 : 1, az = zone * sign;
	long long off = sign * ((az / 100) * 3600 + (az % 100) * 60);
	return [NSDate dateWithTimeIntervalSince1970: (double)(days * 86400 + h * 3600 + mi * 60 + s - off)];
}

static NSString *
format_address(struct mailimap_address *a)
{
	NSString *addr;
	if (a->ad_mailbox_name == NULL)
		return nil;	/* group syntax markers */
	addr = a->ad_host_name ? [NSString stringWithFormat: @"%s@%s", a->ad_mailbox_name, a->ad_host_name]
	                       : [NSString stringWithUTF8String: a->ad_mailbox_name];
	/* quoted where needed: these lists are split at their commas again (Reply All, Previous Recipients) */
	return MailFormatAddress(MailDecodeHeader(a->ad_personal_name), addr);
}

static NSString *
format_list(clist *l)
{
	NSMutableArray *r = [NSMutableArray array];
	clistiter *it;
	if (l == NULL)
		return nil;
	for (it = clist_begin(l); it != NULL; it = clist_next(it)) {
		NSString *s = format_address(clist_content(it));
		if (s != nil)
			[r addObject: s];
	}
	return [r count] ? [r componentsJoinedByString: @", "] : nil;
}

static int
flags_from_fetch(struct mailimap_msg_att_dynamic *dyn)
{
	int f = 0;
	clistiter *it;
	if (dyn == NULL || dyn->att_list == NULL)
		return 0;
	for (it = clist_begin(dyn->att_list); it != NULL; it = clist_next(it)) {
		struct mailimap_flag_fetch *ff = clist_content(it);
		if (ff->fl_type != MAILIMAP_FLAG_FETCH_OTHER || ff->fl_flag == NULL)
			continue;
		switch (ff->fl_flag->fl_type) {
		case MAILIMAP_FLAG_SEEN: f |= MailFlagSeen; break;
		case MAILIMAP_FLAG_ANSWERED: f |= MailFlagAnswered; break;
		case MAILIMAP_FLAG_FLAGGED: f |= MailFlagFlagged; break;
		case MAILIMAP_FLAG_DELETED: f |= MailFlagDeleted; break;
		case MAILIMAP_FLAG_DRAFT: f |= MailFlagDraft; break;
		case MAILIMAP_FLAG_KEYWORD:
			if (ff->fl_flag->fl_data.fl_keyword != NULL && strcasecmp(ff->fl_flag->fl_data.fl_keyword, "$Forwarded") == 0) {
				f |= MailFlagForwarded;
			}
			break;
		}
	}
	return f;
}

static struct mailimap_flag_list *
flag_list(int flags)
{
	struct mailimap_flag_list *l = mailimap_flag_list_new_empty();
	if (flags & MailFlagSeen) mailimap_flag_list_add(l, mailimap_flag_new_seen());
	if (flags & MailFlagAnswered) mailimap_flag_list_add(l, mailimap_flag_new_answered());
	if (flags & MailFlagFlagged) mailimap_flag_list_add(l, mailimap_flag_new_flagged());
	if (flags & MailFlagDeleted) mailimap_flag_list_add(l, mailimap_flag_new_deleted());
	if (flags & MailFlagDraft) mailimap_flag_list_add(l, mailimap_flag_new_draft());
	if (flags & MailFlagForwarded) mailimap_flag_list_add(l, mailimap_flag_new_flag_keyword(strdup("$Forwarded")));
	return l;
}

static struct mailimap_set *
uid_set(NSArray *uids)
{
	struct mailimap_set *set = mailimap_set_new_empty();
	NSEnumerator *e = [uids objectEnumerator];
	NSNumber *u;
	while ((u = [e nextObject]) != nil)
		mailimap_set_add_single(set, [u unsignedIntValue]);
	return set;
}

static NSArray *
uids_from_search(clist *res)
{
	NSMutableArray *r = [NSMutableArray array];
	clistiter *it;
	for (it = clist_begin(res); it != NULL; it = clist_next(it))
		[r addObject: [NSNumber numberWithUnsignedInt: *(uint32_t *)clist_content(it)]];
	return r;
}

@implementation MailIMAP

- (id) initWithAccount: (MailAccount *)a
{
	if ((self = [super init]) != nil)
		account = [a retain];
	return self;
}

- (void) dealloc
{
	[self disconnect];
	[account release];
	[selected release];
	[super dealloc];
}

- (BOOL) isConnected
{
	return imap != NULL;
}

- (void) disconnect
{
	if (imap != NULL) {
		mailimap_logout(IMAP);
		mailimap_free(IMAP);
		imap = NULL;
	}
	DESTROY(selected);
}

/* a stream error leaves the session unusable: drop it so the next call reconnects */
- (void) failed: (int)r
{
	if (r == MAILIMAP_ERROR_STREAM || r == MAILIMAP_ERROR_PARSE || r == MAILIMAP_ERROR_CONNECTION_REFUSED) {
		mailimap_free(IMAP);
		imap = NULL;
		DESTROY(selected);
	}
}

- (BOOL) connect: (NSString **)err
{
	char e[256];
	mailstream *s;
	mailimap *m;
	int r;
	BOOL tls = [account imapSecurity] == MailSecurityTLS;

	if (imap != NULL)
		return YES;
	if ([[account imapHost] length] == 0) {
		*err = NSLocalizedString(@"No incoming mail server is set for this account.", nil);
		return NO;
	}
	s = mail_tls_connect([[account imapHost] UTF8String], [account imapPort], tls, TIMEOUT, e, sizeof(e));
	if (s == NULL) {
		*err = [NSString stringWithUTF8String: e];
		return NO;
	}
	m = mailimap_new(0, NULL);
	mailimap_set_timeout(m, TIMEOUT);
	if (MailDebug())
		mailimap_set_logger(m, logger, NULL);
	r = mailimap_connect(m, s);
	if (r != MAILIMAP_NO_ERROR_AUTHENTICATED && r != MAILIMAP_NO_ERROR_NON_AUTHENTICATED) {
		*err = imap_error(m, r, [NSString stringWithFormat: NSLocalizedString(@"Connecting to %@", nil), [account imapHost]]);
		mailimap_free(m);	/* frees the stream too */
		return NO;
	}
	if ([account imapSecurity] == MailSecuritySTARTTLS) {
		r = mailimap_starttls(m);
		if (r != MAILIMAP_NO_ERROR || mail_tls_starttls(m->imap_stream, [[account imapHost] UTF8String], e, sizeof(e)) != 0) {
			*err = r != MAILIMAP_NO_ERROR ? imap_error(m, r, @"STARTTLS") : [NSString stringWithUTF8String: e];
			mailimap_free(m);
			return NO;
		}
	}
	if ([account usesOAuth]) {
		/* XOAUTH2 with an access token; a refused one is renewed once */
		int attempt;
		r = MAILIMAP_ERROR_LOGIN;
		for (attempt = 0; attempt < 2 && r != MAILIMAP_NO_ERROR; attempt++) {
			NSString *tok = [MailOAuth accessTokenForAccount: account error: err];
			if (tok == nil) {
				mailimap_free(m);
				return NO;
			}
			r = mailimap_oauth2_authenticate(m, [[account imapUser] UTF8String], [tok UTF8String]);
			if (r != MAILIMAP_NO_ERROR)
				[MailOAuth forgetAccessTokenForAccount: account];
			if (r == MAILIMAP_ERROR_STREAM || r == MAILIMAP_ERROR_PARSE)
				break;
		}
	} else
		r = mailimap_login(m, [[account imapUser] UTF8String], [[account password] UTF8String]);
	if (r != MAILIMAP_NO_ERROR) {
		*err = r == MAILIMAP_ERROR_LOGIN && m->imap_response && *m->imap_response
		    ? [NSString stringWithFormat: @"Login failed: %s", m->imap_response] : imap_error(m, r, @"Login");
		mailimap_free(m);
		return NO;
	}
	/* the capabilities after login (they change) */
	struct mailimap_capability_data *caps = NULL;
	if (mailimap_capability(m, &caps) == MAILIMAP_NO_ERROR && caps != NULL)
		mailimap_capability_data_free(caps);
	imap = m;
	return YES;
}

- (BOOL) hasCapability: (NSString *)cap
{
	return imap != NULL && mailimap_has_extension(IMAP, (char *)[cap UTF8String]);
}

- (NSArray *) listMailboxes: (NSString **)err
{
	clist *list = NULL;
	clistiter *it;
	NSMutableArray *r = [NSMutableArray array];
	int rc;
	if (![self connect: err])
		return nil;
	rc = mailimap_list(IMAP, "", "*", &list);
	if (rc != MAILIMAP_NO_ERROR) {
		*err = imap_error(IMAP, rc, NSLocalizedString(@"Listing mailboxes", nil));
		[self failed: rc];
		return nil;
	}
	for (it = clist_begin(list); it != NULL; it = clist_next(it)) {
		struct mailimap_mailbox_list *mb = clist_content(it);
		NSString *name = [NSString stringWithUTF8String: mb->mb_name];
		NSString *special = nil;
		BOOL selectable = YES;
		if ([name caseInsensitiveCompare: @"INBOX"] == NSOrderedSame) {
			name = @"INBOX";
			special = @"inbox";
		}
		if (mb->mb_flag != NULL) {
			if (mb->mb_flag->mbf_type == MAILIMAP_MBX_LIST_FLAGS_SFLAG && mb->mb_flag->mbf_sflag == MAILIMAP_MBX_LIST_SFLAG_NOSELECT)
				selectable = NO;
			clistiter *oi;
			for (oi = clist_begin(mb->mb_flag->mbf_oflags); oi != NULL; oi = clist_next(oi)) {
				struct mailimap_mbx_list_oflag *of = clist_content(oi);
				if (of->of_type != MAILIMAP_MBX_LIST_OFLAG_FLAG_EXT || of->of_flag_ext == NULL)
					continue;
				/* RFC 6154 SPECIAL-USE attributes (Gmail sends them in a plain LIST) */
				NSString *f = [[NSString stringWithUTF8String: of->of_flag_ext] lowercaseString];
				if ([f isEqualToString: @"noselect"] || [f isEqualToString: @"nonexistent"])
					selectable = NO;
				else if (special == nil && ([f isEqualToString: @"sent"] || [f isEqualToString: @"drafts"] ||
				    [f isEqualToString: @"trash"] || [f isEqualToString: @"junk"] || [f isEqualToString: @"archive"] ||
				    [f isEqualToString: @"all"] || [f isEqualToString: @"flagged"]))
					special = f;
			}
		}
		[r addObject: [NSDictionary dictionaryWithObjectsAndKeys:
		    name, @"Name",
		    mb->mb_delimiter ? [NSString stringWithFormat: @"%c", mb->mb_delimiter] : @"", @"Delimiter",
		    [NSNumber numberWithBool: selectable], @"Selectable",
		    special, @"Special",	/* last: nil ends the list */
		    nil]];
	}
	mailimap_list_result_free(list);
	/* servers without SPECIAL-USE: the usual names */
	NSDictionary *byName = [NSDictionary dictionaryWithObjectsAndKeys:	/* object, key */
	    @"sent", @"sent", @"sent", @"sent messages", @"sent", @"sent items", @"sent", @"sent mail",
	    @"drafts", @"drafts", @"trash", @"trash", @"trash", @"deleted messages", @"trash", @"deleted items",
	    @"junk", @"junk", @"junk", @"spam", @"archive", @"archive", nil];
	NSMutableSet *have = [NSMutableSet set];
	NSEnumerator *e = [r objectEnumerator];
	NSDictionary *d;
	while ((d = [e nextObject]) != nil)
		if ([d objectForKey: @"Special"])
			[have addObject: [d objectForKey: @"Special"]];
	NSUInteger i;
	for (i = 0; i < [r count]; i++) {
		d = [r objectAtIndex: i];
		NSString *leaf = [[[[d objectForKey: @"Name"] componentsSeparatedByString: [d objectForKey: @"Delimiter"]] lastObject] lowercaseString];
		NSString *sp = [byName objectForKey: leaf];
		if ([d objectForKey: @"Special"] == nil && sp != nil && ![have containsObject: sp]) {
			NSMutableDictionary *md = [[d mutableCopy] autorelease];
			[md setObject: sp forKey: @"Special"];
			[r replaceObjectAtIndex: i withObject: md];
			[have addObject: sp];
		}
	}
	return r;
}

- (NSSet *) subscribedMailboxes: (NSString **)err
{
	clist *list = NULL;
	clistiter *it;
	NSMutableSet *r = [NSMutableSet set];
	int rc;
	if (![self connect: err]) {
		return nil;
	}
	rc = mailimap_lsub(IMAP, "", "*", &list);
	if (rc != MAILIMAP_NO_ERROR) {
		*err = imap_error(IMAP, rc, NSLocalizedString(@"Listing the subscribed mailboxes", nil));
		[self failed: rc];
		return nil;
	}
	for (it = clist_begin(list); it != NULL; it = clist_next(it)) {
		struct mailimap_mailbox_list *mb = clist_content(it);
		NSString *name = mb->mb_name ? [NSString stringWithUTF8String: mb->mb_name] : nil;
		if (name == nil) {
			continue;
		}
		[r addObject: [name caseInsensitiveCompare: @"INBOX"] == NSOrderedSame ? @"INBOX" : name];
	}
	mailimap_list_result_free(list);
	return r;
}

- (BOOL) setSubscribed: (BOOL)on mailbox: (NSString *)name error: (NSString **)err
{
	int rc;
	if (![self connect: err]) {
		return NO;
	}
	rc = on ? mailimap_subscribe(IMAP, [name UTF8String]) : mailimap_unsubscribe(IMAP, [name UTF8String]);
	if (rc != MAILIMAP_NO_ERROR) {
		*err = imap_error(IMAP, rc, on ? NSLocalizedString(@"Subscribing to the mailbox", nil) : NSLocalizedString(@"Unsubscribing from the mailbox", nil));
		[self failed: rc];
		return NO;
	}
	return YES;
}

/* the subscription follows a mailbox created, renamed or deleted here, as other mail programs expect; a server that
 * refuses it (some have no subscriptions) does not undo the change */
- (void) followSubscription: (BOOL)on mailbox: (NSString *)name
{
	if (on) {
		(void)mailimap_subscribe(IMAP, [name UTF8String]);
	} else {
		(void)mailimap_unsubscribe(IMAP, [name UTF8String]);
	}
}

- (BOOL) renameMailbox: (NSString *)from to: (NSString *)to error: (NSString **)err
{
	int rc;
	if (![self connect: err])
		return NO;
	if ([selected isEqualToString: from]) {	/* not while it is selected */
		mailimap_close(IMAP);
		DESTROY(selected);
	}
	rc = mailimap_rename(IMAP, [from UTF8String], [to UTF8String]);
	if (rc != MAILIMAP_NO_ERROR) {
		*err = imap_error(IMAP, rc, NSLocalizedString(@"Renaming the mailbox", nil));
		[self failed: rc];
		return NO;
	}
	[self followSubscription: NO mailbox: from];
	[self followSubscription: YES mailbox: to];
	return YES;
}

- (BOOL) deleteMailbox: (NSString *)name error: (NSString **)err
{
	int rc;
	if (![self connect: err])
		return NO;
	if ([selected isEqualToString: name]) {
		mailimap_close(IMAP);
		DESTROY(selected);
	}
	rc = mailimap_delete(IMAP, [name UTF8String]);
	if (rc != MAILIMAP_NO_ERROR) {
		*err = imap_error(IMAP, rc, NSLocalizedString(@"Deleting the mailbox", nil));
		[self failed: rc];
		return NO;
	}
	[self followSubscription: NO mailbox: name];
	return YES;
}

- (BOOL) createMailbox: (NSString *)name error: (NSString **)err
{
	int rc;
	if (![self connect: err])
		return NO;
	rc = mailimap_create(IMAP, [name UTF8String]);
	if (rc != MAILIMAP_NO_ERROR) {
		*err = imap_error(IMAP, rc, NSLocalizedString(@"Creating a mailbox", nil));
		[self failed: rc];
		return NO;
	}
	[self followSubscription: YES mailbox: name];
	return YES;
}

/* Work by UID in a mailbox: one already selected stays so, which saves a round trip for every message shown */
- (BOOL) open: (NSString *)mailbox error: (NSString **)err
{
	if (imap != NULL && [selected isEqualToString: mailbox])
		return YES;
	return [self select: mailbox uidValidity: NULL uidNext: NULL exists: NULL error: err];
}

- (BOOL) select: (NSString *)mailbox uidValidity: (unsigned *)v uidNext: (unsigned *)n exists: (unsigned *)exists error: (NSString **)err
{
	int rc;
	if (![self connect: err])
		return NO;
	rc = mailimap_select(IMAP, [mailbox UTF8String]);
	if (rc != MAILIMAP_NO_ERROR) {
		*err = imap_error(IMAP, rc, [NSString stringWithFormat: NSLocalizedString(@"Opening %@", nil), MailDecodeMailboxName([mailbox UTF8String])]);
		[self failed: rc];
		DESTROY(selected);
		return NO;
	}
	ASSIGN(selected, mailbox);
	struct mailimap_selection_info *si = IMAP->imap_selection_info;
	if (v) *v = si ? si->sel_uidvalidity : 0;
	if (n) *n = si ? si->sel_uidnext : 0;
	if (exists) *exists = si ? si->sel_exists : 0;
	return YES;
}

- (BOOL) select: (NSString *)mailbox uidValidity: (unsigned *)v uidNext: (unsigned *)n exists: (unsigned *)exists
          modseq: (unsigned long long *)modseq error: (NSString **)err
{
	if (![self connect: err])
		return NO;
	if (modseq)
		*modseq = 0;
	if (!mailimap_has_condstore(IMAP))
		return [self select: mailbox uidValidity: v uidNext: n exists: exists error: err];
	uint64_t ms = 0;
	int rc = mailimap_select_condstore(IMAP, [mailbox UTF8String], &ms);
	if (rc != MAILIMAP_NO_ERROR) {
		*err = imap_error(IMAP, rc, [NSString stringWithFormat: NSLocalizedString(@"Opening %@", nil), MailDecodeMailboxName([mailbox UTF8String])]);
		[self failed: rc];
		DESTROY(selected);
		return NO;
	}
	ASSIGN(selected, mailbox);
	struct mailimap_selection_info *si = IMAP->imap_selection_info;
	if (v) *v = si ? si->sel_uidvalidity : 0;
	if (n) *n = si ? si->sel_uidnext : 0;
	if (exists) *exists = si ? si->sel_exists : 0;
	if (modseq) *modseq = ms;
	return YES;
}

- (NSDictionary *) fetchFlagsFrom: (unsigned)uid changedSince: (unsigned long long)modseq error: (NSString **)err
{
	NSMutableDictionary *r = [NSMutableDictionary dictionary];
	struct mailimap_fetch_type *ft = mailimap_fetch_type_new_fetch_att_list_empty();
	struct mailimap_set *set = mailimap_set_new_interval(uid ? uid : 1, 0);
	clist *res = NULL;
	clistiter *it;
	mailimap_fetch_type_new_fetch_att_list_add(ft, mailimap_fetch_att_new_uid());
	mailimap_fetch_type_new_fetch_att_list_add(ft, mailimap_fetch_att_new_flags());
	int rc = mailimap_uid_fetch_changedsince(IMAP, set, ft, modseq, &res);
	mailimap_set_free(set);
	mailimap_fetch_type_free(ft);
	if (rc != MAILIMAP_NO_ERROR) {
		*err = imap_error(IMAP, rc, NSLocalizedString(@"Fetching changed flags", nil));
		[self failed: rc];
		return nil;
	}
	for (it = clist_begin(res); it != NULL; it = clist_next(it)) {
		struct mailimap_msg_att *ma = clist_content(it);
		unsigned u = 0;
		int f = 0;
		clistiter *ai;
		for (ai = clist_begin(ma->att_list); ai != NULL; ai = clist_next(ai)) {
			struct mailimap_msg_att_item *item = clist_content(ai);
			if (item->att_type == MAILIMAP_MSG_ATT_ITEM_DYNAMIC)
				f = flags_from_fetch(item->att_data.att_dyn);
			else if (item->att_type == MAILIMAP_MSG_ATT_ITEM_STATIC && item->att_data.att_static->att_type == MAILIMAP_MSG_ATT_UID)
				u = item->att_data.att_static->att_data.att_uid;
		}
		if (u >= uid && u != 0)
			[r setObject: [NSNumber numberWithInt: f] forKey: [NSNumber numberWithUnsignedInt: u]];
	}
	mailimap_fetch_list_free(res);
	return r;
}

- (NSDictionary *) statusOf: (NSString *)mailbox error: (NSString **)err
{
	if (![self connect: err])
		return nil;
	struct mailimap_status_att_list *atts = mailimap_status_att_list_new_empty();
	mailimap_status_att_list_add(atts, MAILIMAP_STATUS_ATT_UIDNEXT);
	mailimap_status_att_list_add(atts, MAILIMAP_STATUS_ATT_MESSAGES);
	mailimap_status_att_list_add(atts, MAILIMAP_STATUS_ATT_UIDVALIDITY);
	struct mailimap_mailbox_data_status *res = NULL;
	int rc = mailimap_status(IMAP, [mailbox UTF8String], atts, &res);
	mailimap_status_att_list_free(atts);
	if (rc != MAILIMAP_NO_ERROR) {
		*err = imap_error(IMAP, rc, NSLocalizedString(@"Checking a mailbox", nil));
		[self failed: rc];
		return nil;
	}
	NSMutableDictionary *d = [NSMutableDictionary dictionary];
	clistiter *it;
	for (it = res && res->st_info_list ? clist_begin(res->st_info_list) : NULL; it != NULL; it = clist_next(it)) {
		struct mailimap_status_info *si = clist_content(it);
		NSString *k = si->st_att == MAILIMAP_STATUS_ATT_UIDNEXT ? @"UIDNEXT" : si->st_att == MAILIMAP_STATUS_ATT_MESSAGES ? @"MESSAGES"
		    : si->st_att == MAILIMAP_STATUS_ATT_UIDVALIDITY ? @"UIDVALIDITY" : nil;
		if (k)
			[d setObject: [NSNumber numberWithUnsignedInt: si->st_value] forKey: k];
	}
	if (res)
		mailimap_mailbox_data_status_free(res);
	return d;
}

/* One untagged "* STATUS name (ATT n ...)" line, the name an atom, a quoted string or a literal (its bytes then begin
 * the next line, given as *next): the name and its {UIDNEXT, MESSAGES, UIDVALIDITY}, or nil for any other line. */
NSDictionary *
MailParseStatusLine(NSString *line, NSString *next, NSString **name)
{
	if (![[line uppercaseString] hasPrefix: @"* STATUS "])
		return nil;
	NSString *rest = [line substringFromIndex: 9], *n = nil;
	if ([rest hasPrefix: @"\""]) {
		NSMutableString *m = [NSMutableString string];
		NSUInteger i;
		for (i = 1; i < [rest length]; i++) {
			unichar c = [rest characterAtIndex: i];
			if (c == '\\' && i + 1 < [rest length])
				c = [rest characterAtIndex: ++i];
			else if (c == '"')
				break;
			[m appendFormat: @"%C", c];
		}
		if (i >= [rest length])
			return nil;
		n = m;
		rest = [rest substringFromIndex: i + 1];
	} else if ([rest hasPrefix: @"{"]) {
		/* {n} ends this line; the name is the next line's first n bytes (names hold no line breaks) */
		NSUInteger len = (NSUInteger)[[rest substringFromIndex: 1] integerValue];
		NSData *nd = [next dataUsingEncoding: NSUTF8StringEncoding];
		if (next == nil || [nd length] < len)
			return nil;
		n = [[[NSString alloc] initWithData: [nd subdataWithRange: NSMakeRange(0, len)] encoding: NSUTF8StringEncoding] autorelease];
		rest = [[[NSString alloc] initWithData: [nd subdataWithRange: NSMakeRange(len, [nd length] - len)]
		    encoding: NSUTF8StringEncoding] autorelease];
	} else {
		NSRange sp = [rest rangeOfString: @" "];
		if (sp.location == NSNotFound)
			return nil;
		n = [rest substringToIndex: sp.location];
		rest = [rest substringFromIndex: sp.location];
	}
	NSRange open = [rest rangeOfString: @"("], close = [rest rangeOfString: @")" options: NSBackwardsSearch];
	if (n == nil || open.location == NSNotFound || close.location == NSNotFound || close.location < open.location)
		return nil;
	NSArray *w = [[rest substringWithRange: NSMakeRange(open.location + 1, close.location - open.location - 1)]
	    componentsSeparatedByString: @" "];
	NSMutableDictionary *d = [NSMutableDictionary dictionary];
	NSUInteger i;
	for (i = 0; i + 1 < [w count]; i += 2) {
		NSString *k = [[w objectAtIndex: i] uppercaseString];
		if ([k isEqualToString: @"UIDNEXT"] || [k isEqualToString: @"MESSAGES"] || [k isEqualToString: @"UIDVALIDITY"])
			[d setObject: [NSNumber numberWithUnsignedInt: (unsigned)[[w objectAtIndex: i + 1] longLongValue]] forKey: k];
	}
	*name = n;
	return d;
}

/* A command whose answer is untagged STATUS lines, read here: libetpan keeps only the last of them. Sent and read on
 * libetpan's own stream, with a tag of Mail's that libetpan's never are. */
- (NSDictionary *) statusResponsesTo: (NSString *)command error: (NSString **)err
{
	if (![self connect: err])
		return nil;
	mailstream *st = IMAP->imap_stream;
	NSString *tag = @"m2s", *cmd = [NSString stringWithFormat: @"%@ %@\r\n", tag, command];
	if (MailDebug())
		fprintf(stderr, "imap C: %s", [cmd UTF8String]);
	NSData *cd = [cmd dataUsingEncoding: NSUTF8StringEncoding];
	if (mailstream_write(st, [cd bytes], [cd length]) < 0 || mailstream_flush(st) < 0) {
		*err = NSLocalizedString(@"The connection to the server was lost.", nil);
		[self failed: MAILIMAP_ERROR_STREAM];
		return nil;
	}
	NSMutableDictionary *r = [NSMutableDictionary dictionary];
	MMAPString *buf = mmap_string_new("");
	NSString *pending = nil;
	for (;;) {
		char *l = mailstream_read_line_remove_eol(st, buf);
		if (l == NULL) {
			*err = NSLocalizedString(@"The connection to the server was lost.", nil);
			[self failed: MAILIMAP_ERROR_STREAM];
			r = nil;
			break;
		}
		NSString *line = [NSString stringWithUTF8String: l];
		if (line == nil)
			line = @"";
		if (MailDebug())
			fprintf(stderr, "imap S: %s\n", l);
		if (pending != nil) {	/* the rest of a STATUS whose name was a literal */
			NSString *name = nil;
			NSDictionary *d = MailParseStatusLine(pending, line, &name);
			if (d)
				[r setObject: d forKey: name];
			DESTROY(pending);
			continue;
		}
		if ([line hasPrefix: [tag stringByAppendingString: @" "]]) {
			if (![[[line substringFromIndex: [tag length] + 1] uppercaseString] hasPrefix: @"OK"]) {
				*err = [NSString stringWithFormat: NSLocalizedString(@"The server refused %@: %@", nil), command, line];
				r = nil;
			}
			break;
		}
		if ([[line uppercaseString] hasPrefix: @"* STATUS "] && [line hasSuffix: @"}"]) {
			pending = [line retain];
			continue;
		}
		NSString *name = nil;
		NSDictionary *d = MailParseStatusLine(line, nil, &name);
		if (d)
			[r setObject: d forKey: name];
	}
	[pending release];
	mmap_string_free(buf);
	return r;
}

- (NSDictionary *) statusOfAll: (NSString **)err
{
	if (![self connect: err])
		return nil;
	if (![self hasCapability: @"LIST-STATUS"])
		return nil;
	return [self statusResponsesTo: @"LIST \"\" \"*\" RETURN (STATUS (UIDNEXT MESSAGES UIDVALIDITY))" error: err];
}

- (NSArray *) search: (struct mailimap_search_key *)key what: (NSString *)what error: (NSString **)err
{
	clist *res = NULL;
	int rc = mailimap_uid_search(IMAP, NULL, key, &res);
	mailimap_search_key_free(key);
	if (rc != MAILIMAP_NO_ERROR) {
		*err = imap_error(IMAP, rc, what);
		[self failed: rc];
		return nil;
	}
	NSArray *r = uids_from_search(res);
	mailimap_search_result_free(res);
	return r;
}

/* a search with CHARSET UTF-8 when the text needs it */
- (NSArray *) search: (struct mailimap_search_key *)key utf8: (BOOL)utf8 what: (NSString *)what error: (NSString **)err
{
	clist *res = NULL;
	int rc = mailimap_uid_search(IMAP, utf8 ? "UTF-8" : NULL, key, &res);
	mailimap_search_key_free(key);
	if (rc != MAILIMAP_NO_ERROR) {
		*err = imap_error(IMAP, rc, what);
		[self failed: rc];
		return nil;
	}
	NSArray *r = uids_from_search(res);
	mailimap_search_result_free(res);
	return r;
}

/* a key with no argument (SEEN, UNSEEN, FLAGGED): libetpan has no helper for these */
static struct mailimap_search_key *
flag_key(int type)
{
	return mailimap_search_key_new(type, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL,
	    NULL, 0, NULL, NULL, NULL, NULL, NULL, NULL, 0, NULL, NULL, NULL);
}

static struct mailimap_date *
imap_day(NSDate *d)
{
	NSCalendarDate *cd = [NSCalendarDate dateWithTimeIntervalSinceReferenceDate: [d timeIntervalSinceReferenceDate]];
	return mailimap_date_new([cd dayOfMonth], [cd monthOfYear], [cd yearOfCommonEra]);
}

/* the search as typed (MailParseSearch) as IMAP keys: FROM, TO, SUBJECT, UNSEEN, SEEN, FLAGGED, BEFORE, SINCE, and
 * TEXT for each free word; has:attachment has no IMAP key and is left to the index */
- (NSArray *) uidsMatchingText: (NSString *)text error: (NSString **)err
{
	NSDictionary *q = MailParseSearch(text);
	BOOL ascii = [text canBeConvertedToEncoding: NSASCIIStringEncoding];
	struct mailimap_search_key *all = mailimap_search_key_new_multiple_empty();
	NSEnumerator *e;
	NSString *v;
	int n = 0;
#define ADD(k) (mailimap_search_key_multiple_add(all, (k)), n++)
	e = [[q objectForKey: @"Words"] objectEnumerator];
	while ((v = [e nextObject]) != nil) ADD(mailimap_search_key_new_text(strdup([v UTF8String])));
	e = [[q objectForKey: @"From"] objectEnumerator];
	while ((v = [e nextObject]) != nil) ADD(mailimap_search_key_new_from(strdup([v UTF8String])));
	e = [[q objectForKey: @"To"] objectEnumerator];
	while ((v = [e nextObject]) != nil) ADD(mailimap_search_key_new_to(strdup([v UTF8String])));
	e = [[q objectForKey: @"Subject"] objectEnumerator];
	while ((v = [e nextObject]) != nil) ADD(mailimap_search_key_new_subject(strdup([v UTF8String])));
	if ([q objectForKey: @"Unread"]) ADD(flag_key(MAILIMAP_SEARCH_KEY_UNSEEN));
	if ([q objectForKey: @"Read"]) ADD(flag_key(MAILIMAP_SEARCH_KEY_SEEN));
	if ([q objectForKey: @"Flagged"]) ADD(flag_key(MAILIMAP_SEARCH_KEY_FLAGGED));
	if ([q objectForKey: @"Before"]) ADD(mailimap_search_key_new_before(imap_day([q objectForKey: @"Before"])));
	if ([q objectForKey: @"After"]) ADD(mailimap_search_key_new_since(imap_day([q objectForKey: @"After"])));
#undef ADD
	if (n == 0) {
		mailimap_search_key_free(all);
		return [NSArray array];
	}
	return [self search: all utf8: !ascii what: NSLocalizedString(@"Searching", nil) error: err];
}

- (NSArray *) uidsBelow: (unsigned)uid error: (NSString **)err
{
	if (uid <= 1)
		return [NSArray array];
	NSArray *all = [self search: mailimap_search_key_new_uid(mailimap_set_new_interval(1, uid - 1)) what: NSLocalizedString(@"Searching", nil) error: err];
	NSMutableArray *r = [NSMutableArray array];
	NSEnumerator *e = [all objectEnumerator];
	NSNumber *u;
	if (all == nil)
		return nil;
	while ((u = [e nextObject]) != nil)
		if ([u unsignedIntValue] < uid)
			[r addObject: u];
	return r;
}

- (NSArray *) uidsWithMessageID: (NSString *)mid error: (NSString **)err
{
	return [self search: mailimap_search_key_new_header(strdup("Message-ID"), strdup([mid UTF8String]))
	                 what: NSLocalizedString(@"Searching", nil) error: err];
}

- (NSArray *) uidsSince: (NSDate *)date error: (NSString **)err
{
	NSCalendarDate *cd = [NSCalendarDate dateWithTimeIntervalSinceReferenceDate: [date timeIntervalSinceReferenceDate]];
	struct mailimap_date *d = mailimap_date_new([cd dayOfMonth], [cd monthOfYear], [cd yearOfCommonEra]);
	return [self search: mailimap_search_key_new_since(d) what: NSLocalizedString(@"Searching", nil) error: err];
}

- (NSArray *) uidsAbove: (unsigned)uid error: (NSString **)err
{
	NSArray *all = [self search: mailimap_search_key_new_uid(mailimap_set_new_interval(uid + 1, 0)) what: NSLocalizedString(@"Searching", nil) error: err];
	NSMutableArray *r = [NSMutableArray array];
	NSEnumerator *e = [all objectEnumerator];
	NSNumber *u;
	if (all == nil)
		return nil;
	while ((u = [e nextObject]) != nil)
		if ([u unsignedIntValue] > uid)
			[r addObject: u];
	return r;
}

- (NSArray *) fetchHeaders: (NSArray *)uids mailbox: (long long)mbid error: (NSString **)err
{
	NSMutableArray *out = [NSMutableArray array];
	NSUInteger i;
	for (i = 0; i < [uids count]; i += FETCH_BATCH) {
		NSArray *batch = [uids subarrayWithRange: NSMakeRange(i, MIN(FETCH_BATCH, [uids count] - i))];
		struct mailimap_fetch_type *ft = mailimap_fetch_type_new_fetch_att_list_empty();
		clist *res = NULL;
		clistiter *it;
		int rc;
		mailimap_fetch_type_new_fetch_att_list_add(ft, mailimap_fetch_att_new_uid());
		mailimap_fetch_type_new_fetch_att_list_add(ft, mailimap_fetch_att_new_flags());
		mailimap_fetch_type_new_fetch_att_list_add(ft, mailimap_fetch_att_new_internaldate());
		mailimap_fetch_type_new_fetch_att_list_add(ft, mailimap_fetch_att_new_rfc822_size());
		mailimap_fetch_type_new_fetch_att_list_add(ft, mailimap_fetch_att_new_envelope());
		mailimap_fetch_type_new_fetch_att_list_add(ft, mailimap_fetch_att_new_bodystructure());
		/* References, for threading, and the priority, for its column: not in the envelope */
		clist *hdrs = clist_new();
		clist_append(hdrs, strdup("References"));
		clist_append(hdrs, strdup("X-Priority"));
		clist_append(hdrs, strdup("Importance"));
		mailimap_fetch_type_new_fetch_att_list_add(ft, mailimap_fetch_att_new_body_peek_section(
		    mailimap_section_new_header_fields(mailimap_header_list_new(hdrs))));
		struct mailimap_set *set = uid_set(batch);
		rc = mailimap_uid_fetch(IMAP, set, ft, &res);
		mailimap_set_free(set);
		mailimap_fetch_type_free(ft);
		if (rc != MAILIMAP_NO_ERROR) {
			*err = imap_error(IMAP, rc, NSLocalizedString(@"Fetching messages", nil));
			[self failed: rc];
			return nil;
		}
		for (it = clist_begin(res); it != NULL; it = clist_next(it)) {
			struct mailimap_msg_att *ma = clist_content(it);
			MailMessageInfo *m = [[[MailMessageInfo alloc] init] autorelease];
			struct mailimap_envelope *env = NULL;
			NSDate *internal = nil;
			clistiter *ai;
			m->mbid = mbid;
			for (ai = clist_begin(ma->att_list); ai != NULL; ai = clist_next(ai)) {
				struct mailimap_msg_att_item *item = clist_content(ai);
				if (item->att_type == MAILIMAP_MSG_ATT_ITEM_DYNAMIC) {
					m->flags = flags_from_fetch(item->att_data.att_dyn);
					continue;
				}
				if (item->att_type != MAILIMAP_MSG_ATT_ITEM_STATIC)
					continue;
				struct mailimap_msg_att_static *st = item->att_data.att_static;
				switch (st->att_type) {
				case MAILIMAP_MSG_ATT_UID:
					m->uid = st->att_data.att_uid;
					break;
				case MAILIMAP_MSG_ATT_RFC822_SIZE:
					m->size = st->att_data.att_rfc822_size;
					break;
				case MAILIMAP_MSG_ATT_INTERNALDATE: {
					struct mailimap_date_time *dt = st->att_data.att_internal_date;
					if (dt)
						internal = make_date(dt->dt_year, dt->dt_month, dt->dt_day, dt->dt_hour, dt->dt_min, dt->dt_sec, dt->dt_zone);
					break;
				}
				case MAILIMAP_MSG_ATT_ENVELOPE:
					env = st->att_data.att_env;
					break;
				case MAILIMAP_MSG_ATT_BODY_SECTION: {
					struct mailimap_msg_att_body_section *bs = st->att_data.att_body_section;
					if (bs && bs->sec_body_part) {
						NSString *h = [[[NSString alloc] initWithBytes: bs->sec_body_part length: bs->sec_length
						    encoding: NSISOLatin1StringEncoding] autorelease];
						/* only the References lines: the others' values are no message ids */
						NSMutableArray *refLines = [NSMutableArray array];
						NSEnumerator *le = [[h componentsSeparatedByString: @"\n"] objectEnumerator];
						NSString *l;
						BOOL inRefs = NO;
						while ((l = [le nextObject]) != nil) {
							BOOL folded = [l hasPrefix: @" "] || [l hasPrefix: @"\t"];
							if (!folded) {
								inRefs = [[l lowercaseString] hasPrefix: @"references:"];
							}
							if (inRefs) {
								[refLines addObject: l];
							}
						}
						m->references = [MailMessageIDsIn([refLines componentsJoinedByString: @"\n"]) retain];
						m->priority = MailPriorityInHeaders(h);
					}
					break;
				}
				case MAILIMAP_MSG_ATT_BODYSTRUCTURE: {
					struct mailimap_body *b = st->att_data.att_bodystructure;
					m->attachment = b && b->bd_type == MAILIMAP_BODY_MPART && b->bd_data.bd_body_mpart &&
					    strcasecmp(b->bd_data.bd_body_mpart->bd_media_subtype, "mixed") == 0;
					break;
				}
				}
			}
			if (m->uid == 0)
				continue;
			if (env != NULL) {
				struct mailimap_address *from = NULL;
				if (env->env_from && env->env_from->frm_list && clist_begin(env->env_from->frm_list))
					from = clist_content(clist_begin(env->env_from->frm_list));
				if (from != NULL) {
					m->fromName = [MailDecodeHeader(from->ad_personal_name) retain];
					if (from->ad_mailbox_name)
						m->fromAddr = [(from->ad_host_name ? [NSString stringWithFormat: @"%s@%s", from->ad_mailbox_name, from->ad_host_name]
						    : [NSString stringWithUTF8String: from->ad_mailbox_name]) retain];
				}
				m->subject = [MailDecodeHeader(env->env_subject) retain];
				m->to = [format_list(env->env_to ? env->env_to->to_list : NULL) retain];
				m->cc = [format_list(env->env_cc ? env->env_cc->cc_list : NULL) retain];
				m->replyTo = [format_list(env->env_reply_to ? env->env_reply_to->rt_list : NULL) retain];
				m->messageId = env->env_message_id ? [[NSString alloc] initWithUTF8String: env->env_message_id] : nil;
				m->inReplyTo = env->env_in_reply_to ? [[NSString alloc] initWithUTF8String: env->env_in_reply_to] : nil;
				if (internal == nil && env->env_date) {
					struct mailimf_date_time *dt = NULL;
					size_t idx = 0;
					if (mailimf_date_time_parse(env->env_date, strlen(env->env_date), &idx, &dt) == MAILIMF_NO_ERROR) {
						internal = make_date(dt->dt_year, dt->dt_month, dt->dt_day, dt->dt_hour, dt->dt_min, dt->dt_sec, dt->dt_zone);
						mailimf_date_time_free(dt);
					}
				}
			}
			m->date = [(internal ? internal : [NSDate date]) retain];
			[out addObject: m];
		}
		mailimap_fetch_list_free(res);
	}
	return out;
}

- (NSDictionary *) fetchFlagsFrom: (unsigned)uid error: (NSString **)err
{
	NSMutableDictionary *r = [NSMutableDictionary dictionary];
	struct mailimap_fetch_type *ft = mailimap_fetch_type_new_fetch_att_list_empty();
	struct mailimap_set *set = mailimap_set_new_interval(uid ? uid : 1, 0);
	clist *res = NULL;
	clistiter *it;
	int rc;
	mailimap_fetch_type_new_fetch_att_list_add(ft, mailimap_fetch_att_new_uid());
	mailimap_fetch_type_new_fetch_att_list_add(ft, mailimap_fetch_att_new_flags());
	rc = mailimap_uid_fetch(IMAP, set, ft, &res);
	mailimap_set_free(set);
	mailimap_fetch_type_free(ft);
	if (rc != MAILIMAP_NO_ERROR) {
		*err = imap_error(IMAP, rc, NSLocalizedString(@"Fetching flags", nil));
		[self failed: rc];
		return nil;
	}
	for (it = clist_begin(res); it != NULL; it = clist_next(it)) {
		struct mailimap_msg_att *ma = clist_content(it);
		unsigned u = 0;
		int f = 0;
		clistiter *ai;
		for (ai = clist_begin(ma->att_list); ai != NULL; ai = clist_next(ai)) {
			struct mailimap_msg_att_item *item = clist_content(ai);
			if (item->att_type == MAILIMAP_MSG_ATT_ITEM_DYNAMIC)
				f = flags_from_fetch(item->att_data.att_dyn);
			else if (item->att_type == MAILIMAP_MSG_ATT_ITEM_STATIC && item->att_data.att_static->att_type == MAILIMAP_MSG_ATT_UID)
				u = item->att_data.att_static->att_data.att_uid;
		}
		if (u >= uid && u != 0)
			[r setObject: [NSNumber numberWithInt: f] forKey: [NSNumber numberWithUnsignedInt: u]];
	}
	mailimap_fetch_list_free(res);
	return r;
}

- (NSData *) fetchMessage: (unsigned)uid error: (NSString **)err
{
	struct mailimap_fetch_type *ft = mailimap_fetch_type_new_fetch_att_list_empty();
	struct mailimap_set *set = mailimap_set_new_single(uid);
	clist *res = NULL;
	clistiter *it;
	NSData *data = nil;
	int rc;
	mailimap_fetch_type_new_fetch_att_list_add(ft, mailimap_fetch_att_new_body_peek_section(mailimap_section_new(NULL)));
	rc = mailimap_uid_fetch(IMAP, set, ft, &res);
	mailimap_set_free(set);
	mailimap_fetch_type_free(ft);
	if (rc != MAILIMAP_NO_ERROR) {
		*err = imap_error(IMAP, rc, NSLocalizedString(@"Downloading the message", nil));
		[self failed: rc];
		return nil;
	}
	for (it = clist_begin(res); it != NULL && data == nil; it = clist_next(it)) {
		struct mailimap_msg_att *ma = clist_content(it);
		clistiter *ai;
		for (ai = clist_begin(ma->att_list); ai != NULL; ai = clist_next(ai)) {
			struct mailimap_msg_att_item *item = clist_content(ai);
			if (item->att_type == MAILIMAP_MSG_ATT_ITEM_STATIC && item->att_data.att_static->att_type == MAILIMAP_MSG_ATT_BODY_SECTION) {
				struct mailimap_msg_att_body_section *bs = item->att_data.att_static->att_data.att_body_section;
				if (bs && bs->sec_body_part)
					data = [NSData dataWithBytes: bs->sec_body_part length: bs->sec_length];
			}
		}
	}
	mailimap_fetch_list_free(res);
	if (data == nil)
		*err = NSLocalizedString(@"The server did not return the message (it may have been deleted).", nil);
	return data;
}

- (BOOL) setFlags: (int)flags add: (BOOL)add uids: (NSArray *)uids error: (NSString **)err
{
	struct mailimap_set *set = uid_set(uids);
	struct mailimap_store_att_flags *sa = add ? mailimap_store_att_flags_new_add_flags_silent(flag_list(flags))
	                                          : mailimap_store_att_flags_new_remove_flags_silent(flag_list(flags));
	int rc = mailimap_uid_store(IMAP, set, sa);
	mailimap_store_att_flags_free(sa);
	mailimap_set_free(set);
	if (rc != MAILIMAP_NO_ERROR) {
		*err = imap_error(IMAP, rc, NSLocalizedString(@"Changing flags", nil));
		[self failed: rc];
		return NO;
	}
	return YES;
}

- (BOOL) moveUids: (NSArray *)uids to: (NSString *)mailbox error: (NSString **)err
{
	struct mailimap_set *set = uid_set(uids);
	int rc;
	if ([self hasCapability: @"MOVE"]) {
		rc = mailimap_uid_move(IMAP, set, [mailbox UTF8String]);
		mailimap_set_free(set);
		if (rc != MAILIMAP_NO_ERROR) {
			*err = imap_error(IMAP, rc, NSLocalizedString(@"Moving messages", nil));
			[self failed: rc];
			return NO;
		}
		return YES;
	}
	rc = mailimap_uid_copy(IMAP, set, [mailbox UTF8String]);
	mailimap_set_free(set);
	if (rc != MAILIMAP_NO_ERROR) {
		*err = imap_error(IMAP, rc, NSLocalizedString(@"Copying messages", nil));
		[self failed: rc];
		return NO;
	}
	return [self expungeUids: uids error: err];
}

- (BOOL) expungeUids: (NSArray *)uids error: (NSString **)err
{
	struct mailimap_set *set;
	int rc;
	if (![self setFlags: MailFlagDeleted add: YES uids: uids error: err])
		return NO;
	if (![self hasCapability: @"UIDPLUS"])
		return [self expungeOnlyUids: uids error: err];
	set = uid_set(uids);
	/* UID EXPUNGE removes only these */
	rc = mailimap_uid_expunge(IMAP, set);
	mailimap_set_free(set);
	if (rc != MAILIMAP_NO_ERROR) {
		*err = imap_error(IMAP, rc, NSLocalizedString(@"Expunging", nil));
		[self failed: rc];
		return NO;
	}
	return YES;
}

/* A server without UIDPLUS has only plain EXPUNGE, which takes every \Deleted message of the mailbox.
 * Messages another program marked deleted are unmarked for that moment and marked again after, so
 * removing one message never removes others the user did not choose. */
- (BOOL) expungeOnlyUids: (NSArray *)uids error: (NSString **)err
{
	NSArray *marked = [self search: search_key_deleted() what: NSLocalizedString(@"Searching", nil) error: err];
	NSMutableArray *others = [NSMutableArray array];
	NSEnumerator *e = [marked objectEnumerator];
	NSNumber *u;
	int rc;
	if (marked == nil)
		return NO;
	while ((u = [e nextObject]) != nil)
		if (![uids containsObject: u])
			[others addObject: u];
	if ([others count] > 0 && ![self setFlags: MailFlagDeleted add: NO uids: others error: err])
		return NO;
	rc = mailimap_expunge(IMAP);
	if (rc != MAILIMAP_NO_ERROR) {
		*err = imap_error(IMAP, rc, NSLocalizedString(@"Expunging", nil));
		[self failed: rc];
		return NO;
	}
	if ([others count] > 0 && ![self setFlags: MailFlagDeleted add: YES uids: others error: err])
		return NO;
	return YES;
}

- (BOOL) eraseSelectedMailbox: (NSString **)err
{
	/* 1:* by sequence number: the messages older than the index holds go too */
	struct mailimap_set *set = mailimap_set_new_interval(1, 0);
	struct mailimap_store_att_flags *sa = mailimap_store_att_flags_new_add_flags_silent(flag_list(MailFlagDeleted));
	int rc = mailimap_store(IMAP, set, sa);
	mailimap_store_att_flags_free(sa);
	mailimap_set_free(set);
	if (rc == MAILIMAP_NO_ERROR) {
		rc = mailimap_expunge(IMAP);
	}
	if (rc != MAILIMAP_NO_ERROR) {
		*err = imap_error(IMAP, rc, NSLocalizedString(@"Erasing", nil));
		[self failed: rc];
		return NO;
	}
	return YES;
}

- (BOOL) copyUids: (NSArray *)uids to: (NSString *)mailbox error: (NSString **)err
{
	struct mailimap_set *set = uid_set(uids);
	int rc = mailimap_uid_copy(IMAP, set, [mailbox UTF8String]);
	mailimap_set_free(set);
	if (rc != MAILIMAP_NO_ERROR) {
		*err = imap_error(IMAP, rc, [NSString stringWithFormat: NSLocalizedString(@"Copying to %@", nil), MailDecodeMailboxName([mailbox UTF8String])]);
		[self failed: rc];
		return NO;
	}
	return YES;
}

- (NSArray *) gmailLabelsOf: (unsigned)uid error: (NSString **)err
{
	if (imap == NULL || !mailimap_has_xgmlabels(IMAP))
		return nil;
	struct mailimap_fetch_type *ft = mailimap_fetch_type_new_fetch_att_list_empty();
	mailimap_fetch_type_new_fetch_att_list_add(ft, mailimap_fetch_att_new_xgmlabels());
	struct mailimap_set *set = mailimap_set_new_single(uid);
	clist *res = NULL;
	int rc = mailimap_uid_fetch(IMAP, set, ft, &res);
	mailimap_set_free(set);
	mailimap_fetch_type_free(ft);
	if (rc != MAILIMAP_NO_ERROR) {
		*err = imap_error(IMAP, rc, NSLocalizedString(@"Reading labels", nil));
		[self failed: rc];
		return nil;
	}
	NSMutableArray *labels = [NSMutableArray array];
	clistiter *it, *ai, *li;
	for (it = clist_begin(res); it != NULL; it = clist_next(it)) {
		struct mailimap_msg_att *ma = clist_content(it);
		for (ai = clist_begin(ma->att_list); ai != NULL; ai = clist_next(ai)) {
			struct mailimap_msg_att_item *item = clist_content(ai);
			if (item->att_type != MAILIMAP_MSG_ATT_ITEM_EXTENSION || item->att_data.att_extension_data == NULL ||
			    item->att_data.att_extension_data->ext_extension != &mailimap_extension_xgmlabels)
				continue;
			struct mailimap_msg_att_xgmlabels *xl = item->att_data.att_extension_data->ext_data;
			for (li = xl ? clist_begin(xl->att_labels) : NULL; li != NULL; li = clist_next(li)) {
				const char *l = clist_content(li);
				/* \\Inbox, \\Important...: Gmail's own; the rest are the user's labels */
				if (l && l[0] != '\\')
					[labels addObject: MailDecodeMailboxName(l)];
			}
		}
	}
	mailimap_fetch_list_free(res);
	return labels;
}

/* the Date header of a raw message as APPEND's date, or NULL (the server then takes the time of the APPEND) */
static struct mailimap_date_time *
header_date(NSData *raw)
{
	const char *b = [raw bytes], *end = b + [raw length], *p = b;
	while (p < end) {
		const char *nl = memchr(p, '\n', (size_t)(end - p));
		const char *le = nl ? nl : end;
		if (le == p || (le == p + 1 && *p == '\r')) {	/* the header ends */
			return NULL;
		}
		if (le - p > 5 && strncasecmp(p, "Date:", 5) == 0) {
			/* the value, with its folded lines */
			const char *ve = le;
			while (ve + 1 < end && (ve[1] == ' ' || ve[1] == '\t')) {
				const char *n2 = memchr(ve + 1, '\n', (size_t)(end - ve - 1));
				ve = n2 ? n2 : end;
			}
			struct mailimf_date_time *dt = NULL;
			size_t idx = 0;
			if (mailimf_date_time_parse(p + 5, (size_t)(ve - p - 5), &idx, &dt) != MAILIMF_NO_ERROR) {
				return NULL;
			}
			struct mailimap_date_time *r = mailimap_date_time_new(dt->dt_day, dt->dt_month, dt->dt_year, dt->dt_hour,
			    dt->dt_min, dt->dt_sec, dt->dt_zone);
			mailimf_date_time_free(dt);
			return r;
		}
		p = nl ? nl + 1 : end;
	}
	return NULL;
}

- (BOOL) appendMessage: (NSData *)raw to: (NSString *)mailbox flags: (int)flags error: (NSString **)err
{
	return [self appendMessage: raw to: mailbox flags: flags keepingDate: NO error: err];
}

- (BOOL) appendMessage: (NSData *)raw to: (NSString *)mailbox flags: (int)flags keepingDate: (BOOL)keep error: (NSString **)err
{
	if (![self connect: err])
		return NO;
	struct mailimap_flag_list *fl = flag_list(flags);
	/* mailimap_append frees neither the flags nor the date */
	struct mailimap_date_time *when = keep ? header_date(raw) : NULL;
	int rc = mailimap_append(IMAP, [mailbox UTF8String], fl, when, [raw bytes], [raw length]);
	mailimap_flag_list_free(fl);
	if (when != NULL) {
		mailimap_date_time_free(when);
	}
	if (rc != MAILIMAP_NO_ERROR) {
		*err = imap_error(IMAP, rc, [NSString stringWithFormat: NSLocalizedString(@"Saving to %@", nil), MailDecodeMailboxName([mailbox UTF8String])]);
		[self failed: rc];
		return NO;
	}
	return YES;
}

/* waits for any of the descriptors until the deadline, retrying when a signal interrupts poll() (on this system
 * signals reach every thread; an interrupted wait is not an event) */
static int
poll_until(struct pollfd *p, int n, NSTimeInterval deadline)
{
	for (;;) {
		int i, ms = (int)(([NSDate timeIntervalSinceReferenceDate] - deadline) * -1000.0), r;
		if (ms < 0)
			ms = 0;
		for (i = 0; i < n; i++)
			p[i].revents = 0;
		r = poll(p, n, ms);
		if (r >= 0 || errno != EINTR)
			return r;
	}
}

- (int) idleWithWakeFd: (int)wakeFd timeout: (int)seconds error: (NSString **)err
{
	struct pollfd p[2];
	NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + seconds;
	int rc;
	if (![self hasCapability: @"IDLE"]) {
		p[0].fd = wakeFd; p[0].events = POLLIN;
		poll_until(p, 1, deadline);
		return 0;
	}
	rc = mailimap_idle(IMAP);
	if (rc != MAILIMAP_NO_ERROR) {
		*err = imap_error(IMAP, rc, @"IDLE");
		[self failed: rc];
		return -1;
	}
	/* an untagged EXISTS/EXPUNGE/FETCH on the socket, a wakeup, or the timeout (servers drop IDLE after 30 min) */
	p[0].fd = mailimap_idle_get_fd(IMAP); p[0].events = POLLIN;
	p[1].fd = wakeFd; p[1].events = POLLIN;
	poll_until(p, 2, deadline);
	BOOL news = (p[0].revents & (POLLIN | POLLHUP | POLLERR)) != 0;
	rc = mailimap_idle_done(IMAP);
	if (rc != MAILIMAP_NO_ERROR) {
		*err = imap_error(IMAP, rc, @"IDLE");
		[self failed: rc];
		return -1;
	}
	return news ? 1 : 0;
}

@end
